#!/usr/bin/env python3
"""Download every finished Meshy part model listed in assets/meshy/state.json, on any machine.

Needs Node.js 22.12+ and a Meshy login on that machine (same Meshy account):
    npx --yes meshy-cli@0.4.0 auth login
Then, from the project root:
    python tools/meshy/download_by_ids.py
Writes assets/meshy/glb/<Key>.glb and assets/meshy/thumbs/<Key>.png. It never creates new
(paid) tasks; it only re-downloads tasks that already exist. Parts that have no refine id yet
are listed at the end, and tools/meshy/run_generation.py finishes those.
"""
import json, os, shutil, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
W = os.path.join(ROOT, "assets", "meshy")
STATE = json.load(open(os.path.join(W, "state.json")))
NPX = shutil.which("npx") or shutil.which("npx.cmd") or "npx"
RUNNER = [NPX, "--yes", "meshy-cli@0.4.0"]
COMMON = ["--output-schema", "v1", "--format", "json", "--no-update-check"]


def meshy(args):
    p = subprocess.run(RUNNER + args + COMMON, capture_output=True, text=True, cwd=ROOT)
    return p.returncode, p.stdout


os.makedirs(os.path.join(W, "glb"), exist_ok=True)
os.makedirs(os.path.join(W, "thumbs"), exist_ok=True)
missing = []
for key, s in STATE.items():
    rid = s.get("refine")
    if not rid:
        missing.append(key)
        continue
    glb = os.path.join(W, "glb", f"{key}.glb")
    if os.path.exists(glb):
        print("have", key)
        continue
    code, _ = meshy(["download", "--resource", "text-to-3d", "--task-id", rid, "--model-format", "glb",
                     "--output", glb, "--overwrite", "--workspace", W])
    meshy(["download", "--resource", "text-to-3d", "--task-id", rid, "--asset", "thumbnail.primary",
           "--output", os.path.join(W, "thumbs", f"{key}.png"), "--overwrite", "--workspace", W])
    print("downloaded" if code == 0 else f"FAILED ({code}) — task may still be running", key)

if missing:
    print("No textured task yet (finish with run_generation.py):", ", ".join(missing))
