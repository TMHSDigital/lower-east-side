extends RefCounted
## What a release rests on (docs/releasing.md): one version, with notes in the changelog; an
## export preset that takes the data and the licenses along and leaves the tests and the debug
## scripts out; and workflows that never put the build where anybody can download it.

const GROUP := "release"
const Title := preload("res://scripts/ui/title_screen.gd")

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
	# Files the engine doesn't import are only exported if the preset names them.
	var takes: PackedStringArray = str(presets.get_value("preset.0", "include_filter")).split(", ")
	var plain := ["LICENSE-APACHE-2.0.txt", "assets/CREDITS.md", "assets/people/LICENSE-Rocketbox.txt"]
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
