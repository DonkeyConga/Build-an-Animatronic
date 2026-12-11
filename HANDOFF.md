# Build an Animatronic: handoff to Claude Code

From a claude.ai chat with Parker Bordeaux, Fri 2026-12-11, snapshot at 2:15 PM ET.
Everything needed to continue is in this file and in `build-an-animatronic-project.zip`. The 30
Meshy models are in `animatronic-models.zip`, or you can re-download them, see §6.

**To Claude Code:** read this whole file, then follow §6 "Resume steps". The design and plan are
approved, so don't redo brainstorming. Parker prefers pop-up multiple-choice prompts
(AskUserQuestion) when you need a decision from him.

---

## 1. The game in one paragraph

**Build an Animatronic** is a Roblox "Build a ___" game styled after **Build an AI**. You start in
a run-down workshop behind a closed pizzeria. You order parts on the workshop computer, and they
arrive as crates. You carry each part to a skeleton on the build stand and snap it into its
socket, then plug the bot into the wall and flip a lever. It boots up and earns money **per
minute**: full pay on the pizzeria stage, 25% on display pads. Parts are swappable, with two
locked rules: **frame size** (Small, Standard, Giant) and **power budget** (total watts must fit
the power core). The tone is **cute by day, creepy by night**: at night, bots glitch and wander
off, and you reset them, with light scares and no jumpscares. Every player gets their own
workshop and pizzeria on a 6-player server and can visit others. There are 6 **original**
animatronics, with no FNaF characters, names or likeness. The first version is the workshop plus
the first pizzeria, 47 catalog parts, day/night, saving, delivered as one `.rbxlx` that opens and
plays immediately (built stand-in parts) plus a model pack Parker imports once.

## 2. Every decision Parker made (pop-up answers)

| Question | Parker's answer |
|---|---|
| How building works | **Hands-on like Build an AI**: carry parts, snap into sockets, plug in, flip a lever |
| How bots earn money per minute | **Both**: stage shows (full) and display pads (reduced) |
| Tone | **Cute by day, creepy by night** (light scares, no gore) |
| Which parts are NOT swappable | **Frame sizes** and **power requirements** |
| Multiplayer | **Own workshop, can visit** others on a shared server |
| Models | **Generated 3D models** (Meshy), **every part generated separately** (30 generations) |
| Meshy account | **Pro or higher** (signed in; 1,300 credits at start) |
| Delivery | **Ready-to-open place file** (.rbxlx) |
| First version size | **Solid first slice**: workshop + first pizzeria, 6 characters, ~40+ parts, day/night, saving |
| Design approval | **Approved, but textured models** (Meshy paints textures; no in-game repaint, so an eye-glow color picker replaces the paint station) |
| Execution | **Separate helper per task** (superpowers subagent-driven-development: implementer + reviewer per task) |

Earlier, Parker said he was "thinking more game styles like **Build an AI**". That reference
drives the hands-on feel.

My calls inside the approved design: the 6 characters (Pip the penguin, Tinker the clockwork
mouse, Bramble the badger, Lulu the llama, Ollie the owl, Big Bruno the walrus); one build
stand; pads at 25% of stage pay; 6-minute days and 2-minute nights; offline earnings at 50% for up
to 3 hours; reputation stars 0–5 unlocking parts; memory-only saves until the place is published.

## 3. Research findings (what the design borrows)

- **Build an AI** (Roblox, by "dog go brrrrr"): you start in a garage with $150 and loose parts,
  and fit six parts into a PC case: processor socket, cooler on top, SSD in the drive bay, PSU
  in the lower bay, RAM slot, GPU slot. Then you plug a black power lead into the wall and a blue
  network lead into the router, and press the power button. A desk Terminal starts training a
  model (Gen 0 Autocomplete → Gen 1 Chatterbox → Gen 2 Study Buddy). Pay is per minute per TF of
  compute ($7.50/min/TF at Gen 0), shipping a generation unlocks better cards, and cards need
  enough RAM and power. Orders come from the "Rigstock" store in an in-game Browser and arrive as
  boxes; empty boxes get flattened into a recycling bin for cash. An Electrician raises power
  capacity; power strips and network switches add sockets and ports; heat slows rooms down.
  Progression goes Garage → Apartment → Small Warehouse → Warehouses. Monetization: Starter
  Pack R$99, 2x Compute R$299.
  Sources: https://allthings.how/build-an-ai-starter-guide-first-tower-to-gen-2-study-buddy/ ·
  https://www.rosenberryrooms.com/roblox-build-an-ai-beginners-guide/ ·
  https://progameguides.com/roblox/roblox-build-an-ai-beginners-guide/
- **Build, Fight, Steal** (1 Stud Studio): parts on a conveyor; a bench builds a robot from a
  head, a torso and two pairs of limbs; 10 front platforms earn income; unlocked bases can be
  raided; the lock lasts 2 minutes; rebirth trades robots and cash for a multiplier.
  https://widgets.sportskeeda.com/roblox-news/build-fight-steal-a-beginner-s-guide
- **Build A Brainrot**: buy parts and craft them into an earning character; players can steal
  parts. https://builtbybit.com/resources/build-a-brainrot.113003/
- **Steal a Brainrot**: rarity sets the price and the income per second; conveyor or stealing;
  rebirth multiplier. https://allthings.how/steal-a-brainrot-brainrots-rarities-and-prices-full-list/
- **Mix a Brainrot**: a spin machine mixes head, body and legs (~300k named combos); Golden and
  Rainbow parts; hats, wings, auras and trails; a collection book; weather mutations.
  https://www.roblox.com/games/138201233499485
- **FNaF on Roblox and fan games**: existing Roblox FNaF tycoons use the real characters (a
  takedown risk, which we avoid). *Five Nights at Candy's* is praised for an original cast. A
  popular Roblox FNaF game is about customizing your own animatronic. We borrow the mood only:
  pizzeria stage, metal skeletons in costumes, cute turning creepy.
- **Roblox constraints found**: meshes must be uploaded by the place owner, so a place file can't
  carry them (hence stand-ins plus a one-time Import 3D). Baking meshes at runtime with
  EditableMesh needs an ID-verified 13+ creator with opt-in, and memory caps hit after a handful
  of meshes, so it's ruled out.
  https://create.roblox.com/docs/reference/engine/classes/EditableMesh
- **Meshy pricing**: text-to-3d is 20 credits per preview mesh plus 10 per texture refine (30 per
  part), and the API needs the Pro plan. Pro allows **10 queued tasks at once** (submitting more
  gives an HTTP 429 `NoMorePendingTasks`). https://docs.meshy.ai/en/api/pricing

## 4. Where things stand

| Step | Status |
|---|---|
| Brainstorm and design doc | ✅ approved: `docs/superpowers/specs/2026-12-11-build-an-animatronic-design.md` (Appendix A) |
| Implementation plan (17 tasks) | ✅ written: `docs/superpowers/plans/2026-12-11-build-an-animatronic.md` (Appendix B) |
| Execution ledger and rulings R1–R9 | `.superpowers/sdd/2026-12-11-build-an-animatronic/progress.md` and `global-context.md` (in the project zip) |
| Git | repo with branch `feature/v1`; one commit so far (`f2019a4` docs) |
| **Task 1** (skeleton, test harness, catalog) | 🟡 **in progress, uncommitted and unreviewed.** A helper was mid-way when this snapshot was taken. Files present: `default.project.json`, `src/shared/{Types,Config,Characters}.luau`, `src/server/Main.server.luau`, `src/client/Main.client.luau`, `tests/{loader,run,check,catalog.spec}.luau`. `src/shared/PartCatalog.luau` is **not written yet**. Finish Task 1 from its brief, then run its tests and the Rojo build. |
| Task 6 (Meshy, 30 parts) | ✅ generated and downloaded (`assets/meshy/glb/*.glb`, previews in `assets/meshy/thumbs/`, contact sheet `assets/meshy/contact_sheet.png`). 900 credits used; **balance 400**. **12 parts need fixing**, see §5. |
| Tasks 2–5, 7–17 | ⏳ not started |

## 5. Model check: 12 parts need fixing

Meshy turned several limbs and bodies into tiny full characters (a head on top of an arm, a face
on a chest). Heads and props are all good.

