#!/usr/bin/env python3
"""Generate the 30 animatronic part models with the Meshy CLI (preview -> textured refine -> download).

Resumable: every accepted task id is written to assets/meshy/state.json before waiting, and each
submission carries a stable --operation-id, so a re-run never pays for the same part twice.
Usage: python3 tools/meshy/run_generation.py [--project-dir DIR]
"""
import json, os, shutil, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
W = os.path.join(ROOT, "assets", "meshy")
STATE = os.path.join(W, "state.json")
PROMPTS = json.load(open(os.path.join(ROOT, "tools", "meshy", "prompts.json")))
NPM = shutil.which("npm") or shutil.which("npm.cmd") or "npm"  # npm.cmd on Windows
RUNNER = [NPM, "exec", "--yes", "--package=meshy-cli@0.4.0", "--", "meshy"]
COMMON = ["--output-schema", "v1", "--format", "json", "--no-update-check"]
GEN_DATA = json.dumps({"should_remesh": True, "topology": "triangle", "target_polycount": 5000})


def log(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)


def meshy(args, timeout=1200):
    p = subprocess.run(RUNNER + args + COMMON, capture_output=True, text=True, cwd=ROOT, timeout=timeout)
    try:
        out = json.loads(p.stdout) if p.stdout.strip() else {}
    except json.JSONDecodeError:
        out = {"ok": False, "error": {"message": p.stdout[-500:]}}
    return p.returncode, out


def load_state():
    return json.load(open(STATE)) if os.path.exists(STATE) else {}


def save_state(s):
    tmp = STATE + ".tmp"
    json.dump(s, open(tmp, "w"), indent=1)
    os.replace(tmp, STATE)


def submit(state, key, field, args, base_opid):
    """Submit once. A request Meshy definitely rejected (queue full, HTTP 429) was not charged, so it is
    retried under a new operation id; an unknown outcome keeps the same id so the journal answers it."""
    attempt_field = field + "_attempt"
    while True:
        attempt = state[key].get(attempt_field, 0)
        opid = base_opid if attempt == 0 else f"{base_opid}-{attempt}"
        code, out = meshy(args + ["--async", "--operation-id", opid])
        if code == 0 and out.get("ok"):
            state[key][field] = out["result"]["task_id"]
            save_state(state)
            log("submitted", field, key, state[key][field])
            return True
        if code == 9:
            log("INSUFFICIENT CREDIT — stopping new submissions"); sys.exit(9)
        msg = json.dumps(out.get("error"))
        rejected = ("already rejected" in msg) or ("NoMorePendingTasks" in msg) or ("429" in msg)
        if rejected:
            state[key][attempt_field] = attempt + 1
            save_state(state)
        log("submit not accepted", key, field, code, msg[:160], "- retrying in 45s",
            "(new operation id)" if rejected else "(same operation id)")
        time.sleep(45)


def wait(state, key, field, project_dir, stage):
    tid = state[key][field]
    for attempt in range(6):
        code, out = meshy(["text-to-3d", "wait", tid, "--timeout", "1200", "--project", project_dir,
                           "--stage", stage, "--workspace", W], timeout=1500)
        status = ((out.get("result") or {}).get("task") or {}).get("status")
        if code == 0 and out.get("ok"):
            state[key][field + "_status"] = status or "SUCCEEDED"
            save_state(state)
            return True
        if code == 8:  # timeout: task continues server-side, same wait resumes it
            log("wait timeout", key, field, "- resuming"); continue
        state[key][field + "_status"] = status or f"FAILED({code})"
        save_state(state)
        log("task failed", key, field, code, json.dumps(out.get("error"))[:300])
        return False
    return False


def main():
    project_dir = sys.argv[sys.argv.index("--project-dir") + 1]
    state = load_state()
    for p in PROMPTS:
        state.setdefault(p["key"], {})
    save_state(state)

    # Phase A: submit every preview (already-recorded ones are skipped).
    for p in PROMPTS:
        k = p["key"]
        if not state[k].get("preview"):
            submit(state, k, "preview", ["text-to-3d", "create", "--mode", "preview", "--prompt", p["prompt"],
                                         "--data", GEN_DATA, "--target-formats", "glb",
                                         "--project", project_dir, "--stage", f"preview-{k}"], f"prev-{k}")
            time.sleep(2)

    # Phase B: as each preview finishes, submit its textured refine.
    for p in PROMPTS:
        k = p["key"]
        if state[k].get("refine"):
            continue
        if state[k].get("preview_status") != "SUCCEEDED" and not wait(state, k, "preview", project_dir, f"preview-{k}"):
            continue
        submit(state, k, "refine", ["text-to-3d", "create", "--mode", "refine", "--preview-task-id", state[k]["preview"],
                                    "--enable-pbr", "true", "--texture-resolution", "2k", "--target-formats", "glb",
                                    "--project", project_dir, "--stage", f"refine-{k}"], f"ref-{k}")

    # Phase C: wait for refines and download the GLB and thumbnail.
    os.makedirs(os.path.join(W, "glb"), exist_ok=True)
    os.makedirs(os.path.join(W, "thumbs"), exist_ok=True)
    for p in PROMPTS:
        k = p["key"]
        if not state[k].get("refine") or state[k].get("glb"):
            continue
        if state[k].get("refine_status") != "SUCCEEDED" and not wait(state, k, "refine", project_dir, f"refine-{k}"):
            continue
        tj = os.path.join(project_dir, f"task_{state[k]['refine']}.json")
        glb = os.path.join(W, "glb", f"{k}.glb")
        thumb = os.path.join(W, "thumbs", f"{k}.png")
        code, out = meshy(["download", "--task-json", tj, "--model-format", "glb", "--output", glb,
                           "--overwrite", "--workspace", W])
        if code == 0:
            state[k]["glb"] = glb
        else:
            log("glb download failed", k, json.dumps(out.get("error"))[:300])
        code, out = meshy(["download", "--task-json", tj, "--asset", "thumbnail.primary", "--output", thumb,
                           "--overwrite", "--workspace", W])
        if code == 0:
            state[k]["thumb"] = thumb
        task = json.load(open(tj)) if os.path.exists(tj) else {}
        state[k]["refine_credits"] = task.get("consumed_credits")
        save_state(state)
        log("downloaded", k)

    done = sum(1 for k in state if state[k].get("glb"))
    log(f"DONE {done}/{len(PROMPTS)} models downloaded")


if __name__ == "__main__":
    main()
