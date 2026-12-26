extends RefCounted
## Test, screenshot and benchmark runs stay silent and out of the way (#59, #60):
## which runs count as quiet, where the window is parked, and that the saved
## settings can't unmute a quiet run.

const GROUP := "quiet_run"

static func run(t: SceneTree) -> void:
	var Q = load("res://scripts/quiet_run.gd")
	var S = load("res://scripts/settings.gd")
	# Which runs are quiet.
	for s in ["--autotest", "--continue-check", "--screenshot", "--bench", "--pose", "--time", "--rain", "--glare", "SIGNPROBE"]:
		t._check(Q.is_quiet_run({s: true}), "%s makes the run quiet" % s)
	t._check(Q.is_quiet_run({"--screenshot": "out.png", "--pose": "street"}), "a screenshot with a pose is quiet")
	t._check(not Q.is_quiet_run({}), "a normal run (no switches) is not quiet")
	var project := Vector2i(ProjectSettings.get_setting("display/window/size/viewport_width"),
		ProjectSettings.get_setting("display/window/size/viewport_height"))
	t._check(Q.window_size({}) == project, "no --window-size: the project's window size")
	t._check(Q.window_size({"--window-size": "1280x720"}) == Vector2i(1280, 720), "--window-size=1280x720 asks for that size")
	t._check(Q.window_size({"--window-size": "big"}) == project and Q.window_size({"--window-size": "10x10"}) == project
		and Q.window_size({"--window-size": true}) == project, "a size that doesn't parse, or is tiny, is ignored")
	t._check(not Q.is_quiet_run({"--something-else": true}), "an unknown switch alone is not quiet")
	t._check(Q.is_quiet_run({}, true), "the unit test runner is quiet")
	# Where the window goes: fully left of every screen.
	var size := Vector2i(1600, 900)
	var one: Array[Rect2i] = [Rect2i(0, 0, 2560, 1440)]
	var p: Vector2i = Q.offscreen_position(one, size)
	t._check(p.x + size.x <= 0 and p.y == 0, "one screen: the window ends left of it (%s)" % p)
	var two: Array[Rect2i] = [Rect2i(0, 0, 1920, 1080), Rect2i(-1920, -200, 1920, 1080)]
	p = Q.offscreen_position(two, size)
	var rect := Rect2i(p, size)
	t._check(not rect.intersects(two[0]) and not rect.intersects(two[1]) and p.y == -200,
		"two screens, one to the left and higher: the window touches neither (%s)" % p)
	var none: Array[Rect2i] = []
	t._check(Q.offscreen_position(none, size).x + size.x < 0, "no screen info: still left of the origin")
	# The runner itself is quiet: every bus muted, no mouse capture.
	t._check(Q.active, "the unit test runner turned quiet mode on")
	t._check(not Q.may_capture_mouse(), "a quiet run never captures the mouse")
	var all_muted := func() -> bool:
		for i in AudioServer.bus_count:
			if not AudioServer.is_bus_mute(i):
				return false
		return true
	t._check(all_muted.call(), "every audio bus is muted in the test run")
	# Saved settings can't unmute a quiet run, and a normal run unmutes as before.
	var old_path: String = S.path
	S.path = "user://_test_quiet_settings.cfg"
	S.load_file()
	S.set_value("volume", 1.0)
	t._check(all_muted.call(), "volume 1.0 from the settings leaves a quiet run muted")
	Q.active = false
	S.apply()
	t._check(not AudioServer.is_bus_mute(0), "with quiet mode off, volume 1.0 unmutes the master bus")
	t._check(Q.engage({"--bench": true}) and Q.active and all_muted.call(), "engage() mutes every bus for a bench run")
	Q.active = false
	t._check(not Q.engage({}) and not Q.active, "engage() leaves a normal run alone")
	Q.engage({}, true)  # back to quiet for the rest of the tests
	DirAccess.remove_absolute(S.path)
	S.path = old_path
	S.load_file()
	t._finished.append(GROUP)