| Part | Preview task | Textured task (refine) | Check |
|---|---|---|---|
| Head_Pip | `01a26675-e794-77ce-8e5d-ac23d475df2b` | `01a26679-c9f5-70ec-9285-d9cc1337aa5d` | ✅ |
| Body_Pip | `01a26676-b2c0-727e-a6e8-4024f4d61078` | `01a26679-cfcb-7408-ab9e-ddae17047eed` | ⚠️ has feet at the bottom (trim or accept) |
| ArmR_Pip | `01a26676-cd31-7748-9ec8-e6a559682e51` | `01a26679-d5c7-70b6-b038-0eca697198a2` | ⚠️ small bow tie on the arm |
| LegR_Pip | `01a26676-e41b-70e5-9dfa-6e1690c25f5c` | `01a26679-dc03-7539-88dd-8a057442f6de` | ⚠️ bow tie at the top |
| Prop_Pip | `01a26676-fdd5-71c7-8335-b8532b518f04` | `01a26679-e1f1-75d1-a47a-f771b461da17` | ✅ |
| Head_Tinker | `01a26677-13cf-72ff-b26d-d91eca951d07` | `01a2667f-6cb0-778a-916a-a9759ff7bfc5` | ✅ |
| Body_Tinker | `01a26677-29fb-7267-be27-abce938ee547` | `01a2667f-73c8-7412-b07a-3c08939a7890` | ❌ ears on top |
| ArmR_Tinker | `01a26677-404b-713a-bea9-f20c566d0ae5` | `01a2667f-7ad7-71da-a969-d98831cf163d` | ❌ mini mouse head on top |
| LegR_Tinker | `01a26677-6f32-72cf-a022-61d55540c4dd` | `01a2667f-822d-7393-917e-e68e454889e4` | ❌ mini mouse head on top |
| Prop_Tinker | `01a26677-8400-748e-a502-84ec90b2a788` | `01a2667f-8959-7787-bae1-a96901e20d44` | ✅ |
| Head_Bramble | `01a26677-9891-7462-8541-3728f59cf611` | `01a2667f-9019-747f-aa23-085301d6e4f3` | ⚠️ comes with vest shoulders (bust) |
| Body_Bramble | `01a26677-aefd-7316-87ad-5db5ddef1dd1` | `01a2667f-9699-70c0-a550-3f3aebd09b56` | ✅ |
| ArmR_Bramble | `01a26677-ddf9-7159-a7be-14cbd61aa270` | `01a2667f-9d20-754e-92ec-b80a985a5f87` | ✅ |
| LegR_Bramble | `01a26677-f3a9-7009-a8d9-23532a3e081e` | `01a2667f-a428-772d-baa7-9605d805ab9a` | ✅ |
| Prop_Bramble | `01a26678-2553-74e8-8aab-d8c4e8b0b983` | `01a2667f-ab89-709c-a1fd-41c4bf610dc4` | ✅ |
| Head_Lulu | `01a26678-53da-7688-aaca-99c50f8dc42b` | `01a26680-68dc-759a-bd53-e2d3598c0480` | ✅ |
| Body_Lulu | `01a26678-6656-7375-a0bc-d4b912fa0c0a` | `01a26680-6fc5-70e0-ac6d-efeede9be65b` | ❌ ears on top |
| ArmR_Lulu | `01a26678-7af0-76ba-a91c-8e1cb0488019` | `01a26680-7666-74f4-a1e3-06a32645af7f` | ❌ is a tiny full llama |
| LegR_Lulu | `01a26678-90cd-70fa-a603-4584b3e4a1bf` | `01a26680-7d89-7444-b7e4-faeedb579e99` | ❌ is a tiny full llama |
| Prop_Lulu | `01a26678-bef6-70d7-9c48-6b4bbfdc8092` | `01a26680-8450-7324-9a94-e26efb50361b` | ✅ |
| Head_Ollie | `01a26678-d8f7-70d5-8001-7b7b089f7e46` | `01a26680-8b2a-7745-aa20-7a1d167edde3` | ✅ |
| Body_Ollie | `01a26678-ec67-726c-be8c-e838f17ef62a` | `01a26680-91f9-73c4-ab3a-129e98d251dd` | ❌ owl face on the chest |
| ArmR_Ollie | `01a26678-ff8b-75e0-b5bb-33a180cc51a6` | `01a26680-989b-73e2-afcd-6a088ea4a318` | ❌ is a tiny full owl |
| LegR_Ollie | `01a26679-2e24-70ae-9b2e-4af179fcee2b` | `01a26680-9f26-71c7-a670-0d6a1300107e` | ❌ owl face on top |
| Prop_Ollie | `01a26679-4343-74fa-8a7b-b918c694b82f` | `01a26680-a5f3-7391-a446-de1d3777e878` | ✅ |
| Head_Bruno | `01a26679-579c-70dd-ad42-87cf2e972251` | `01a26681-6126-764f-beec-02ddd16f1964` | ✅ |
| Body_Bruno | `01a26679-6e09-712d-a787-66542fcc37e5` | `01a26681-6722-7043-a445-feff9044722c` | ❌ tusks and whiskers on the chest |
| ArmR_Bruno | `01a26679-836d-7596-9dda-ad37e9e829cc` | `01a26681-6d5c-77e0-ac88-e4efb4828371` | ❌ walrus head on top |
| LegR_Bruno | `01a26679-9c79-76bf-b4c0-124355f2cc54` | `01a26681-73d3-7207-8121-5734cb3713b0` | ❌ walrus head on top |
| Prop_Bruno | `01a26679-b2b5-7266-964a-8e55a9e07c5a` | `01a26681-7a72-7555-91bd-a0787da4094e` | ✅ |

