# Asset credits

Picked from the Free Game Dev Assets catalog (github.com/TMHSDigital/Free-Game-Dev-Assets).
Some of these come with conditions you must keep if you redistribute the game or reuse the files:

- The GDQuest mannequin (CC-BY 4.0) and the OpenStreetMap data (ODbL) require attribution. The root README lists both, and the game shows the map's credit on screen at the start and in the pause menu. The mannequin only stands in for a person whose file is missing, but it is still in the game's files.
- The people and the standing move from the Microsoft Rocketbox avatar library are under the MIT License: keep `people/LICENSE-Rocketbox.txt` with them in every copy and build of the game. The game also shows the credit on screen at the start and in the pause menu.
- The fonts are under the SIL Open Font License: keep the `OFL-*.txt` licence files next to them.

The CC0 assets (textures, sky, vehicles, sound effects, animations) need no attribution; they are listed so it is clear where each file came from.

Every file bundled in `assets/`:

| File | Source | Licence |
|---|---|---|
| fonts/LeagueGothic.ttf | League Gothic, The League of Moveable Type (via github.com/google/fonts) | SIL OFL 1.1 (fonts/OFL-LeagueGothic.txt) |
| fonts/AtkinsonHyperlegible-Regular.ttf, fonts/AtkinsonHyperlegible-Bold.ttf | Atkinson Hyperlegible, Braille Institute (via github.com/google/fonts) | SIL OFL 1.1 (fonts/OFL-AtkinsonHyperlegible.txt) |
| tex/asphalt_color.jpg, tex/brick_color.jpg, tex/brick_normal.jpg, tex/concrete_color.jpg | ambientCG (ambientcg.com) | CC0 |
| sky/sky.hdr | Poly Haven (polyhaven.com) | CC0 |
| cars/vehicle-truck-green.glb, -purple, -red, -yellow, cars/Textures/colormap.png | Kenney, vehicle-truck models from Starter Kit Racing (github.com/KenneyNL/Starter-Kit-Racing) | CC0 |
| sfx/click.ogg, sfx/goal.ogg, sfx/ambience.ogg | Kenney, City Builder starter kit on GitHub (github.com/KenneyNL) | CC0 |
| sfx/cash.ogg, sfx/walking.ogg | Kenney, Platformer starter kit on GitHub (github.com/KenneyNL) | CC0 |
| sfx/break_in.ogg, sfx/engine.ogg | Kenney, Racing starter kit on GitHub (github.com/KenneyNL) | CC0 |
| sfx/alert.ogg, sfx/bust.ogg | Kenney, FPS starter kit on GitHub (github.com/KenneyNL) | CC0 |
| anims/actions.res | Quaternius, Universal Animation Library (Standard, free) (quaternius.com, quaternius.itch.io/universal-animation-library; glTF mirror github.com/J-Ponzo/gltf-universal-animation-library). Retargeted onto the mannequin by anims/retarget_anims.gd (this project's own script); punch_3 is the mannequin's own fight_punch | CC0 |
| anims/actions_player_m.res, anims/actions_player_f.res | The same Quaternius library, put on the MakeHuman skeletons of people/player. The calm standing move (`idle`) is from the Microsoft Rocketbox Avatar Library (github.com/microsoft/Microsoft-Rocketbox) | CC0; `idle` MIT (people/LICENSE-Rocketbox.txt) |
| people/player/ (body, clothes, hair, eyes and their pictures) | MakeHuman: the data files of MPFB 2.0.18 (github.com/makehumancommunity/mpfb2) and the MakeHuman system assets (static.makehumancommunity.org), exported as parts. The label on the jeans and a printed logo are painted over. The data is CC0; none of MPFB's program code (GPLv3) is used | CC0 |
| people/crowd/ (everybody but the player) | Microsoft Rocketbox Avatar Library, Copyright (c) 2020 Microsoft (github.com/microsoft/Microsoft-Rocketbox, commit 0943055). Pictures scaled down to 512 px or less. Changed: prints and a maker's name on clothes painted over, the crew's clothes painted teal, the security guards' uniforms repainted as police | MIT (people/LICENSE-Rocketbox.txt) |
| anims/actions_crowd_m.res, anims/actions_crowd_f.res | The Quaternius library again, put on the Rocketbox skeletons; the standing move (`idle`) is Rocketbox's own | CC0; `idle` MIT (people/LICENSE-Rocketbox.txt) |
| chars/mannequiny.glb | GDQuest Open 3D Mannequin (github.com/gdquest-demos/godot-3d-mannequin). Credit: GDQuest and contributors (https://www.gdquest.com/) | CC-BY 4.0 (attribution required) |

The other sounds (punches and swings, gunshots, the car horn, tyre skids, the spray can, rain, pigeon wings) are generated in code and use no files.

Map data (c) OpenStreetMap contributors, ODbL.

The game runs without tex/, sky/, cars/, sfx/ and anims/: it falls back to flat colours and silence.
