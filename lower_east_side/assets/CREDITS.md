# Asset credits

Picked from the Free Game Dev Assets catalog (github.com/TMHSDigital/Free-Game-Dev-Assets).
Some of these come with conditions you must keep if you redistribute the game or reuse the files:

- The GDQuest mannequin (CC-BY 4.0) and the OpenStreetMap data (ODbL) require attribution. The game shows both credits on screen at the start and in the pause menu, and the root README lists them.
- The fonts are under the SIL Open Font License: keep the `OFL-*.txt` licence files next to them.

The CC0 assets (textures, sky, vehicles, sound effects, animations) need no attribution; they are listed so it is clear where each file came from.

| Folder | Source | Licence |
|---|---|---|
| fonts/LeagueGothic.ttf | League Gothic, The League of Moveable Type (via github.com/google/fonts) | SIL OFL 1.1 (fonts/OFL-LeagueGothic.txt) |
| fonts/AtkinsonHyperlegible-*.ttf | Atkinson Hyperlegible, Braille Institute (via github.com/google/fonts) | SIL OFL 1.1 (fonts/OFL-AtkinsonHyperlegible.txt) |
| tex/ | ambientCG (ambientcg.com) | CC0 |
| sky/ | Poly Haven (polyhaven.com) | CC0 |
| cars/ | Kenney, vehicle-truck models from Starter Kit Racing (github.com/KenneyNL/Starter-Kit-Racing) | CC0 |
| sfx/ | Kenney starter kits on GitHub: City Builder (click, goal, ambience), Platformer (cash, walking), Racing (break_in, engine), FPS (alert, bust) (github.com/KenneyNL) | CC0 |
| anims/actions.res | Quaternius, Universal Animation Library (Standard, free) (quaternius.com, quaternius.itch.io/universal-animation-library; glTF mirror github.com/J-Ponzo/gltf-universal-animation-library). Retargeted onto the mannequin by anims/retarget_anims.gd; punch_3 is the mannequin's own fight_punch | CC0 |
| chars/mannequiny.glb | GDQuest Open 3D Mannequin (github.com/gdquest-demos/godot-3d-mannequin). Credit: GDQuest and contributors (https://www.gdquest.com/) | CC-BY 4.0 (attribution required) |

Map data (c) OpenStreetMap contributors, ODbL.

The game runs without tex/, sky/, cars/, sfx/ and anims/: it falls back to flat colours and silence.
