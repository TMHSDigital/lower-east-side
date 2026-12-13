<div align="center">

<img src=".github/assets/banner.jpg" alt="Lower East Side: a player on a sidewalk, with storefronts and green street signs" width="100%" />

<br />
<br />

[![Tests](https://img.shields.io/github/actions/workflow/status/TMHSDigital/lower-east-side/tests.yml?branch=main&style=flat-square&label=tests&labelColor=0a0a0e)](https://github.com/TMHSDigital/lower-east-side/actions/workflows/tests.yml)
[![Godot](https://img.shields.io/badge/Godot-4.5%2B-478cbf?style=flat-square&logo=godotengine&logoColor=white&labelColor=0a0a0e)](https://godotengine.org)
[![Code: GDScript](https://img.shields.io/badge/code-GDScript%20%2B%20shaders-2eaa5a?style=flat-square&labelColor=0a0a0e)](lower_east_side/scripts)
[![Map data: ODbL](https://img.shields.io/badge/map%20data-OpenStreetMap%20ODbL-7ebc6f?style=flat-square&labelColor=0a0a0e)](https://www.openstreetmap.org/copyright)
[![License: Apache 2.0](https://img.shields.io/badge/license-Apache%202.0-e8c547?style=flat-square&labelColor=0a0a0e)](LICENSE)
[![Good first issues](https://img.shields.io/github/issues/TMHSDigital/lower-east-side/good%20first%20issue?style=flat-square&label=good%20first%20issues&color=7057ff&labelColor=0a0a0e)](https://github.com/TMHSDigital/lower-east-side/issues?q=is%3Aopen+label%3A%22good+first+issue%22)

**A small open-world crime game set on the real streets of Manhattan's Lower East Side.**<br />
Break into cars, work the card table, buy the corner bodega, and stay one step ahead of the cops.

[Screenshots](#screenshots) ·
[The hustle](#the-hustle) ·
[Quick start](#quick-start) ·
[How it works](#how-it-works) ·
[Tests](#tests) ·
[Roadmap](#roadmap) ·
[Contributing](#contributing)

</div>

<br />

<a id="screenshots"></a>

## Screenshots

<table>
  <tr>
    <td width="50%" valign="top">
      <img src=".github/assets/default.jpg" alt="The player on a sidewalk; across the street, a row of shops and the bodega with its FOR SALE sign" width="100%" />
      <sub><b>Down the block from Rivington and Ludlow.</b> The bodega across the street is for sale. $600 and it's yours.</sub>
    </td>
    <td width="50%" valign="top">
      <img src=".github/assets/cards.jpg" alt="The player at a folding card table; a timing bar asks to press E when the card lines up with the green" width="100%" />
      <sub><b>Find the Queen.</b> Stop the needle on the green to win, or on the yellow for the big payout.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src=".github/assets/traffic.jpg" alt="A yellow pickup truck crossing an intersection at Delancey Street" width="100%" />
      <sub><b>Delancey Street.</b> Traffic follows the real street network and turns at the corners.</sub>
    </td>
    <td width="50%" valign="top">
      <img src=".github/assets/signs.jpg" alt="Storefronts with painted sign bands reading FISH MARKET and NAIL SALON" width="100%" />
      <sub><b>Storefronts.</b> Over 900 shop signs, placed only on walls that face a street.</sub>
    </td>
  </tr>
</table>

<a id="the-hustle"></a>

## The hustle

You start with nothing. **Own a business and bank $2,000 to win.**

| Hustle | How it works | Pays |
|---|---|---|
| **Car break-ins** | Walk up to a parked car and press E. You come away with a stereo, a laptop bag, a phone, a GPS unit or a sunglasses case. The car is back 75 seconds later. | Loot to sell |
| **The fence** | Sell whatever you're carrying, no questions asked. He's a long walk from where you start. | $60 to $220 an item |
| **Find the Queen** | A street card game with a timing bar. Green wins, yellow wins big, anything else loses. The dealer won't play while the cops are after you. | $55, or $90 on yellow |
| **Street dice** | A crew shooting craps on a piece of cardboard. Pick a $25, $50 or $100 stake and roll: 7 or 11 wins, 2, 3 or 12 loses, anything else is your point, and you roll until you hit it again or throw a 7. Every round draws a little heat, more for a $100 win or a winning streak, and the crew won't roll while the cops are after you. | Even money |
| **The bodega** | Buy it for $600. The register fills by $25 every 5 seconds, up to $400. Come back and collect. | Steady income |
| **The laundromat** | Buy it for $1,500 once the bodega is yours. The register fills by $40 every 5 seconds, up to $600. | Bigger income |

### Heat

Every crime raises your **heat**. It starts to cool 6 seconds after your last one.

| Heat | Status | What happens |
|---|---|---|
| 0 to 24 | **Calm** | Nobody's watching. |
| 25 to 49 | **Noticed** | People are starting to look. |
| 50 to 74 | **Wanted** | Two cops on foot come looking for you. |
| 75 and up | **Hunted** | Four cops in the area. |

If a cop catches you while you're Wanted or worse, you're **busted**: they take half your cash and your heat resets.

<a id="quick-start"></a>

## Quick start

1. Install [Godot 4.5 or later](https://godotengine.org/download) (the standard build, not .NET).
2. Clone the repo and open `lower_east_side/project.godot` in Godot.
3. Press **F5**.

The map ships with the repo, so the game runs offline. If `data/les.json` is missing, it downloads the same area from OpenStreetMap on first run and caches it. If that download fails, press R to try again.

| Action | Keyboard and mouse | Controller |
|---|---|---|
| Move | WASD | Left stick |
| Look | Mouse | Right stick |
| Sprint | Shift | Click the left stick |
| Jump | Space | A |
| Use, steal, buy | E | X |
| Pause, settings, quit | Esc | Start |
| Fullscreen | F11 | |

The run saves every 30 seconds and when you quit, and picks up where you left off next time, down to the goods in your hands and your heat. Esc > New run starts over. The game also pauses when its window loses focus.

<a id="how-it-works"></a>

## How it works

There are no hand-built levels. At startup the game reads an OpenStreetMap export of a few blocks around Delancey, Rivington, Stanton, Orchard, Ludlow and Essex, and builds the neighborhood from it:

- **591 buildings** are extruded from their real footprints, at their mapped height, or 4 to 6 floors when the height isn't mapped.
- **Streets** are laid at their real widths, with lane markings, and a ring of backdrop blocks closes off the edge of the map.
- **Gameplay is placed by searching the map**, not by hand. The bodega, laundromat, card table and fence go on open sidewalk at the building line, cars park at the curb, and corner signs go where there's room for the plate.
- **Every run is different.** You start on a random sidewalk near the middle of the map, and everything else is placed around you.

| Script | Job |
|---|---|
| [`main.gd`](lower_east_side/scripts/main.gd) | Loads the map, then places the player, gameplay objects and traffic |
| [`city_builder.gd`](lower_east_side/scripts/city_builder.gd) | OpenStreetMap data to building and street meshes |
| [`placement.gd`](lower_east_side/scripts/placement.gd) | Finds curbside and parking spots |
| [`road_grid.gd`](lower_east_side/scripts/road_grid.gd) | Fast "is this on a street?" lookups |
| [`signs.gd`](lower_east_side/scripts/signs.gd) | Street-corner and shop signs |
| [`cop_director.gd`](lower_east_side/scripts/cop_director.gd) | Sends cops in, or away, as your heat changes |
| [`game_state.gd`](lower_east_side/scripts/game_state.gd) | Cash, heat, busts and the goal |
| [`player.gd`](lower_east_side/scripts/player.gd) | Movement, camera and controller bindings |
| [`hud.gd`](lower_east_side/scripts/hud.gd) | Cash, heat, prompts and the card game's timing bar |
| [`dice_game.gd`](lower_east_side/scripts/dice_game.gd), [`dice_rules.gd`](lower_east_side/scripts/dice_rules.gd) | Street dice: the game on the sidewalk, its panel, and the craps rules |
| [`waypoint.gd`](lower_east_side/scripts/waypoint.gd) | The arrow to the fence, a business or a car to break into |
| [`pause_menu.gd`](lower_east_side/scripts/pause_menu.gd) | Pause menu and settings |
| [`settings.gd`](lower_east_side/scripts/settings.gd) | Settings and the best time, kept in `settings.cfg` |
| [`save_game.gd`](lower_east_side/scripts/save_game.gd) | Saving and continuing a run |
| [`results.gd`](lower_east_side/scripts/results.gd) | The results screen after the goal |
| [`debug_tools.gd`](lower_east_side/scripts/debug_tools.gd) | The autotest and screenshot poses (debug builds only) |

To play a different part of the city, change `BBOX` at the top of `city_builder.gd`, then delete `data/les.json` and the cached copy (in Godot: Project > Open User Data Folder > `les_cache.json`).

<a id="tests"></a>

## Tests

These commands run without a window and exit with code 1 if anything fails. CI runs them on every push and pull request, on Godot 4.5.2 and 4.7.1.

```sh
# Unit tests: game rules, map data checks, card timing and assist, cop spawns, settings, pause, saves, waypoint, results
godot --headless --path lower_east_side --script res://tests/run_tests.gd

# Plays the whole loop (steal, sell, cards, cops, bodega, goal) and checks every step
godot --headless --path lower_east_side -- --autotest

# Buys the bodega, saves, restarts from the save and checks the run comes back the same
godot --headless --path lower_east_side -- --continue-check
```

On a fresh clone, run `godot --headless --path lower_east_side --import` once first, or open the project in the editor.

There are more debug switches, such as screenshot poses, in [`lower_east_side/README.md`](lower_east_side/README.md).

<a id="roadmap"></a>

## Roadmap

- [x] A neighborhood built from OpenStreetMap, with storefronts, street signs and street sound
- [x] Car break-ins and a fence
- [x] Find the Queen
- [x] A bodega to buy and collect from
- [x] Heat, cops on foot and busts
- [x] Traffic on the real street network
- [x] Controller support
- [x] Pause menu and settings
- [x] Save and continue a run
- [x] A waypoint to the fence and the bodega
- [x] Results screen and new run
- [x] Street dice
- [x] A second business: the laundromat
- [ ] More businesses to own

<a id="contributing"></a>

## Contributing

Pull requests are welcome. Issues labelled [good first issue](https://github.com/TMHSDigital/lower-east-side/issues?q=is%3Aopen+label%3A%22good+first+issue%22) are small and come with the files to look at. Before you open a PR, run the test commands above. If you change gameplay, add a check to the autotest or a unit test that would catch it breaking.

<a id="license"></a>

## License and credits

The code is licensed under the [Apache License 2.0](LICENSE).

- **Map data** (`lower_east_side/data/les.json`) is derived from [OpenStreetMap](https://www.openstreetmap.org/copyright), © OpenStreetMap contributors, and is available under the Open Database License (ODbL).
- **Character:** [GDQuest](https://www.gdquest.com/) Open 3D Mannequin, CC-BY 4.0, by GDQuest and contributors.
- **Fonts:** League Gothic and Atkinson Hyperlegible, under the SIL Open Font License (licence files in `lower_east_side/assets/fonts`).
- **Textures** from [ambientCG](https://ambientcg.com) and the **sky** from [Poly Haven](https://polyhaven.com), CC0.
- **Vehicles and sound effects** from [Kenney](https://kenney.nl), CC0.

Full asset credits are in [`lower_east_side/assets/CREDITS.md`](lower_east_side/assets/CREDITS.md).
