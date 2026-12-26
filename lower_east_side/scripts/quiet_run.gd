extends RefCounted
## Keeps test, screenshot and benchmark runs silent and out of the way (#59, #60).
## Any debug switch below (or the unit test runner) makes the run quiet: every audio
## bus is muted, the saved fullscreen setting is ignored, the mouse is never captured,
## and a window, if there is one, never takes focus and is moved off every screen.
## Nothing here changes a normal run with no switches, or a release export
## (DebugTools.read_switches() is empty there).

const SWITCHES := ["--autotest", "--continue-check", "--screenshot", "--bench", "--pose",
	"--time", "--rain", "--heat", "--balance", "--bake-world", "--glare", "SIGNPROBE"]
## Gap between the parked window and the leftmost screen edge.
const MARGIN := 64

## Set by engage(); settings.gd keeps the buses muted and skips fullscreen while it is on.
static var active := false

## Whether a run with these switches is a test, screenshot or benchmark run.
static func is_quiet_run(switches: Dictionary, test_runner := false) -> bool:
	if test_runner:
		return true
	for s in SWITCHES:
		if switches.has(s):
			return true
	return false

## Where to park a window of `size` so no part of it is on any of `screens` (their
## rects): left of the leftmost screen, at the top of the topmost one.
static func offscreen_position(screens: Array[Rect2i], size: Vector2i) -> Vector2i:
	if screens.is_empty():
		return Vector2i(-size.x - MARGIN, 0)
	var left := screens[0].position.x
	var top := screens[0].position.y
	for r in screens:
		left = mini(left, r.position.x)
		top = mini(top, r.position.y)
	return Vector2i(left - size.x - MARGIN, top)

## The window size a quiet run asks for with --window-size=WxH (tools/test.ps1 -Size),
## for checking a layout at a smaller window; the project's size without it, or when
## the value doesn't parse.
static func window_size(switches: Dictionary) -> Vector2i:
	var size := Vector2i(ProjectSettings.get_setting("display/window/size/viewport_width"),
		ProjectSettings.get_setting("display/window/size/viewport_height"))
	var v = switches.get("--window-size")
	if typeof(v) != TYPE_STRING:
		return size
	var parts: PackedStringArray = String(v).to_lower().split("x")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return size
	var asked := Vector2i(parts[0].to_int(), parts[1].to_int())
	return asked if asked.x >= 320 and asked.y >= 200 else size

## Whether the game may capture the mouse: only in a windowed, non-quiet run.
static func may_capture_mouse() -> bool:
	return not active and DisplayServer.get_name() != "headless"

## Mutes every audio bus.
static func mute_all() -> void:
	for i in AudioServer.bus_count:
		AudioServer.set_bus_mute(i, true)

## Makes the run quiet if the switches call for it. Returns whether it did.
## Call it before anything plays a sound or applies the settings.
static func engage(switches: Dictionary, test_runner := false) -> bool:
	if not is_quiet_run(switches, test_runner):
		return false
	active = true
	mute_all()
	if DisplayServer.get_name() != "headless":
		_park_window(window_size(switches))
	return true

## No focus, not on top, mouse free, windowed, and off every screen, at `size` (the
## project's window size unless --window-size asks for another; tools/test.ps1 starts
## the window tiny so little of it shows before this runs). An off-screen window still
## renders (only a minimized one stops drawing), so screenshots work.
static func _park_window(size: Vector2i) -> void:
	var w := DisplayServer.MAIN_WINDOW_ID
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if DisplayServer.window_get_mode(w) != DisplayServer.WINDOW_MODE_WINDOWED:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED, w)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, false, w)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true, w)
	var screens: Array[Rect2i] = []
	for i in DisplayServer.get_screen_count():
		screens.append(Rect2i(DisplayServer.screen_get_position(i), DisplayServer.screen_get_size(i)))
	DisplayServer.window_set_position(offscreen_position(screens, size), w)
	if DisplayServer.window_get_size(w) != size:
		DisplayServer.window_set_size(size, w)  # grown only once it is off-screen
