extends RefCounted
## Debug switches only work in debug builds (#11). Every script must get them from
## switches.gd, which is empty in a release build, never from the raw command line: the patrol-car pose once did, and stayed live in releases (#81).

const GROUP := "release_switches"

## Every .gd file under `dir`, as paths relative to res://scripts, subfolders included.
static func _scripts(dir: String, rel := "") -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(rel + f)
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(d), rel + d + "/"))
	return out

static func run(t: SceneTree) -> void:
	var readers: Array[String] = []
	for f in _scripts("res://scripts"):
		if f == "switches.gd":
			continue
		var src := FileAccess.get_file_as_string("res://scripts/" + f)
		if "get_cmdline_user_args" in src or "get_cmdline_args" in src:
			readers.append(f)
	t._check(readers.is_empty(), "only switches.gd reads the command line (also: %s)" % ", ".join(readers))
	t._check(_scripts("res://scripts").has("debug/debug_tools.gd"), "the scan reaches scripts in subfolders")
	var CD = load("res://scripts/cop_director.gd")
	var cd: Node = CD.new()
	t._check(cd.pose == "", "the patrol car has no screenshot pose unless main.gd passes one")
	cd.free()
	t._finished.append(GROUP)
