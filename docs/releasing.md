# Cutting a release

A release on GitHub is a number, a tag and notes. The Windows build is **never** published there: the game is going to be sold, and everybody can download what a public repository offers, workflow artifacts included. The release workflow builds the game, tries it out and throws it away. GitHub adds links to the source code of the tag to every release by itself; that can't be turned off, and it is the same code everybody can see here anyway.

- **The version** is `application/config/version` in `lower_east_side/project.godot`, and nowhere else. The title screen shows it, and the Windows exe has it as its file and product version. A save has its own version number, which has nothing to do with this one.
- **Numbers** are three whole numbers, like `0.2.0`: the middle one goes up for new things to play, the last one for fixes. 0.x versions are marked as pre-releases. 1.0.0 is kept for the launch on Steam.
- **The notes** are that version's part of [`CHANGELOG.md`](../CHANGELOG.md). Write new entries under Unreleased as things change.

## The steps

You need Windows and PowerShell 7, on a clean `main` that is the same as on GitHub.

1. `./tools/release.ps1 -Prepare 0.2.0` sets the version and moves the Unreleased entries under it. It refuses if something isn't right, and commits nothing. (0.1.0 is prepared already: start at step 3.)
2. Read the changes with `git diff`, commit both files and push `main`.
3. Wait until the tests on `main` have passed. To be sure of the rest, start the **Release** workflow by hand on `main` (Actions, Release, Run workflow): that is a dry run, which does everything except create the release. That last step is rehearsed against GitHub, with the same script (`tools/publish.ps1`) and nothing created.
4. Tag the commit and push the tag. This is what starts the release:

   ```sh
   git tag -a v0.2.0 -m "Version 0.2.0"
   git push origin v0.2.0
   ```

The workflow checks that the tag fits the version and the changelog and that the commit is on `main`, runs all tests, builds the game with the pinned Godot, starts the exe and checks its version. Only if all of that worked does it create the release.

`./tools/release.ps1 -Build` makes the same Windows build on your computer, from the last commit, as a zip in `build/`, which git ignores. The first time, it downloads Godot and its export templates (about 1.4 GB). Next to the exe, the `licenses` folder has the licenses of everybody whose work is in the game: keep it with every copy.

## If a release fails

Nothing has been published: the release is created last, in one step.

- **A hiccup** (a download, a machine): open the run and choose "Re-run failed jobs".
- **The workflow itself was broken:** running the jobs again doesn't help, because a run always uses the files of the tagged commit. Fix it on `main` and go on as for a broken build, below.
- **The tag was wrong** (it doesn't fit the version, or the commit isn't on `main`): delete it with `git push origin :refs/tags/v0.2.0` and `git tag -d v0.2.0`, and tag the right commit.
- **Something in the game or the build is broken:** delete the tag the same way, fix it on `main`, wait for the tests, and tag the new commit. The number can stay, because nobody has seen it.
- **The release is out and turns out to be bad:** leave the tag and the release as they are, and bring out the next number.

## Changing the Godot version

The version and its SHA512 checksums stand at the top of `tools/release.ps1`, and those of the tests in `.github/workflows/tests.yml`. Change them together. They come from the `SHA512-SUMS.txt` of the release on Godot's GitHub page.

## Steam, later

An upload to Steam would go into the `build` job of `.github/workflows/release.yml`, right after the build has been tried and before it is thrown away. There is none yet.
