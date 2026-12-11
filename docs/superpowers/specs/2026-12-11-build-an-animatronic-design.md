# Build an Animatronic — Design

Status: approved by Parker (with textured models) · 2026-12-11

## 1. Intent

A Roblox "Build a ___" game in the style of **Build an AI**: you assemble machines by hand from
physical parts, power them on, and they earn money every minute. Here the machines are
**animatronics** for your own pizzeria. The mood comes from FNaF and the fan-game scene (stage
shows, metal skeletons inside costumes, cute by day and unsettling at night), but every
character, name and design is original.

Success for the first version: someone opens the place file in Studio, presses Play, and gets
the whole loop: build the first bot in about 3 minutes, open the pizzeria in about 12 minutes,
and play for a few hours across 6 characters, with progress saved.

## 2. Goals, non-goals, anti-goals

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

## 3. Decided by Parker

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

## 4. Approaches considered (models)

| Approach | Trade-off | Outcome |
|---|---|---|
| Whole bots cut at the joints (6 generations) | Cheapest, and each bot's parts match; the cuts need checking | Not picked |
| **Every part generated separately (30 generations)** | Most control per part, and any part can be redone alone; parts of one character may differ slightly in style; about 4x the credits | **Picked** |
| Meshy heads and props only | Cheaper, but a mixed look (detailed heads on blocky bodies) | Not picked |
| Baking meshes into the place file at runtime (EditableMesh) | No import step, but it needs an ID-verified creator and opt-in, and memory caps stop it after a handful of meshes | Ruled out |

With every approach, Roblox requires models to be uploaded by the place owner. So the game ships
with **built stand-in parts** and a **model pack**. Parker imports the pack once (Studio,
Import 3D), and the game swaps every stand-in for its model by name.

## 5. The game

### 5.1 World and plots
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

### 5.2 Animatronic anatomy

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

### 5.3 Building (hands-on)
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

### 5.4 Earning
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

### 5.5 Reputation and unlocks
- Lifetime earnings raise **reputation stars (0–5)**. Each star unlocks new catalog parts, the
  way shipping a new AI generation unlocks better cards in Build an AI.
- The pizzeria costs cash and needs 1 star.

### 5.6 Day and night (server-wide clock)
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

### 5.7 Visiting
- Anyone can walk into anyone's pizzeria. During the day, a visitor can use "Applaud" at the
  stage (60-second cooldown per visitor per plot). The owner gets 30 seconds of stage income and
  the visitor gets a small tip.

### 5.8 Goals (tutorial)
A goal tracker (top-left) with a guide beam: open your starter crates → install the frame →
fill every slot → plug in and power on → deploy to a pad → buy your first costume part → reach
1 star → open the pizzeria → put a bot on stage → reset a wanderer at night → complete a full
character set.

### 5.9 Interface
- **HUD:** cash, $/min, stars, a day/night clock, the carried item, and a Store button.
- **Screens:** shop (category tabs; cards with a size badge, SP, watts, price and a lock if the
  star level is too low), shelf, deploy picker, eye-color palette, rename, fuse box, a "While you
  were away" popup, and toast messages.
- **Look:** a pizzeria-arcade style. Deep navy panels, marquee-bulb yellow accents, chunky rounded
  type (Luckiest Guy headings, Builder Sans body). At night the accents shift to red.

## 6. Characters (original)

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

## 7. Parts catalog (starting numbers; final values tuned by a pacing simulation)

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

## 8. Technical design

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

## 9. Left to the builder
Exact prices, wattages, SP and rates (tuned by simulation against the pacing targets); map
geometry and decoration; animation curves; exact palette values; waypoint placement; stand-in
shapes.
