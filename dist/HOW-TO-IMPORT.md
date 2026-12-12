# Build an Animatronic: how to import and play

## 1. What's in the box

- `BuildAnAnimatronic.rbxlx`: the whole game, ready to open in Roblox Studio.
- `AnimatronicParts.glb`: the model pack (the 3D heads, bodies, arms, legs and props for the six characters).
- `HOW-TO-IMPORT.md`: this guide.

## 2. Play it right now

1. Open `BuildAnAnimatronic.rbxlx` in Studio.
2. Press Play.

Until you import the models, every costume piece shows as a simple coloured shape (stand-ins). Scrap parts look like rusty grey metal. Everything else works the same. To try visiting and applause, go to the Test tab, find Clients and Servers, and start 2 players.

## 3. Swap in the real models (once)

1. In Studio, go to Home (or File) and choose Import 3D.
2. Pick `AnimatronicParts.glb` and click Insert. If the importer offers to merge meshes, leave that off so every part stays its own piece.
3. In the Explorer, drag the new `AnimatronicParts` model into **ServerStorage** yourself, then save. (If you leave it in Workspace, the game also moves it there each time you press Play, but that move only lasts for the test session and does not change the saved place.)
4. Press Play. The stand-ins become the real models. They are matched by name, and Studio's ".001" endings are fine.
5. Save the place.

## 4. Turn on saving

1. Under File, choose Publish to Roblox and publish it as a new experience.
2. Under Home, open Game Settings, then Security, and turn on "Enable Studio Access to API Services". This lets progress save while you test in Studio. (Live servers save without it.)

When the place isn't published, or saving isn't available (for example Studio API access is off), the game plays fine but shows a small note on screen: "Progress isn't being saved right now".

## 5. Server size: 6 players

The place file already asks for 6 players. The published experience has its own server size setting, and that one wins. In Game Settings, under Places, select the place and set the server size (max players) to 6. Studio menus move around, so if you can't find it, look in the place settings on the Creator Dashboard.

## 6. Controls

Walk up to something and a prompt appears. The key is shown on the prompt. Where no key is listed, use E (X button on a gamepad).

| Where you are | Prompt you'll see | Keyboard | Gamepad |
| --- | --- | --- | --- |
| **In your workshop** | Computer (the shop) | E | X |
| | Shelf (your stored parts) | E | X |
| | Open (a crate) | E | X |
| | Recycle (an empty box, gives $1) | E | X |
| | Fuse box (upgrade your power limit) | E | X |
| **At the build stand** | Build stand (carry a part here to install it) | E | X |
| | Deploy | F | Y |
| | Eye color | R | LB |
| | Name bot | H | RB |
| | Click or tap an installed part on the bot at the stand to take it off (not while the bot is powered on or deployed; power it off or bring it back first) | Click or tap | Not on gamepad |
| | Plug in (wall socket) | E | X |
| | Power on (lever) | E | X |
| **Pizzeria** | Open pizzeria (Grand Opening sign) | E | X |
| **On a deployed bot** | Bring back (returns it to the build stand, which must be free) | E | X |
| **At night** | Reset (a wandering bot) | E | X |
| **At dawn** | Reboot (a bot that glitched overnight; costs 2 minutes of its income) | T | RT |
| **Visiting** | Applaud (on someone else's stage) | E | X |
| **Carrying a part** | Store | G | LT |

You can also tap the Store button at the bottom of the screen.

On a phone or tablet, tap the prompt that appears.

## 7. If something looks wrong

- **Still seeing coloured shapes after importing:** the model must be named exactly `AnimatronicParts` and sit in ServerStorage. It must also have been imported as separate parts (no merging). Import again if needed, then press Play.
- **"Progress isn't being saved right now" note:** publish the place, then turn on "Enable Studio Access to API Services" (section 4).
- **A part looks rotated or odd:** it is still playable. Note which part it is and tell Claude, and it can be fixed.
- **Can't join, server full:** servers hold 6 players by design. Join another server.
- **Nothing happens when I press a key:** stand close to the thing and look for the prompt. Most prompts only appear in your own workshop. On someone else's stage you'll see Applaud.
