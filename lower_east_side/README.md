# Lower East Side (Godot project)

This folder is the Godot project. Open `project.godot` in Godot 4.5 or later (Forward+ renderer) and press F5. See the README at the repo root for what the game is, controls and credits.

## How the city is built

The map comes from `data/les.json`, an OpenStreetMap export of a few blocks around Delancey, Rivington, Stanton, Orchard, Ludlow and Essex. If the file is missing, the game downloads the same area from OpenStreetMap on first run and caches it in the user data folder. To change the area, edit `BBOX` at the top of `scripts/city_builder.gd`, then delete `data/les.json` and the cache (Project > Open User Data Folder > `les_cache.json`).

From that data the game generates:

- brick tenements from building footprints and heights, with windows, fire escapes, storefronts, shop signs and open shops (`shaders/facade.gdshader`)
- asphalt streets with lane lines and concrete sidewalks (`shaders/street.gdshader`)
- street-name signs at corners
- the bodega, the PAWN & GOLD fence, the card table and parked cars, placed on open sidewalk

## The loop

- Break into parked cars (E) to grab goods, then carry them to the PAWN & GOLD fence to sell. Each break-in raises heat.
- Run the FIND THE QUEEN card game: press E when the card is in the green (yellow pays more). You can't run it while cops are around.
- Buy the BODEGA for $600. Its register fills while you're out; come back and collect.
- Heat: Noticed at 25, cops on foot at 50, more cops at 75. It cools off a few seconds after your last crime. Get caught and you lose half your cash.
- Goal: own the bodega and have $2,000.

## Debug options

- `godot --path . -- --autotest` runs a scripted pass through the whole loop, checks each step, and exits with code 1 if any check fails. Unit tests: `godot --headless --path . --script res://tests/run_tests.gd`.
- `godot --path . -- --screenshot=out.png` saves a frame and quits. Add `--pose=cards` to frame the card game, `--pose=traffic` to frame a moving car, or `--pose=edge` to look out over the east map edge.
- Set the environment variable `SIGNPROBE=<n>` to spawn facing shop sign number n.

These switches only work in debug builds (running from the Godot editor binary, or a debug export). Release exports ignore them.

## Optional assets

The game runs without these and falls back to flat colours and silence:

- `assets/cars/`: any `.glb` car models (for example the Kenney Car Kit, CC0)
- `assets/sfx/`: `click`, `cash`, `break_in`, `alert`, `bust` and `goal` as `.ogg` files

Sources and licences for the assets that are included are listed in `assets/CREDITS.md`.
