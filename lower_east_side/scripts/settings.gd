extends RefCounted
## Player settings and the best goal time, kept in user://settings.cfg. Use the static functions:
##   Settings.get_value("mouse_sensitivity"), Settings.set_value("invert_y", true)
## Values are loaded on first use and saved on every change.

const QuietRun := preload("res://scripts/quiet_run.gd")
const PATH := "user://settings.cfg"
const DEFAULTS := {
	"mouse_sensitivity": 0.003,
	"invert_y": false,
	"volume": 1.0,
	"card_assist": false,  # slower needle and wider zone in the card game
	"fullscreen": false,
	"top_arrow": true,  # the waypoint arrow at the top of the screen (waypoint.gd)
	"low_graphics": false,  # a coarser picture for a slower machine (picture())
	"minimap": true,  # the corner minimap (ui/minimap.gd)
}

static var path := PATH  # tests point this at a scratch file
static var _values := {}

static func get_value(key: String) -> Variant:
	if _values.is_empty():
		load_file()
	return _values.get(key, DEFAULTS.get(key))

static func set_value(key: String, value: Variant) -> void:
	if _values.is_empty():
		load_file()
	_values[key] = value
	apply()
	save_file()

## Reads the file. Missing or wrong-typed values fall back to the defaults.
static func load_file() -> void:
	_values = DEFAULTS.duplicate()
	var cf := _open()
	if cf:
		for key in DEFAULTS:
			var v = cf.get_value("settings", key, DEFAULTS[key])
			var want := typeof(DEFAULTS[key])
			if want == TYPE_FLOAT and typeof(v) == TYPE_INT:
				v = float(v)
			if typeof(v) == want:
				_values[key] = v
	apply()

static func save_file() -> void:
	var cf := _open()  # keep any other sections in the file
	if cf == null:
		cf = ConfigFile.new()
	for key in _values:
		cf.set_value("settings", key, _values[key])
	_write(cf)

## Fastest goal time in seconds, or 0 if the goal was never reached. Kept in the
## same file, in its own [records] section.
static func best_time() -> float:
	var cf := _open()
	if cf == null:
		return 0.0
	var v = cf.get_value("records", "best_time", 0.0)
	return float(v) if typeof(v) in [TYPE_INT, TYPE_FLOAT] else 0.0

static func set_best_time(secs: float) -> void:
	var cf := _open()
	if cf == null:
		cf = ConfigFile.new()
	cf.set_value("records", "best_time", secs)
	_write(cf)

## Every value in one section of the file, such as the key bindings in [keys].
static func section(name: String) -> Dictionary:
	var out := {}
	var cf := _open()
	if cf and cf.has_section(name):
		for key in cf.get_section_keys(name):
			out[key] = cf.get_value(name, key)
	return out

static func set_section(name: String, values: Dictionary) -> void:
	var cf := _open()
	if cf == null:
		cf = ConfigFile.new()
	for key in values:
		cf.set_value(name, key, values[key])
	_write(cf)

## The file, or the temp copy a crash mid-write left behind; null if neither loads.
static func _open() -> ConfigFile:
	for file in [path, path + ".tmp"]:
		var cf := ConfigFile.new()
		if FileAccess.file_exists(file) and cf.load(file) == OK:
			return cf
	return null

## Writes through a temp file, so a crash never leaves half a settings file.
static func _write(cf: ConfigFile) -> void:
	var tmp := path + ".tmp"
	var ok := cf.save(tmp) == OK
	if ok:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		ok = DirAccess.rename_absolute(tmp, path) == OK
	if not ok:
		push_warning("Could not save settings to %s" % path)

## Pushes the settings that are not read on demand (volume, fullscreen) into the engine.
## A quiet run (tests, screenshots, benchmarks) stays muted and windowed whatever is saved.
static func apply() -> void:
	var v: float = clampf(_values.get("volume", 1.0), 0.0, 1.0)
	AudioServer.set_bus_mute(0, v <= 0.001)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(v, 0.001)))
	picture(_values.get("low_graphics", false))
	if QuietRun.active:
		QuietRun.mute_all()
	elif DisplayServer.get_name() != "headless":
		var mode := window_mode_for(_values.get("fullscreen", false), DisplayServer.window_get_mode())
		if mode >= 0:
			DisplayServer.window_set_mode(mode)

## The low graphics setting: the 3D picture is drawn at two thirds of the window's size and with
## less smoothing of its edges. Words and menus stay sharp.
static func picture(low: bool) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	tree.root.scaling_3d_scale = 0.67 if low else 1.0
	tree.root.msaa_3d = Viewport.MSAA_2X if low else ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d")

## The window mode to switch to for the fullscreen setting, or -1 to leave it alone
## (so a maximized window stays maximized when another setting changes).
static func window_mode_for(fullscreen: bool, current: int) -> int:
	var is_full := current in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	if fullscreen == is_full:
		return -1
	return DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