**Recommended fix** (needs Parker's OK, since it costs credits): regenerate the 12 ❌ parts with
prompts that **don't name the animal** for limbs and bodies, to avoid a face appearing. For
example: "single mechanical robot arm covered in a lavender fluffy wool costume sleeve with a
gold cuff, ending in a lavender wool hand, no head, no face, no eyes, isolated limb object, …".
12 × 30 = **360 credits** (400 available). A free alternative for the limbs that only have a
small head on top: cut the top ~25% off in `tools/mesh/normalize.py` with trimesh
(`slice_plane`) and check the renders. The ⚠️ parts are usable as they are.

## 6. Resume steps (on Parker's PC, in Claude Code)

1. Unzip `build-an-animatronic-project.zip` into a working folder (it includes `.git` and the
   `.superpowers` ledger). Unzip `animatronic-models.zip` into `assets/meshy/` (or step 3).
2. Install the toolchain:
   - **Rojo 7.7.1** and **Lune 0.11.2**: easiest with Rokit (`rokit add rojo-rbx/rojo@7.7.1`,
     `rokit add lune-org/lune@0.11.2`), or `cargo install rojo --locked` and
     `cargo install lune --locked`.
   - **Node.js 22.12+** (for `meshy-cli@0.4.0` via `npx`).
   - **Python 3** with `pip install trimesh numpy pillow scipy` (mesh normalize, pack, renders;
     add `pyrender` or `matplotlib` for preview renders).
   - The **Rojo Studio plugin** if you want live sync (optional; delivery is a built `.rbxlx`).
3. Meshy on this PC: `npx --yes meshy-cli@0.4.0 auth login` (browser sign-in, same account). To
   re-download the 30 finished models without paying again:
   `python tools/meshy/download_by_ids.py` (uses the task ids in `assets/meshy/state.json`).
4. Decide the 12 bad parts with Parker (pop-up), then regenerate or trim. For regeneration,
   update `tools/meshy/prompts.json` for those keys, clear those keys' `preview`/`refine` fields
   in `state.json`, init a Meshy project (`npx meshy-cli@0.4.0 project init --root
   assets/meshy/meshy_output --name animatronic-parts --task-id <any existing preview id>
   --task-type text-to-3d --workspace assets/meshy`), then run
   `python tools/meshy/run_generation.py --project-dir <printed project_dir>`. It's resumable
   and handles the 10-task queue limit.
5. Continue the plan with superpowers **subagent-driven-development** (Parker's choice): the
   ledger is `.superpowers/sdd/2026-12-11-build-an-animatronic/progress.md`, so read
   `references/resuming.md` of that skill. Finish **Task 1** (brief: `task-1-brief.md`), get it
   reviewed, then do Tasks 2, 3, 4, 5, 7 (normalize and pack the meshes), and 8–17 in order.
   Ruling R8 put Task 6 (Meshy) with the controller, and it's done apart from §5.
6. Use the Roblox plugin skills where the plan says to: `roblox-dev:roblox-datastores` (Task 4),
   `roblox-dev:roblox-security` and `roblox-architecture` (Task 9), `roblox-dev:roblox-ui` and
   `frontend-design` (Task 14), and `roblox-dev:review` (Task 16).
7. Deliver `dist/BuildAnAnimatronic.rbxlx`, `dist/AnimatronicParts.glb` and
   `dist/HOW-TO-IMPORT.md` (Task 17). On a PC with Studio, Claude Code can also open the place
   and playtest.

### Prompt to paste into Claude Code

> Read HANDOFF.md in this folder. It's the full context for my Roblox game "Build an
> Animatronic" (design approved, 17-task plan, Meshy models generated). Set up the toolchain in
> §6, re-download the models if `assets/meshy/glb` is empty, ask me with pop-up questions how to
> fix the 12 bad model parts in §5, then continue the plan from Task 1 using subagent-driven
> development with the existing ledger.

## 7. Notes and gotchas

- Parker previously pasted scripts into Studio by hand. This project is built with Rojo and
  delivered as a ready-to-open `.rbxlx`, so no pasting is needed.
- Roblox MeshParts can't be mirrored with negative scale, so the left arm and leg meshes are
  mirrored copies made in Python (`ArmL_*`, `LegL_*`). Pack meshes face −Z, Y up, and are named
  `Head_<Char>`, `Body_<Char>`, `ArmL/ArmR_<Char>`, `LegL/LegR_<Char>`, `Prop_<Char>`.
- Roblox texture uploads are capped at 1024 px, so downscale Meshy's 2k textures in the pack step.
- DataStores only work in a published place with Studio API access on. The game must still play
  (memory-only mode with an on-screen notice).
- Never include FNaF names, characters or logos anywhere.

---

## Appendix A: Design doc (approved)

## Build an Animatronic — Design

Status: approved by Parker (with textured models) · 2026-12-11

### 1. Intent

A Roblox "Build a ___" game in the style of **Build an AI**: you assemble machines by hand from
physical parts, power them on, and they earn money every minute. Here the machines are
**animatronics** for your own pizzeria. The mood comes from FNaF and the fan-game scene (stage
shows, metal skeletons inside costumes, cute by day and unsettling at night), but every
character, name and design is original.

Success for the first version: someone opens the place file in Studio, presses Play, and gets
the whole loop: build the first bot in about 3 minutes, open the pizzeria in about 12 minutes,
and play for a few hours across 6 characters, with progress saved.

### 2. Goals, non-goals, anti-goals

**Goals**
- A hands-on build loop: order parts, carry them, snap them into sockets, plug in, power on.
- Swappable parts with two locked rules: **frame size** and **power budget**.
- Earning per minute from **stage shows** (full rate) and **display pads** (reduced rate).
- **Cute by day, creepy by night**: bots glitch and wander, you reset them. No jumpscares.
- Every player gets their own workshop and pizzeria on a shared server, and can visit others.
- Saving, plus offline earnings.
- 6 original animatronics with Meshy-generated models (30 parts), playable with stand-ins
  before the models are imported.
- Works on PC and mobile: proximity prompts and tap targets, with scaled UI.

**Non-goals for v1** (they can come later)
- Robux purchases (gamepasses and developer products), rebirth, trading, stealing.
- Venues beyond the workshop and the first pizzeria.
- Custom music or voice lines. Sound slots are wired up but use Roblox's built-in sounds.

**Anti-goals** (a failure even if everything else works)
- Any FNaF character, name, logo or likeness.
- Gore, jumpscares or anything that pushes the age rating up.
- Lost saves.
- Remotes a cheater can use to grant cash or parts.
- A game that does nothing until the models are imported.

### 3. Decided by Parker

| Topic | Decision |
|---|---|
| Building | Hands-on, like Build an AI |
| Earning | Both stage shows and display pads |
| Tone | Cute by day, creepy by night |
| Locked parts | Frame sizes and power requirements |
| Multiplayer | Own workshop on a shared server, can visit others |
| Art | Meshy 3D models, **every part generated separately**, **textured** (30 generations, about 900 credits) |
| Meshy account | Pro or higher |
| Delivery | One ready-to-open place file |
| Scope | Solid first slice: workshop + first pizzeria, 6 characters, about 40+ parts, day/night, saving |

### 4. Approaches considered (models)

| Approach | Trade-off | Outcome |
|---|---|---|
| Whole bots cut at the joints (6 generations) | Cheapest, and each bot's parts match; the cuts need checking | Not picked |
| **Every part generated separately (30 generations)** | Most control per part, and any part can be redone alone; parts of one character may differ slightly in style; about 4x the credits | **Picked** |
| Meshy heads and props only | Cheaper, but a mixed look (detailed heads on blocky bodies) | Not picked |
| Baking meshes into the place file at runtime (EditableMesh) | No import step, but it needs an ID-verified creator and opt-in, and memory caps stop it after a handful of meshes | Ruled out |

With every approach, Roblox requires models to be uploaded by the place owner. So the game ships
with **built stand-in parts** and a **model pack**. Parker imports the pack once (Studio,
Import 3D), and the game swaps every stand-in for its model by name.

### 5. The game

#### 5.1 World and plots
- A small town square ("Gearwood Lane") with **6 plots** around it. Max 6 players per server.
- Each plot has:
  - **Workshop** (the starting garage): a roll-up delivery door with a crate drop zone, the
    **build stand** (one skeleton stand with glowing sockets), a **parts shelf**, the
    **computer** (shop), wall sockets, a **fuse box**, a recycling bin,
    and **4 display pads**.
  - **Pizzeria** (locked at first behind a "Grand Opening" barrier with a price sign): a dining
    hall with tables, simple bobbing audience figures, and a **stage with 3 spots**, curtains and
    stage lights. A backstage door links it to the workshop.
- A sign at each plot shows the owner's name, their reputation stars and their bot count.

#### 5.2 Animatronic anatomy

| Slot | Required to boot | Size-locked | Draws power | Notes |
|---|---|---|---|---|
| Frame (skeleton) | yes | defines the size | no | Small, Standard or Giant |
| Power core | yes | no | supplies it | Capacity in watts |
| Motors | yes | yes | yes | Biggest Showpower driver |
| Eyes | yes | no | yes | Glow; turn red when wandering |
| Voice box | no | no | yes | |
| Head shell | yes | yes | yes | Costume |
| Body shell | yes | yes | yes | Costume |
| Left arm / right arm | yes | yes | yes | One arm part fits either side (mirrored) |
| Left leg / right leg | yes | yes | yes | Same |
| Prop | no | no | yes | Hat or instrument |

**Locked rule 1, frame size:** costume shells and motors only fit a frame of their size.
**Locked rule 2, power:** the sum of every part's draw can't exceed the core's capacity, or the
bot won't boot. ("Core overloaded: needs 145W, core gives 120W.")

#### 5.3 Building (hands-on)
1. Buy on the computer. Parts arrive a few seconds later as **crates** at the delivery door.
2. Use the crate's prompt ("Open") and the part pops into your hands. One carried item at a time,
   held in front of you.
3. At the build stand, the matching socket glows. The prompt reads "Install Pip Head". If the
   part doesn't fit, the prompt explains why ("Wrong size: Standard part, Small frame") and
   won't install. If the slot is taken, it reads "Swap" and the old part goes into your hands.
4. With empty hands, tap any installed part to take it off.
5. "Store" (G, or the on-screen button) puts the carried part on the shelf. The shelf UI lists
   every part you own; "Take" puts one in your hands, and "Sell" gives back 50%.
6. When every required slot is filled: "Plug in" (a cable runs to the wall socket), then
   "Power on" (a lever). Boot sequence: eyes flicker, sparks, head turn, a jingle, "ONLINE".
7. "Deploy" opens a picker of free display pads and stage spots, and the bot moves there.
   "Bring back" on a deployed bot returns it to the stand (only if the stand is empty).
8. Customize: pick each bot's eye-glow color from a 12-color palette at the stand. Bots can be
   named (filtered through Roblox's text filter), shown on a nameplate. Costume shells keep
   Meshy's painted textures, so they aren't recolorable.

#### 5.4 Earning
- **Showpower (SP)** = sum of part SP × set bonus × condition.
  - Set bonus: all 6 costume pieces from one character = ×1.5; with that character's own prop as
    well = ×1.75.
  - Condition: Glitched = ×0.5 (see night).
- **Stage spot:** SP × stage rate per minute. **Display pad:** 25% of the stage rate.
- **Venue circuit:** powered bots also draw from the venue's circuit, so you can't power more
  than it supplies. Fuse box upgrades raise it (4 levels).
- Cash is credited every 5 seconds, with floating "+$" pops. The HUD shows total $/min.
- **Offline earnings:** 50% of your rate for up to 3 hours, shown in a "While you were away"
  popup.

#### 5.5 Reputation and unlocks
- Lifetime earnings raise **reputation stars (0–5)**. Each star unlocks new catalog parts, the
  way shipping a new AI generation unlocks better cards in Build an AI.
- The pizzeria costs cash and needs 1 star.

#### 5.6 Day and night (server-wide clock)
- **Day** (about 6 minutes): stage bots perform. Procedural dancing synced to a beat, cycling
  stage lights, a cheering audience.
- **Night** (about 2 minutes): lighting drops, the hall lights flicker, income halves, and each
  running bot has a chance (about 35%, at most 3 per plot) to **wander**. Wandering bots leave
  their spot, appear at waypoints around the workshop and pizzeria, turn their heads to follow
  you, show red eyes, and shift position every 25–40 seconds while the lights flicker. They earn
  nothing while wandering.
- **Reset:** walk up and use "Reset". The bot glides home.
- **At dawn**, unreset bots snap home **Glitched** (half Showpower) until the next dawn, or until
  you pay a small "Reboot" fee (2 minutes of that bot's earnings).
- Night events only happen to players who are in the game.

#### 5.7 Visiting
- Anyone can walk into anyone's pizzeria. During the day, a visitor can use "Applaud" at the
  stage (60-second cooldown per visitor per plot). The owner gets 30 seconds of stage income and
  the visitor gets a small tip.

#### 5.8 Goals (tutorial)
A goal tracker (top-left) with a guide beam: open your starter crates → install the frame →
fill every slot → plug in and power on → deploy to a pad → buy your first costume part → reach
1 star → open the pizzeria → put a bot on stage → reset a wanderer at night → complete a full
character set.

#### 5.9 Interface
- **HUD:** cash, $/min, stars, a day/night clock, the carried item, and a Store button.
- **Screens:** shop (category tabs; cards with a size badge, SP, watts, price and a lock if the
  star level is too low), shelf, deploy picker, eye-color palette, rename, fuse box, a "While you
  were away" popup, and toast messages.
- **Look:** a pizzeria-arcade style. Deep navy panels, marquee-bulb yellow accents, chunky rounded
  type (Luckiest Guy headings, Builder Sans body). At night the accents shift to red.

### 6. Characters (original)

| # | Name | Animal | Frame | Prop | Colors | Personality |
|---|---|---|---|---|---|---|
| 1 | Pip | Penguin | Small | Tap cane | Navy, cream, orange beak | Tap-dancing showoff |
| 2 | Tinker | Clockwork mouse | Small | Wind-up key | Brass, rose | Nervous little inventor |
| 3 | Bramble | Badger | Standard | Banjo | Charcoal, white stripe, moss green vest | Folksy bandleader |
| 4 | Lulu | Llama | Standard | Microphone | Lavender, gold | Diva singer |
| 5 | Ollie | Owl | Standard | Magician's top hat | Teal, plum, gold | Stage magician |
| 6 | Big Bruno | Walrus | Giant | Tuba | Slate blue, ivory tusks, red bow tie | Gentle giant, brass section |

There's also a **Scrap** costume set: built parts only, no model. It's the starter set in
Small size.

**Meshy prompts:** each part is generated on its own (for example, "stylized toy-like animatronic
penguin mascot head, chunky rounded shapes, visible bolts and seams, isolated head only, game
asset"). Models are **textured by Meshy** (Parker's choice): preview mesh plus texture pass,
about 30 credits a part, about 900 total, with PBR maps so Studio imports them with a
SurfaceAppearance. Stand-ins before import use each character's colors. Separate glowing eye
parts give the faces life.

### 7. Parts catalog (starting numbers; final values tuned by a pacing simulation)

Pacing targets: first costume piece in about 2 minutes, full Pip set in about 8, 1 star in about
6, pizzeria in about 12, first Standard bot in about 20, 3 stars in about 1 hour, 5 stars in
about 3–4 hours.

| Category | Parts (size · watts · SP · price · stars) |
|---|---|
| Frames | Small (starter) · Standard ★1 · Giant ★4 |
| Power cores | Pocket 120W ★0 · Ember 300W ★1 · Volt 700W ★3 · Titan 1600W ★5 |
| Motors | Small Servo · Small Turbo ★1 · Standard Servo ★1 · Standard Turbo ★3 · Giant Hydraulics ★4 · Giant Turbo ★5 |
| Eyes | Bulb ★0 · Glow ★1 · Spotlight ★3 |
| Voice boxes | Squeaker ★0 · Crooner ★2 · Stadium ★4 |
| Costumes (head, body, arm, leg) | Scrap ★0 (starter) · Pip ★0 · Tinker ★1 · Bramble ★1 · Lulu ★2 · Ollie ★3 · Big Bruno ★4 |
| Props | Tap Cane ★0 · Wind-Up Key ★1 · Banjo ★1 · Microphone ★2 · Magic Top Hat ★3 · Tuba ★4 |
| Venue | Pizzeria (★1) · Fuse box levels 1–4 |

That's 47 catalog parts. Starter kit (free): Small frame, Pocket core, Small servos, Bulb eyes,
and the full Scrap costume.

### 8. Technical design

- **Project:** Rojo layout (`src/server`, `src/client`, `src/shared`), strict Luau, ModuleScript
  services, no `_G`. It's built into one `.rbxlx` with the map **baked in** (generated at build
  time with Lune, so it's visible and editable in Studio).
- **Shared data modules:** `PartCatalog`, `Characters`, `Config` (rates, timings, sound IDs),
  `BotRules` (validation, Showpower, power totals; pure and unit-tested), `Types`.
- **Server services:** `DataService` (session-locked saves, schema version, autosave,
  BindToClose), `PlotService` (assigning plots), `ShopService` + `DeliveryService` (crates),
  `CarryService` (the one held item), `BuildService` (install, swap, remove, plug in, power),
  `BotService` (bot models, deploy, retrieve), `EconomyService` (5-second ticks, offline
  earnings, reputation), `NightService` (cycle, wanderers, reset and reboot), `VisitService`
  (applause), `GoalService`.
- **Client controllers:** HUD, shop, shelf, deploy, eye color, rename, goals and beam, stage and
  bot animation (procedural Motor6D motion, run only for nearby bots), night effects, carried
  item visuals, toasts.
- **Interactions:** world actions use server-side ProximityPrompts (distance is checked by the
  engine). UI actions use a small set of RemoteFunctions and RemoteEvents with type, ownership,
  cash and rate-limit checks. The client never reports money, Showpower or results.
- **Save data (v1):** cash, lifetime earnings, stars, inventory `{partId: count}`, bots
  `{id, name, parts{slot→partId}, eyeColor, spot, plugged, powered, glitched}`,
  pending crates, pizzeria owned, fuse level, goal progress, last-online time.
- **Model pipeline:** Meshy text-to-3d (preview, then a texture pass, low poly target) → download GLB → normalize
  with Python (center, upright, facing, a 3–5k triangle budget) → one `AnimatronicParts.glb`
  with meshes named like `Head_Pip` and `Arm_Bramble` → Parker imports it in Studio and drops the
  model into ServerStorage (the game also picks it up from Workspace automatically). The bot
  builder looks each part up by name, sizes it to its slot's box, places it relative to the
  skeleton's joints, and keeps the model's own texture. If a model is missing, it uses the
  built stand-in.
- **Unpublished place:** Roblox only allows DataStores in published places with Studio API
  access turned on. Until then `DataService` runs in memory-only mode with an on-screen notice,
  so Play still works on first open (my call).
- **Testing:** Lune unit tests for the pure modules (catalog integrity, rules, Showpower, power,
  economy, night state, data migration); a pacing simulation; Luau strict type checks; Selene
  lint; a security and DataStore review pass with the Roblox reviewer.
- **Delivery:** `BuildAnAnimatronic.rbxlx`, `AnimatronicParts.glb`, and a one-page import and
  publish guide.

### 9. Left to the builder
Exact prices, wattages, SP and rates (tuned by simulation against the pacing targets); map
geometry and decoration; animation curves; exact palette values; waypoint placement; stand-in
shapes.

---

## Appendix B: Implementation plan

## Build an Animatronic Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A ready-to-open Roblox place file (`BuildAnAnimatronic.rbxlx`) plus an importable model pack (`AnimatronicParts.glb`) for the hands-on animatronic builder described in the spec.

**Architecture:** Rojo project with strict-Luau ModuleScript services (server), controllers (client) and pure shared rule modules. The map is generated by a Python script into a Rojo `.model.json` and baked into the place. Meshy models are normalized and packed by Python. At runtime, `PartVisuals` swaps stand-ins for pack meshes by name.

**Tech Stack:** Luau (Roblox), Rojo 7 (built from crates.io), Lune (tests, place validation, pacing sim), Python 3 + trimesh + pyrender/matplotlib (mesh normalize, packing, preview renders, map generation), Meshy CLI 0.4.0.

**Spec:** `docs/superpowers/specs/2026-12-11-build-an-animatronic-design.md`

### Global Constraints

- Original characters only: Pip (penguin, Small), Tinker (clockwork mouse, Small), Bramble (badger, Standard), Lulu (llama, Standard), Ollie (owl, Standard), Big Bruno (walrus, Giant), plus the Scrap starter set. No FNaF names, likenesses or logos anywhere (code, UI, prompts, file names).
- No jumpscares or gore. The night is "lights flicker, bots wander, you reset them".
- Server-authoritative: the client never sends money, Showpower, prices or results, only intents (ids and names).
- 6 plots, 6 max players. 4 display pads and 1 build stand per workshop; 3 stage spots per pizzeria.
- Frame sizes: `Small` (scale 0.75), `Standard` (1.0), `Giant` (1.5). Costume shells and motors are size-locked; cores, eyes, voice boxes and props are universal.
- Rates from the spec: pad = 25% of stage, night income ×0.5, set bonus ×1.5 (×1.75 with the character's prop), glitched ×0.5, offline 50% capped at 3 h, day 360 s, night 120 s, wander chance 0.35, max 3 wanderers per plot, income tick 5 s, applause cooldown 60 s (owner gets 30 s of stage income), reboot fee = 2 min of that bot's income, sell = 50%.
- Pacing targets (simulation): first costume piece ≤ 2 min, full Pip set ≈ 8 min, ★1 ≈ 6 min, pizzeria ≈ 12 min, first Standard bot ≈ 20 min, ★3 ≈ 60 min, ★5 ≈ 3–4 h.
- Meshy: 30 generations (6 characters × head, body, right arm, right leg, prop), textured with PBR, ≤ ~900 credits. Any regeneration beyond that needs Parker's OK.
- Mesh budget ≤ 5,000 triangles per part. Pack mesh names: `Head_<Char>`, `Body_<Char>`, `ArmL_<Char>`, `ArmR_<Char>`, `LegL_<Char>`, `LegR_<Char>`, `Prop_<Char>`; meshes face −Z (Roblox forward), Y up.
- The game must be fully playable before the model pack is imported (stand-ins), and in an unpublished place (memory-only data with an on-screen notice).

### Review Focus

1. **Leaving with a part in hand or crates undelivered**: nothing is lost. The carried part returns to the shelf, and pending crates are restored on next join. *(Task 4: `ProfileSchema.reconcileOnLeave` test.)*
2. **DataStore load fails in a published game**: the player plays in memory, and their real save is **never** overwritten with defaults. *(Task 4: `DataPolicy.shouldSave` test.)*
3. **Model pack partly imported, misnamed, or placed in Workspace instead of ServerStorage**: each missing mesh falls back to its stand-in with no errors. *(Task 8: `MeshResolver.find` tests.)*
4. **Exploit calls**: unknown part ids, other players' bots or spots, NaN or huge numbers, spam, and over-long or unfiltered names are all rejected. *(Task 9: `Validate` tests and a rate-limit test.)*
5. **Editing a powered or deployed bot, or swapping a frame under size-locked parts**: refused with a reason, and circuit totals stay correct. *(Task 2: `BotRules.canRemove` and frame-swap tests.)*

---

### File Structure

```
default.project.json            Rojo tree (ReplicatedStorage.Shared, ServerScriptService.Server, StarterPlayerScripts.Client, Workspace.Map)
src/shared/  Config, Types, PartCatalog, Characters, BotRules, Economy, DayNight, Validate, Net (remote names + lookup)
src/server/  Main.server.luau, Data/{ProfileSchema, DataPolicy, DataService},
             Services/{PlotService, ShopService, DeliveryService, CarryService, BuildService, BotService,
                       EconomyService, NightService, VisitService, GoalService},
             Visuals/{MeshResolver, PartVisuals, StandIns, BotModel, Rig}
src/client/  Main.client.luau, UI/{Theme, Widgets, Hud, Shop, Shelf, DeployPicker, EyeColor, Rename, FuseBox, Toasts, Away, Goals},
             Fx/{BotAnimator, StageFx, NightFx, PromptFilter}
map/gen_map.py → map/Map.model.json ; map/render_topdown.py (check image)
tools/meshy/{prompts.json, run_generation.sh}, tools/mesh/{normalize.py, pack.py, render_parts.py}, tools/eye_offsets.json
tests/{loader.luau, run.luau, *.spec.luau}, tools/sim/pacing.luau, tools/validate_place.luau
dist/  BuildAnAnimatronic.rbxlx, AnimatronicParts.glb, HOW-TO-IMPORT.md
```

`tests/loader.luau` loads a `src/` module under Lune with a fake `script` whose `Parent.<Name>` resolves to sibling modules, so shared and server pure modules run unchanged.

---

#### Task 1: Project skeleton, test harness, catalog data

**Files:** Create `default.project.json`, `src/shared/{Config,Types,PartCatalog,Characters}.luau`, `tests/{loader,run}.luau`, `tests/catalog.spec.luau`; `git init`.

**Interfaces — Produces:**
- `Types`: `Size = "Small"|"Standard"|"Giant"`, `Kind = "Frame"|"Core"|"Motor"|"Eyes"|"Voice"|"Head"|"Body"|"Arm"|"Leg"|"Prop"`, `Slot = "Frame"|"Core"|"Motor"|"Eyes"|"Voice"|"Head"|"Body"|"ArmL"|"ArmR"|"LegL"|"LegR"|"Prop"`, `PartDef = {id, name, kind, size: Size?, character: string?, price, sp, watts, capacity: number?, stars, description}`, `Parts = {[Slot]: string}`.
- `PartCatalog.get(id): PartDef?`, `PartCatalog.list(): {PartDef}` (shop order), `PartCatalog.slotsFor(kind): {Slot}`, `PartCatalog.STARTER_KIT: {string}`, `PartCatalog.meshName(id, slot): string?`.
- `Characters.ORDER: {string}`, `Characters.get(id) -> {id, name, animal, size, propId, colors: {primary, secondary, accent}: {number} (RGB 0–255), features: {ears, snout}, eyeOffset: {x,y,z}?}`.
- `Config`: every constant in Global Constraints, plus `SIZE_SCALE`, `STAR_THRESHOLDS = {500, 3000, 15000, 60000, 250000}` (initial), `FUSE_LEVELS`, `PIZZERIA = {price, stars = 1}`, `EYE_COLORS` (12 RGB), `SOUNDS` (rbxasset paths, may be empty).
- Catalog ids: `frame_small|frame_standard|frame_giant`, `core_pocket|core_ember|core_volt|core_titan`, `motor_small|motor_small_turbo|motor_standard|motor_standard_turbo|motor_giant|motor_giant_turbo`, `eyes_bulb|eyes_glow|eyes_spot`, `voice_squeak|voice_crooner|voice_stadium`, `<char>_head|_body|_arm|_leg` for `scrap,pip,tinker,bramble,lulu,ollie,bruno`, `prop_cane|prop_key|prop_banjo|prop_mic|prop_tophat|prop_tuba`. Star gates as in spec §7.

- [ ] **Step 1: Write `tests/catalog.spec.luau`**: every part has a unique id, a price ≥ 0, sp ≥ 0, watts ≥ 0 and stars 0–5; every Motor/Head/Body/Arm/Leg has `size`; Core has `capacity > 0`; every character's 4 costume ids and `propId` exist with matching size; the starter kit is `frame_small, core_pocket, motor_small, eyes_bulb, scrap_head, scrap_body, scrap_arm×2, scrap_leg×2`; the starter kit's watts ≤ `core_pocket.capacity`; `slotsFor("Arm") == {"ArmL","ArmR"}`; `meshName("pip_arm","ArmL") == "ArmL_Pip"`; `meshName("scrap_head","Head") == nil`.
- [ ] **Step 2: Run** `lune run tests/run.luau catalog`. Expected: FAIL (modules missing).
- [ ] **Step 3: Implement** the four shared modules, the loader and the runner (runner prints `PASS n / FAIL n` and exits non-zero on failure).
- [ ] **Step 4: Run** the tests. Expected: PASS. Then `rojo build -o dist/smoke.rbxlx`. Expected: builds.
- [ ] **Step 5: Commit** `feat: project skeleton, catalog, test harness`.

#### Task 2: BotRules (size lock, power, completeness, Showpower)

**Files:** Create `src/shared/BotRules.luau`, `tests/botrules.spec.luau`.

**Interfaces — Produces:**
- `BotRules.REQUIRED: {Slot}` = Frame, Core, Motor, Eyes, Head, Body, ArmL, ArmR, LegL, LegR.
- `BotRules.frameSize(parts): Size?`
- `BotRules.canInstall(parts, partId): (ok: boolean, slot: Slot?, reason: string?, swapsOut: string?)`. No frame yet → only a Frame installs ("Install a frame first"). A size mismatch gives `"Wrong size: <Size> part, <Size> frame"`. An Arm or Leg picks the free side, left first; if both are full, it swaps the left. A frame swap is refused while any size-locked part is installed ("Remove costume and motors first").
- `BotRules.canRemove(parts, slot, powered: boolean, deployed: boolean): (boolean, string?)`. Refused while powered ("Power off first") or deployed ("Bring it back to the stand first"); the frame only comes off when it's the last part.
- `BotRules.missing(parts): {Slot}`, `BotRules.powerDraw(parts): number`, `BotRules.capacity(parts): number`
- `BotRules.checkBoot(parts): (boolean, string?)`. Fails with `"Missing: <slots>"` or `"Core overloaded: needs <d>W, core gives <c>W"`.
- `BotRules.setBonus(parts): (number, string?)` returns 1, 1.5 or 1.75 and the character id. `BotRules.showpower(parts, glitched): number` (rounded to 0.1).

- [ ] **Step 1: Write tests** for each rule above with concrete parts: a starter bot boots; `pip_head` on a Small frame is ok; `bramble_head` on a Small frame gives `"Wrong size: Standard part, Small frame"`; a 2nd arm goes to `ArmR` and a 3rd swaps `ArmL`; starter kit + `core_pocket` swapped for a too-weak core yields the "Core overloaded" message; `canRemove(…, "Head", true, false)` is false with "Power off first"; a full Pip set gives 1.5 and Pip set + `prop_cane` gives 1.75; a mixed set gives 1; glitched halves Showpower.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement** `BotRules`.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: bot rules`.

#### Task 3: Economy, DayNight, pacing simulation

**Files:** Create `src/shared/{Economy,DayNight}.luau`, `tests/economy.spec.luau`, `tests/daynight.spec.luau`, `tools/sim/pacing.luau`; modify `Config`/`PartCatalog` numbers.

**Interfaces — Produces:**
- `Economy.incomePerMinute(sp, spot: "Stage"|"Pad", isNight): number`, `Economy.starsFor(lifetime): number`, `Economy.nextThreshold(stars): number?`, `Economy.offline(ratePerMin, secondsAway): number`, `Economy.sellPrice(partId): number`, `Economy.fuseCapacity(level): number`, `Economy.fuseCost(level): number?` (the cost to reach `level + 1`), `Economy.rebootCost(botRatePerMin): number`, `Economy.applause(ownerStageRatePerMin, visitorStars): (ownerAmt, visitorAmt)`.
- `DayNight.phase(elapsed: number): ("Day"|"Night", progress: number, secondsLeft: number)`, `DayNight.clockTime(elapsed): number` (day maps to 7→19, night to 19→31 mod 24), `DayNight.isDawn(prevPhase, phase): boolean`.

- [ ] **Step 1: Write tests**: a pad pays 25% of the stage rate; night halves it; `offline(60, 4*3600)` = 60 × 0.5 × 180; `starsFor(STAR_THRESHOLDS[3])` = 3; `phase(0)` is Day, `phase(360)` is Night, `phase(480)` is Day; `rebootCost(r)` = 2r; `sellPrice` = floor(price × 0.5).
- [ ] **Step 2: Run.** Expected: FAIL. **Step 3: Implement.** **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Write `tools/sim/pacing.luau`**: a greedy player (always buys the highest SP-per-dollar affordable upgrade that fits the rules, fills pads then the stage, buys the pizzeria and fuses when needed, nights at 50% with one reset missed per night). It prints the minute each pacing milestone is hit. Tune catalog prices, SP and rates until every milestone is within ±25% of its target, and record the final table in the plan's appendix.
- [ ] **Step 6: Commit** `feat: economy, day/night, tuned catalog`.

#### Task 4: Save data (schema, policy, DataService)

**Files:** Create `src/server/Data/{ProfileSchema,DataPolicy,DataService}.luau`, `tests/profile.spec.luau`. Read the `roblox-dev:roblox-datastores` skill first.

**Interfaces — Produces:**
- `ProfileSchema.VERSION = 1`, `ProfileSchema.new(): Profile` (starting cash, starter kit in inventory, `bots = {}`, `crates = {}`, `fuseLevel = 1`, `pizzeria = false`, `goals = {index = 1}`, `lastOnline = 0`, `lastRate = 0`, `lifetime = 0`), `ProfileSchema.migrate(raw: any): Profile` (fills missing fields, drops unknown part ids, clamps negatives), `ProfileSchema.reconcileOnLeave(profile, carried: string?, pendingCrates: {string}): Profile`.
- `Bot = {id: string, name: string, parts: Parts, eyeColor: number, spot: string ("Stand"|"Pad1".."Pad4"|"Stage1".."Stage3"), plugged: boolean, powered: boolean, glitched: boolean}`.
- `DataPolicy.shouldSave(state: {loaded: boolean, memoryOnly: boolean, lockOwned: boolean}): boolean`.
- `DataService.load(player): Profile`, `DataService.get(player): Profile?`, `DataService.isMemoryOnly(): boolean`, `DataService.save(player)`, `DataService.release(player)`. Uses UpdateAsync with a session lock `{jobId, time}`, retries with backoff, steals a lock older than 15 min, autosaves every 60 s, and saves in BindToClose. DataStore access that throws at startup → memory-only mode.

- [ ] **Step 1: Write tests**: `new()` passes `migrate(new())` unchanged; `migrate({cash = -5, inventory = {bogus = 2}})` gives cash 0 and no `bogus`; `reconcileOnLeave(p, "pip_head", {"pip_arm"})` adds 1 `pip_head` and 1 `pip_arm` to inventory; `shouldSave({loaded = false, …})` is false, `shouldSave({memoryOnly = true, …})` is false, and `shouldSave({loaded = true, memoryOnly = false, lockOwned = true})` is true.
- [ ] **Step 2–4:** Run (FAIL), implement, run (PASS). `DataService` is checked by review and by the place validation in Task 16 (it has no headless test).
- [ ] **Step 5: Commit** `feat: save data`.

#### Task 5: Map generation

**Files:** Create `map/gen_map.py`, `map/render_topdown.py`, output `map/Map.model.json`; add `Workspace.Map` to the project.

**Interfaces — Produces** (names the server looks up under `Workspace.Map.Plots.Plot<i>`, i = 1..6, each with attribute `PlotIndex`): `Spawn`, `BuildStand` (with Attachment `StandPoint` and `CablePoint`), `Pad1..Pad4`, `Stage1..Stage3` (Attachment `SpotPoint` on each, facing the audience), `DeliveryZone`, `Shelf`, `Computer`, `FuseBox`, `WallSocket`, `Lever`, `Barrier` (a Model containing the price sign `BarrierSign`), `Sign` (SurfaceGui `OwnerLabel`), `Waypoints` (Folder of 8 parts), `HallLights` (Folder of PointLight parts), `Audience` (Folder of figure Models), `StageLights` (Folder). Plus `Workspace.Map.Square` and `Lighting` defaults (ClockTime 14, Atmosphere).

- [ ] **Step 1:** Write `gen_map.py`: 6 plots (2 rows of 3 facing a central street), each with a 40×36 workshop and a 60×50 pizzeria per spec §5.1, and a 6-stud checker floor in the pizzeria. All parts anchored, with markers invisible and non-collidable. Emit Rojo model.json (`$className`/`$properties`, implicit property values).
- [ ] **Step 2:** Run `python3 map/gen_map.py && python3 map/render_topdown.py`. Expected: `Map.model.json` and `map/topdown.png`. **Look at the PNG**: 6 plots, no overlaps, doors line up, and every marker sits inside its room.
- [ ] **Step 3:** `rojo build` includes the map. **Commit** `feat: baked map`.

#### Task 6: Meshy generation (30 textured parts)

**Files:** Create `tools/meshy/prompts.json` (30 entries `{key: "Head_Pip", prompt, size}`), `tools/meshy/run_generation.sh`. Output `assets/meshy/<key>.glb` and `assets/meshy/<key>.png`. Read the `meshy-3d-agent:meshy-3d-generation` skill first.

- [ ] **Step 1:** Write the prompts: style anchor "stylized toy-like animatronic mascot, chunky rounded shapes, visible bolts and panel seams, family-friendly, game asset", plus the subject per part ("<animal> head only, isolated, no body, facing forward"; "torso only, no head, no arms, no legs"; "single right arm only, hanging straight down"; "single right leg only, standing"; prop description). Colors come from `Characters`.
- [ ] **Step 2:** Resolve the runner, `auth status`, and do the device login if needed (show the link and code to Parker and wait in the same session). Check `balance` ≥ 900.
- [ ] **Step 3:** Submit all 30 `text-to-3d` previews (`--async`, low-poly target ~5k if the CLI offers it), wait for each, then refine with texture (PBR, 2k). Download the GLB and the thumbnail.
- [ ] **Step 4:** **Look at every thumbnail.** List any that are wrong (a whole character instead of a part, or wrong subject) and ask Parker before regenerating (it costs credits).
- [ ] **Step 5:** Commit the prompts and a `assets/meshy/manifest.json` (task ids, credits used).

#### Task 7: Normalize and pack meshes

**Files:** Create `tools/mesh/{normalize.py, pack.py, render_parts.py}`, `tools/eye_offsets.json`; output `dist/AnimatronicParts.glb`, `assets/renders/*.png`.

**Interfaces — Produces:** a GLB with 42 named meshes (7 per character: the arm and leg are mirrored to make the L variants, flipping winding). Each is centered on its bounding box, Y-up, facing −Z, scaled to a 1-stud-tall reference (the game re-sizes by bounding box), decimated to ≤ 5,000 triangles, with textures kept at ≤ 1024 px. `eye_offsets.json` gives `{Pip = {x, y, z}, …}`, eye centers relative to the head box (fractions of its size), read off the front renders. They get copied into `Characters`.

- [ ] **Step 1:** `normalize.py` per GLB, then `render_parts.py` renders front (from −Z) and side views. **Look at the renders**: the face looks toward the camera and the part is upright. Fix per-part rotations in a small table if not.
- [ ] **Step 2:** `pack.py` writes the combined GLB. Verify by reloading it with trimesh: 42 geometries, the expected names, the max triangle count, and file size noted.
- [ ] **Step 3:** Commit (GLBs via plain git; the pack goes to `dist/`).

#### Task 8: Part visuals, stand-ins, bot rig

**Files:** Create `src/server/Visuals/{MeshResolver,StandIns,PartVisuals,Rig,BotModel}.luau`, `tests/meshresolver.spec.luau`.

**Interfaces — Produces:**
- `MeshResolver.find(roots: {Instance-like}, meshName): MeshPart?`. It searches `ServerStorage.AnimatronicParts` and then `Workspace.AnimatronicParts` (moving the latter to ServerStorage on first use), recursively, case-insensitively, and ignores a trailing ".001"-style suffix.
- `Rig.boxes(size: Size): {[Kind]: Vector3}` and `Rig.joints(size): {Neck, ShoulderL, ShoulderR, HipL, HipR, Back, HandR, HeadTop: CFrame}` (Standard: head 2.4³, body 3×3.4×2.2, arm 0.9×2.8×0.9, leg 1.1×3×1.2; other sizes scale by `SIZE_SCALE`).
- `PartVisuals.build(partId, slot, size): Model` uses the mesh if found (cloned, uniformly scaled to fit the box, anchored to its joint by bounding box) and otherwise `StandIns.build(partId, slot, size)`. Frames, cores, motors, eyes and voice boxes are always built parts.
- `BotModel.build(bot: Bot, size: Size?): Model`. Root (anchored) → Torso Motor6D → HeadPivot, ArmL/ArmR pivots (Motor6D), LegL/LegR pivots. It sets attributes `BotId`, `OwnerUserId`, `Showpower`, `Powered`, `Wandering`, `Glitched`, `Performing`, a nameplate BillboardGui (name, SP, $/min), and `BotModel.setEyeColor(model, rgb)`.

- [ ] **Step 1: Write `meshresolver.spec.luau`** with fake instance tables: finds `Head_Pip` nested in a sub-folder; matches `head_pip`; matches `Head_Pip.001`; returns nil for a missing name; returns nil when no pack exists.
- [ ] **Step 2–4:** Run (FAIL), implement, run (PASS). Run `luau.compile` on all Visuals modules (syntax check in Lune).
- [ ] **Step 5: Commit** `feat: part visuals and bot rig`.

#### Task 9: Net, validation, plots, bootstrap

**Files:** Create `src/shared/{Net,Validate}.luau`, `src/server/Main.server.luau`, `src/server/Services/PlotService.luau`, `src/client/Main.client.luau`, `src/client/Fx/PromptFilter.luau`, `tests/validate.spec.luau`. Read the `roblox-dev:roblox-security` and `roblox-dev:roblox-architecture` skills first.

**Interfaces — Produces:**
- `Net.FUNCTIONS = {BuyPart, TakeFromShelf, SellPart, Deploy, SetEyeColor, RenameBot, UpgradeFuse, BuyPizzeria, GetState}`, `Net.EVENTS = {State, Toast, Away, Fx, StoreCarried}`. `Net.server()` creates them under `ReplicatedStorage.Remotes`; `Net.fn(name)`/`Net.ev(name)` look them up.
- `Validate.partId(x): string?`, `Validate.spot(x): string?` (only `Pad1..4`/`Stage1..3`), `Validate.colorIndex(x): number?` (integer 1..12, not NaN), `Validate.botName(x): string?` (string, 1–20 chars after trim, no control chars), `Validate.RateLimiter.new(perSecond, burst)` with `:allow(userId, key): boolean`.
- `PlotService.assign(player): PlotHandle`, `PlotService.get(player): PlotHandle?`, `PlotService.release(player)`. `PlotHandle = {index, model, owner, marker(name): Instance}`. It sets `OwnerUserId` on the plot model and updates the sign.
- Services expose `init()` and `start()`. Main requires them in a fixed order and runs `init` on all, then `start` on all.
- Prompts tagged `OwnerOnly` or `VisitorOnly` (CollectionService) are toggled per client by `PromptFilter`. Prompts with attribute `OpenUI` are handled on the client to open that screen.

- [ ] **Step 1: Write `validate.spec.luau`**: `partId("pip_head")` is ok and `partId("nope")`/`partId(5)` are nil; `spot("Stage2")` is ok and `spot("Stage9")`/`spot("Stand")` are nil; `colorIndex(0/0)`/`colorIndex(13)`/`colorIndex(2.5)` are nil; `botName(string.rep("a", 21))` is nil and `botName("  Pip  ")` is `"Pip"`; a limiter (2/s, burst 2) allows 2 and denies the 3rd instant call.
- [ ] **Step 2–4:** Run (FAIL), implement, run (PASS).
- [ ] **Step 5: Commit** `feat: net, validation, plots, bootstrap`.

#### Task 10: Shop, deliveries, carrying, shelf

**Files:** Create `src/server/Services/{ShopService,DeliveryService,CarryService}.luau`.

**Interfaces — Consumes:** `DataService.get`, `PlotService.get`, `PartCatalog`, `Validate`, `Economy.sellPrice`, `PartVisuals.build`.
**Produces:**
- `ShopService`: `BuyPart(partId)` checks stars and cash, deducts, and calls `DeliveryService.enqueue`. `SellPart(partId)` removes 1 from inventory and adds `sellPrice`.
- `DeliveryService.enqueue(player, partId)`: after `DELIVERY_SECONDS`, spawns a crate model at `DeliveryZone` (stacked, max 12 visible; the rest wait) with an "Open" OwnerOnly prompt. Pending crates live in `profile.crates`. Opening one calls `CarryService.give`. An emptied crate leaves a flat box with a "Recycle (+$1)" prompt.
- `CarryService.give(player, partId): boolean` (refused if the hands are full: "Hands full — store it first"), `take(player): string?`, `peek(player): string?`. The carried model is welded in front of the HumanoidRootPart at 0.6 scale. `StoreCarried` event and `TakeFromShelf` move parts between hands and inventory. On respawn, the carried part goes back to inventory.

- [ ] **Step 1:** Implement. **Step 2:** Syntax-check with `luau.compile` under Lune. **Step 3: Commit** `feat: shop, crates, carrying`.

#### Task 11: Building and bots

**Files:** Create `src/server/Services/{BuildService,BotService}.luau`.

**Interfaces — Consumes:** `BotRules`, `BotModel`, `CarryService`, `PlotService`, `DataService`, `GoalService.notify` (Task 12, called through a late-bound require).
**Produces:**
- `BuildService`: a stand prompt whose text updates when the owner's carried part changes (Install/Swap/blocked reason); ClickDetectors on installed parts to remove them (`BotRules.canRemove`); "Plug in" (Beam to `WallSocket`); a lever "Power on/off" (`checkBoot` plus a circuit check `Σwatts ≤ fuseCapacity`); "Deploy" (`OpenUI = "Deploy"`); "Eye color" (`OpenUI = "EyeColor"`); "Name bot" (`OpenUI = "Rename"`, text filtered with `TextService:FilterStringAsync` `GetNonChatStringForBroadcastAsync`). The stand bot is the profile bot whose `spot == "Stand"`. A frame install creates a new bot.
- `BotService.spawnAll(player)`, `BotService.deploy(player, spot)` (stage only if the pizzeria is owned and the spot is free; moves the model by tween), `BotService.retrieve(player, botId)` ("Bring back" prompt on deployed bots; the stand must be empty), `BotService.modelFor(botId): Model?`, `BotService.circuitDraw(player): number`, `BotService.despawnAll(player)`.

- [ ] **Step 1:** Implement. **Step 2:** Syntax-check. **Step 3: Commit** `feat: building and deploying bots`.

#### Task 12: Earnings, goals, visiting

**Files:** Create `src/server/Services/{EconomyService,GoalService,VisitService}.luau`.

**Interfaces — Produces:**
- `EconomyService.rate(player): number` (Σ over deployed, powered, non-wandering bots), a 5 s tick crediting `rate × 5/60` to cash and lifetime, a star-up toast with newly unlocked part names, the offline payout on load (fires `Away`), `lastRate` saved, `BuyPizzeria`, `UpgradeFuse`, and a throttled push of the `State` snapshot `{cash, rate, stars, nextThreshold, lifetime, inventory, carried, fuseLevel, fuseCapacity, circuitDraw, pizzeria, bots = {{id, name, spot, sp, rate, powered, glitched}}, goal = {index, text, target}, memoryOnly, phase, phaseLeft}`.
- `GoalService.GOALS` (the 11 goals in spec §5.8, each `{id, text, event, target}` where `target` is a marker name for the beam), `GoalService.notify(player, event, data?)`.
- `VisitService`: an "Applaud" VisitorOnly prompt on each stage, daytime only, using `Economy.applause` and the 60 s cooldown per (visitor, plot).

- [ ] **Step 1:** Write `tests/goals.spec.luau` (pure part of GoalService exported as `GoalService.advance(index, event): number`): the right event advances by 1, a wrong event leaves it unchanged, and it stays at the end after the last goal.
- [ ] **Step 2–4:** Run (FAIL), implement, run (PASS). **Step 5: Commit** `feat: earnings, goals, applause`.

#### Task 13: Night

**Files:** Create `src/server/Services/NightService.luau`.

**Interfaces — Produces:** sets `Lighting.ClockTime` from `DayNight.clockTime` every second; publishes `ReplicatedStorage` attributes `Phase` and `PhaseLeft`. On night start, per present owner, bots wander with `WANDER_CHANCE` (≤ 3): `Wandering = true`, tween to a random `Waypoints` part, re-move every 25–40 s (sets `LastMove` for client flicker), and get a "Reset" OwnerOnly prompt that tweens them home. At dawn, leftovers go home with `Glitched = true` (and `profile.bots[i].glitched`); the previous day's glitch clears. A "Reboot ($X)" prompt on glitched bots charges `Economy.rebootCost`.

- [ ] **Step 1:** Implement. **Step 2:** Syntax-check. **Step 3: Commit** `feat: night wanderers`.

#### Task 14: Client UI

**Files:** Create `src/client/UI/*.luau`. Read the `roblox-dev:roblox-ui` and `frontend-design` skills first.

**Interfaces — Consumes:** `Net` (State, Toast, Away, Fx), `PartCatalog`, `Characters`, `Config.EYE_COLORS`.
**Produces:** `Theme` (navy `#14182B` panels, marquee yellow `#FFC83D`, night red `#FF4D5E`, `LuckiestGuy` headings, `BuilderSans` body, an 8-px grid, `UIScale` from viewport size), `Widgets` (button, card, tab bar, modal). Screens: Hud, Shop (tabs by kind; cards with a size badge, SP, W, price and a ★ lock), Shelf (Take/Sell), DeployPicker (free pads and stage spots; stage greyed until the pizzeria opens), EyeColor (12 swatches), Rename (TextBox, 20 chars), FuseBox (current/next capacity and cost), Toasts, Away, Goals (top-left text plus a Beam from the character to the target marker).

- [ ] **Step 1:** Implement. **Step 2:** Syntax-check. **Step 3: Commit** `feat: client UI`.

#### Task 15: Client effects

**Files:** Create `src/client/Fx/{BotAnimator,StageFx,NightFx}.luau`.

**Produces:** `BotAnimator`: for bots within 120 studs, sets Motor6D C0 offsets from a cached base. Performing gives a dance (arms ±35° at 2 Hz, head bob, torso sway); a powered pad bot idles (slow sway); a Wandering bot's head tracks the local player (yaw clamp ±70°) with red eyes; the boot Fx triggers a head turn and eye flicker. `StageFx`: color-cycling stage lights and bobbing audience by day. `NightFx`: flickers `HallLights` for ~0.6 s whenever a wanderer's `LastMove` changes and dims the plot at night.

- [ ] **Step 1:** Implement. **Step 2:** Syntax-check. **Step 3: Commit** `feat: client effects`.

#### Task 16: Build, validate, review

**Files:** Create `tools/validate_place.luau`.

- [ ] **Step 1:** `rojo build default.project.json -o dist/BuildAnAnimatronic.rbxlx`. Expected: success.
- [ ] **Step 2:** `lune run tools/validate_place.luau dist/BuildAnAnimatronic.rbxlx` deserializes the place and asserts: 6 plots, each with every marker from Task 5; `ServerScriptService.Server.Main` is a Script; `StarterPlayerScripts.Client.Main` is a LocalScript; every Script, LocalScript and ModuleScript source compiles (`luau.compile`); `Players.MaxPlayers = 6`. Expected: `OK`.
- [ ] **Step 3:** Run the full test suite: `lune run tests/run.luau`. Expected: all PASS.
- [ ] **Step 4:** Run the `roblox-dev:review` skill (Roblox reviewer: remote security, DataStore safety, leaks). Fix every finding rated important. Re-run steps 1–3.
- [ ] **Step 5: Commit** `chore: validated build`.

#### Task 17: Deliver

**Files:** Create `dist/HOW-TO-IMPORT.md`.

- [ ] **Step 1:** Write the guide: open `BuildAnAnimatronic.rbxlx` → Play (stand-ins work); import the models (Home → Import 3D → `AnimatronicParts.glb` → Insert → drag `AnimatronicParts` into ServerStorage); publish, then Game Settings → Security → "Enable Studio Access to API Services" for saving; set max players to 6.
- [ ] **Step 2:** Send the place file, model pack and guide. Offer an optional live playtest in Parker's Studio through computer use.

### Appendix: tuned numbers
(Filled in by Task 3 Step 5.)

---

## Appendix C: Execution ledger (pre-flight scan and rulings)

## SDD ledger — plan: /home/claude/build-an-animatronic/docs/superpowers/plans/2026-12-11-build-an-animatronic.md

Spec: /home/claude/build-an-animatronic/docs/superpowers/specs/2026-12-11-build-an-animatronic-design.md
Repo: /home/claude/build-an-animatronic (branch feature/v1, base f2019a4)
Execution: subagent-driven (Parker chose "Separate helper per task")

Ruling: work on branch feature/v1 in the fresh repo instead of a git worktree — new repo with no other work; worktree isolation is blocked by session rules — cost if wrong: none.

### Pre-flight scan

| Rows | Produces → Consumes | Finding |
|---|---|---|
| T1 ↔ T2,T3,T4,T8,T9 | Types/PartCatalog/Characters/Config → all rules & services | consistent ids/types |
| T1 ↔ T3 | catalog numbers tuned in T3 | T1 test "starter watts ≤ pocket capacity" must keep passing after tuning — OK |
| T1 ↔ T5 | default.project.json gains Workspace.Map in T5 | OK |
| T1 loader ↔ T8 | Rig/BotModel use Vector3/CFrame/Color3 | loader must inject @lune/roblox datatypes as globals (R2) |
| T2 self | test "core_pocket swapped for a too-weak core" — no weaker core exists | contradiction (R1) |
| T6 ↔ T7 ↔ T8 | GLBs → pack + eye_offsets → Characters.eyeOffset | T8 must not block on T7 (R3) |
| T8 self | MeshResolver.find described as pure lookup AND as moving Workspace pack to ServerStorage | side effect in tested pure fn (R4) |
| T9 ↔ T11 ↔ T12 | GoalService.notify consumed by T10/T11 before T12 exists | needs stub (R5) |
| T10/T11/T12 ↔ T5 | Computer/Shelf/FuseBox/Barrier prompts — owner not stated | (R6) |
| T12 ↔ T9 | plot sign shows stars + bot count (spec §5.1) — no task calls an update | (R7) |
| T12 ↔ T13 | State.phase/phaseLeft read from ReplicatedStorage attrs set by T13 | OK (read if present) |
| T12 ↔ T14 | State snapshot fields → UI | OK |
| T3 self | tests vs functions | OK |
| T4 self | tests vs functions | OK |
| T5 self | marker list vs later consumers | OK |
| T9 self | tests vs Validate | OK |
| T10,T11,T13,T14,T15 self | verification = syntax check only (no headless Roblox) | accepted: Roblox-runtime code verified by T16 place validation + final review |
| T16 ↔ all | place validation | OK |

Ruling R1: T2 overload test uses a Small frame with motor_small_turbo + eyes_spot + voice_stadium (+ starter costume) on core_pocket so draw exceeds 120W — the plan's wording names a nonexistent weaker core — cost if wrong: one test rewrite.
Ruling R2: tests/loader.luau injects Vector3, CFrame, Color3, Enum, Instance from @lune/roblox into each loaded module's environment — Roblox globals needed by Rig/BotModel — cost if wrong: loader tweak.
Ruling R3: Characters.eyeOffset is optional; PartVisuals/BotModel use a default eye placement when nil. T7 fills real offsets later — Meshy generation runs long — cost if wrong: eye placement tweak.
Ruling R4: MeshResolver.find(roots, name) is a pure lookup; moving Workspace.AnimatronicParts to ServerStorage happens in PartVisuals init — keeps the tested function pure — cost if wrong: none.
Ruling R5: T9 creates src/server/Services/GoalService.luau stub (init/start/notify no-op); T12 replaces its body — avoids missing-module errors in T10/T11 — cost if wrong: none.
Ruling R6: prompt ownership — ShopService creates Computer (OpenUI=Shop) and Shelf (OpenUI=Shelf) prompts; EconomyService creates FuseBox (OpenUI=FuseBox) and Barrier ("Open pizzeria") prompts — each service owns its markers — cost if wrong: move a few lines.
Ruling R7: PlotService.updateSign(player, stars, botCount) added in T9; EconomyService calls it on star change and bot count change — spec §5.1 — cost if wrong: small.
Ruling R8: Task 6 (Meshy generation) is run by the controller, not a subagent, in the background while T1–T5 proceed — needs Parker's live browser sign-in and per-credit approvals in this session; implementers must not run in parallel but a paid external job waiting on a server is not an implementer — cost if wrong: thumbnails reviewed by controller instead of a task reviewer.
Ruling R9: task order 1,2,3,4,5,(6 controller, background),7,8,…,17.

### Progress
Task 1: dispatched (base f2019a4, implementer sonnet)
