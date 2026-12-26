# Instructions for coding agents

The owner keeps working on this machine while agents run tests, so test runs must never take the screen, keyboard, mouse or speakers.

- Run every test, check, screenshot and benchmark through `tools/test.ps1` (from the repo root, in PowerShell 7):
  - `./tools/test.ps1` for the unit tests, every autotest part three times and `--continue-check` (headless, silent)
  - `./tools/test.ps1 -Unit`, `-Autotest [-Part <name>] [-Runs N]` or `-Continue` for one of them; the parts are `PARTS` in `lower_east_side/scripts/debug/autotest.gd`
  - `./tools/test.ps1 -Screenshot shots/<name>.png [-Pose <pose>] [-Time day|dusk|night] [-Rain]` for a screenshot
  - `./tools/test.ps1 -Bench` for the benchmark
  - `./tools/test.ps1 -Glare shots/glare` after changing a shader: it looks down long streets at night for balls of white light (a pixel that is infinite or not a number, spread by the bloom)
  - `./tools/test.ps1 -BakeWorld` after adding a place, to add it to `lower_east_side/data/places.json`; never edit or re-bake what is already there. Also after changing the streets or how `scripts/world/ground.gd` draws them: it writes `lower_east_side/data/streets.bin` again (delete the file first if only the drawing changed)
- The script gives every run its own temporary user folder and fails if the owner's real one changes. Never point a test at the real save or settings.
- Never launch `godot` yourself without `--headless --audio-driver Dummy`. Any windowed run goes through `tools/test.ps1`, which keeps the window unfocused and off-screen.
- Never pass `-f`/`--fullscreen`, `-t`/`--always-on-top` or `-m`/`--maximized`.
- The project targets Godot 4.5: use 4.5 APIs only. Don't commit `project.godot` changes, `.uid` files or `.import` churn; stage files by explicit path.
- Credit the owner as TMHSDigital only; never write a personal name.
