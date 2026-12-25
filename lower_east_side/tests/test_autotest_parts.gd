extends RefCounted
## The autotest runs in parts (--autotest=<part>), so CI can run them side by side and a
## builder can run just one. A part nobody knows must fail the run, never pass it empty.

const GROUP := "autotest_parts"
const Autotest := preload("res://scripts/debug/autotest.gd")
const DebugTools := preload("res://scripts/debug/debug_tools.gd")

static func run(t: SceneTree) -> void:
	t._check(Autotest.PARTS.has("core"), "today's steps are the core part")
	t._check(DebugTools.parts_wanted({"--autotest": "core"}) == ["core"], "one part by name")
	t._check(DebugTools.parts_wanted({"--autotest": true}) == Autotest.PARTS, "all parts by default")
	t._check(DebugTools.parts_wanted({"--autotest": "nope"}) == [], "an unknown part is an error, not a pass")
	t._check(DebugTools.parts_wanted({"--autotest": ""}) == [], "so is --autotest= with no name")

	# An unknown part ends the run with exit code 1 and says why.
	var dt: Node = DebugTools.new()
	var quits: Array[int] = []
	dt.switches = {"--autotest": "nope"}
	dt.quit_fn = func(code: int): quits.append(code)
	t.root.add_child(dt)
	dt._start_autotest()
	await t.create_timer(0.3).timeout
	t._check(quits == [1] and "nope" in dt.failure_report(), "an unknown part exits 1 and names it (%s)" % [quits])
	dt.free()

	# CI runs each part as its own job, so a part missing from its matrix would never run there.
	var workflow := ProjectSettings.globalize_path("res://").path_join("../.github/workflows/tests.yml")
	var checks := ""
	for line in FileAccess.get_file_as_string(workflow).split("\n"):
		if line.strip_edges().begins_with("check: ["):
			checks = line.get_slice("[", 1).get_slice("]", 0)
	var listed := Array(checks.split(",")).map(func(c): return c.strip_edges())
	for part in Autotest.PARTS:
		t._check(part in listed, "CI's matrix runs the %s part (%s)" % [part, checks])
		# The same list holds these two for its other steps, so a part by that name would never run.
		t._check(part not in ["unit", "continue"], "no part is called %s, which CI uses for another step" % part)
	# The longest the drive to the bridge may take, at two seconds of the game to one of the clock,
	# and the rest of its part (70 s) have to fit the time CI gives a part.
	var given := FileAccess.get_file_as_string(workflow).get_slice("run: timeout ", 1).to_int()
	t._check(Autotest.DRIVE_MAX / 2 + 75 < given - 30, "the city part fits the %d s CI gives it" % given)
	# How far along its route the scripted driver is: that it gets on is what the drive is judged by.
	var driver := Autotest.DriveRoute.new()
	driver.route = PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 50)])
	t._check(is_equal_approx(driver.behind(Vector2(30, 4)), 30.0), "30 m along its first street")
	driver._i = 2
	t._check(is_equal_approx(driver.behind(Vector2(97, 20)), 120.0), "120 m along, round the corner")

	t._finished.append(GROUP)
