# Lower East Side (Godot project)

This folder is the Godot project. Open `project.godot` in Godot 4.5 or later (Forward+ renderer) and press F5. See the README at the repo root for what the game is, controls and credits.

## How the city is built

The map comes from `data/les.json`, an OpenStreetMap export of a few blocks around Delancey, Rivington, Stanton, Orchard, Ludlow and Essex. If the file is missing, the game downloads the same area from OpenStreetMap on first run and caches it in the user data folder. To change the area, edit `BBOX` at the top of `scripts/city_builder.gd`, then delete `data/les.json` and the cache (Project > Open User Data Folder > `les_cache.json`).

From that data the game generates:

- brick tenements from building footprints and heights, with windows, fire escapes, storefronts, shop signs and open shops (`shaders/facade.gdshader`)
- asphalt streets with lane lines and concrete sidewalks (`shaders/street.gdshader`)
- street-name signs at corners
- the bodega, the laundromat, the PAWN & GOLD fence, the card table and parked cars, placed on open sidewalk

## The loop

- Break into parked cars (E) to grab goods, then carry them to the PAWN & GOLD fence to sell. Each break-in raises heat.
- An arrow at the top of the screen points to the fence while you carry goods, and to the bodega when you can buy it or its register holds $100 or more, then to the laundromat the same way once the bodega is yours. Otherwise, while you are short of the bodega's price, it points to the nearest car you can break into. It hides when the place is on screen and within 40 m.
- Run the FIND THE QUEEN card game: press E when the card is in the green zone; the yellow band between the white ticks pays more. You can't run it while cops are around. Esc > Card game assist slows the card and widens the zone.
- Shoot STREET DICE: press E, pick a $25, $50 or $100 stake with A/D (d-pad on a controller), and press E to roll. 7 or 11 wins on the first roll, 2, 3 or 12 loses, anything else is your point: keep rolling until you make it (win) or throw a 7 (lose). Even money, a little heat every round, and no game while cops are around.
- Buy the BODEGA for $600. Its register fills while you're out; come back and collect.
- Then buy the LAUNDROMAT for $1,500: $40 every 5 seconds, up to $600 in the register.
- Heat: Noticed at 25, cops on foot at 50, more cops at 75. It cools off a few seconds after your last crime. Get caught and you lose half your cash.
- Goal: own a business and have $2,000. A results screen then shows your time, cash, busts and best time (kept in `user://settings.cfg`), and lets you keep playing or start a new run.
- The run saves to `user://save.json` every 30 seconds and when you quit (from the pause menu or by closing the window), and continues on the next start. Esc > New run starts over. The autotest and screenshot poses never read or write the save.
- Esc pauses. The game also pauses when its window loses focus. The pause menu holds the settings (mouse sensitivity, invert Y, volume, card game assist and fullscreen, also F11), kept in `user://settings.cfg`, and the goal, controls and credits, which fade from the HUD after the first 20 seconds.

## Debug options

- `godot --path . -- --autotest` runs a scripted pass through the whole loop, checks each step, and exits with code 1 if any check fails. Unit tests: `godot --headless --path . --script res://tests/run_tests.gd`.
- `godot --path . -- --continue-check` buys the bodega, saves to a scratch file, restarts the scene from that save and checks the bodega, the laundromat, their registers, cash, carried goods and heat come back the same. CI runs it after the autotest.
- `godot --path . -- --screenshot=out.png` saves a frame and quits. Add `--pose=cards` to frame the card game, `--pose=dice` to frame a dice roll, `--pose=traffic` to frame a moving car, or `--pose=edge` to look out over the east map edge.
- Set the environment variable `SIGNPROBE=<n>` to spawn facing shop sign number n.

These switches only work in debug builds (running from the Godot editor binary, or a debug export). Release exports ignore them.

## Optional assets

The game runs without these and falls back to flat colours and silence:

- `assets/cars/`: any `.glb` car models (for example the Kenney Car Kit, CC0)
- `assets/sfx/`: `click`, `cash`, `break_in`, `alert`, `bust`, `goal`, `ambience`, `walking` and `engine` as `.ogg` files

Sources and licences for the assets that are included are listed in `assets/CREDITS.md`.
