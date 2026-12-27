extends RefCounted
## What a release rests on (docs/releasing.md): one version, with notes in the changelog; an
## export preset that takes the data and the licenses along and leaves the tests and the debug
## scripts out; and workflows that never put the build where anybody can download it.

const GROUP := "release"
const Title := preload("res://scripts/ui/title_screen.gd")
const WindowIcon := preload("res://scripts/window_icon.gd")

static func _read(path: String) -> String:
	return FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("..").path_join(path)).replace("\r\n", "\n")

static func run(t: SceneTree) -> void:
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	var number := RegEx.create_from_string("^(0|[1-9]\\d*)\\.(0|[1-9]\\d*)\\.(0|[1-9]\\d*)$")
	t._check(number.search(version) != null, "the project's version is three numbers (%s)" % version)
	t._check("\n## [%s] - " % version in _read("CHANGELOG.md"), "the changelog has notes for %s" % version)
	t._check("\n## [Unreleased]\n" in _read("CHANGELOG.md"), "and room for what comes next")
	var title: CanvasLayer = Title.new()
	t.root.add_child(title)
	t._check(title.version_label.text == "Version " + version, "the title screen shows it (%s)" % title.version_label.text)
	title.free()

	var presets := ConfigFile.new()
	t._check(presets.load("res://export_presets.cfg") == OK and presets.get_value("preset.0", "name") == "Windows", "there is a Windows preset")
	for key in ["application/file_version", "application/product_version"]:
		t._check(presets.get_value("preset.0.options", key) == "", "%s is left to the project's version" % key)
	var leaves_out: PackedStringArray = str(presets.get_value("preset.0", "exclude_filter")).split(", ")
	t._check("tests/*" in leaves_out and "scripts/debug/*" in leaves_out, "it leaves out the tests and the debug scripts")
	# The game's own icon. The .ico has a drawing for every size Windows uses. It goes into the exe,
	# and into the pack for the window (scripts/window_icon.gd).
	const ICO := "res://assets/icon/icon.ico"
	t._check(presets.get_value("preset.0.options", "application/icon") == ICO and presets.get_value("preset.0.options", "application/modify_resources") == true, "the exe gets the game's icon")
	var icon := load(str(ProjectSettings.get_setting("application/config/icon", ""))) as Texture2D
	t._check(icon != null and icon.get_size() == Vector2(256, 256), "and there is a big picture of it")
	var ico := FileAccess.get_file_as_bytes(ICO)
	var sizes := []
	for i in (ico.decode_u16(4) if ico.size() > 6 else 0):
		sizes.append(ico[6 + 16 * i] if ico[6 + 16 * i] > 0 else 256)
	t._check(sizes == [16, 20, 24, 30, 32, 36, 40, 48, 64, 128, 256], "the icon has every size Windows uses (%s)" % [sizes])
	var file := FileAccess.get_file_as_bytes(ICO)
	for want in [[16, 16], [32, 32], [33, 36], [48, 48], [65, 128], [300, 256]]:
		var drawing := WindowIcon.picture(file, want[0])
		t._check(drawing != null and drawing.get_size() == Vector2i(want[1], want[1]), "a window that wants %d pixels gets the drawing of %d" % want)
	var small := WindowIcon.picture(file, 32)
	t._check(small.get_pixel(24, 31).r > 0.9 and small.get_pixel(24, 31).b < 0.5 and small.get_pixel(24, 0).b > small.get_pixel(24, 0).r, "the right way up and in its colors: orange below, blue above")
	t._check(WindowIcon.picture(PackedByteArray(), 32) == null and WindowIcon.wanted(96) == 32 and WindowIcon.wanted(144) == 48, "and the size goes with the screen's scale")
	t._check("\tWindowIcon.apply()" in _read("lower_east_side/scripts/main.gd"), "the game sets it when it is up")
	for step in ["Set-ExeIcon", "Test-Icon"]:
		t._check("\t\t%s (Join-Path $game $exeName)" % step in _read("tools/release.ps1"), "a build goes through %s" % step)
	# Files the engine doesn't import are only exported if the preset names them.
	var takes: PackedStringArray = str(presets.get_value("preset.0", "include_filter")).split(", ")
	var plain := ["LICENSE-APACHE-2.0.txt", "assets/CREDITS.md", "assets/people/LICENSE-Rocketbox.txt", "assets/icon/icon.ico"]
	for f in DirAccess.get_files_at("res://data"):
		if f.get_extension() in ["json", "bin"]:
			plain.append("data/" + f)
	for f in DirAccess.get_files_at("res://assets/fonts"):
		if f.get_extension() == "txt":
			plain.append("assets/fonts/" + f)
	for f in plain:
		t._check(FileAccess.file_exists("res://" + f) and Array(takes).any(func(p): return f.match(p)), "a build has %s" % f)
	# The debug scripts aren't in a build, so no script of the game may preload one.
	for f in _scripts("res://scripts"):
		t._check(not "load(\"res://scripts/debug/" in FileAccess.get_file_as_string(f), "%s does without the debug scripts" % f)

	for f in ["release.yml", "tests.yml"]:
		var flow := _read(".github/workflows/" + f)
		t._check(flow != "", "%s is there" % f)
		for bad in ["upload-artifact", "actions/cache", "gh release upload", "cache:"]:
			t._check(not bad in flow, "%s has no %s: the build stays off GitHub" % [f, bad])
		for line in flow.split("\n"):
			if "uses: " in line and not "uses: ./" in line:
				t._check(RegEx.create_from_string("@[0-9a-f]{40} ").search(line) != null, "%s pins its actions: %s" % [f, line.strip_edges()])
	# A frozen import is tried twice: both tries, the slowest test's limit and two minutes for the rest fit the job.
	var tests := _read(".github/workflows/tests.yml")
	var number_after := func(what: String) -> int: return tests.get_slice(what, 1).get_slice(" ", 0).to_int()
	var needs: int = 2 * (number_after.call("IMPORT_SECS: ") + 10) + number_after.call("run: timeout ") + 120
	var given: int = number_after.call("timeout-minutes: ") * 60
	t._check(needs > 720 and needs <= given, "two tries at the import and a test fit CI's job (%d of %d s)" % [needs, given])
	# v0.1.0 failed at its very last step: GitHub doesn't find an annotated tag as tags/NAME, only
	# by its full name. So the step is one script, which every run rehearses before the long jobs.
	var publish := _read("tools/publish.ps1")
	var release := _read(".github/workflows/release.yml")
	t._check("/commits/$FullRef\"" in publish and "-notlike 'refs/*'" in publish, "refs are looked up by their full name")
	for text in [publish, release]:
		t._check(not "commits/tags/" in text and not "commits/heads/" in text, "and never by a short one")
	t._check(publish.count("@options") == 2 and "'--verify-tag'" in publish, "the rehearsal and the release take the same options")
	t._check("if (-not $Rehearse -and $Ref -notlike 'refs/tags/v*')" in publish, "only a tag can be released")
	t._check("$nowhere = 'v0.0.0-rehearsal'" in publish, "the rehearsal asks for a tag that isn't there")
	t._check(not "gh release" in release and not "gh api" in release, "release.yml leaves all of it to the script")
	var publishing := release.get_slice("\n  publish:\n", 1)
	var before := release.get_slice("\n  publish:\n", 0)
	t._check("publish.ps1" in before.get_slice("\n  tests:\n", 0) and "-Rehearse\n" in before, "the first job rehearses the release")
	t._check(not "contents: write" in before and "contents: write" in publishing, "and only the last one may write")
	t._check("publish.ps1" in publishing and not "-Rehearse" in publishing and "if: github.event_name == 'push' && github.ref_type == 'tag'" in publishing, "which creates it, for a pushed tag only")
	t._finished.append(GROUP)

## Every script of the game itself, the debug ones left out.
static func _scripts(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		if d != "debug":
			out.append_array(_scripts(dir.path_join(d)))
	return out
