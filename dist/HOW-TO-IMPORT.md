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
3. In the Explorer, drag the new `AnimatronicParts` model into **ServerStorage**. (If you leave it in Workspace, the game moves it to ServerStorage for you the first time you play.)
4. Press Play. The stand-ins become the real models. They are matched by name, and Studio's ".001" endings are fine.
5. Save the place.

## 4. Turn on saving

1. Under File, choose Publish to Roblox and publish it as a new experience.
2. Under Home, open Game Settings, then Security, and turn on "Enable Studio Access to API Services". This lets progress save while you test in Studio. (Live servers save without it.)

Until the place is published, the game plays fine but shows a small note on screen: "Progress isn't being saved (unpublished place)".

## 5. Server size: 6 players

The place file already asks for 6 players. The published experience has its own server size setting, and that one wins. In Game Settings, under Places, select the place and set the server size (max players) to 6. Studio menus move around, so if you can't find it, look in the place settings on the Creator Dashboard.

## 6. Controls

Walk up to something and a prompt appears. The key is shown on the prompt.

| What | Keyboard | Gamepad |
| --- | --- | --- |
| Open a crate, open the Computer or Shelf, Reset a wandering bot, Applaud on a stage, Open pizzeria, Fuse box, Bring back, Plug in, Power on, build stand | E | X button |
| Deploy a bot | F | Y button |
| Eye color | R | Left bumper |
| Name a bot | H | Right bumper |
| Reboot a glitched bot | T | Right trigger |
| Store the part you carry | G (or the Store button at the bottom of the screen) | Tap the Store button on screen |

On a phone or tablet, tap the prompt that appears. The Store button on the screen works the same way.

## 7. If something looks wrong

- **Still seeing coloured shapes after importing:** the model must be named exactly `AnimatronicParts` and sit in ServerStorage. It must also have been imported as separate parts (no merging). Import again if needed, then press Play.
- **"Progress isn't being saved" note:** publish the place, then turn on "Enable Studio Access to API Services" (section 4).
- **A part looks rotated or odd:** it is still playable. Note which part it is and tell Claude, and it can be fixed.
- **Can't join, server full:** servers hold 6 players by design. Join another server.
- **Nothing happens when I press a key:** stand close to the thing and look for the prompt. Prompts only appear for your own workshop, except visiting and applause.
