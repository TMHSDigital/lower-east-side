extends RefCounted
## The opening (ui/first_steps.gd, ui/credits.gd, ui/title_screen.gd) and the arrow's odd jobs
## (waypoint.gd): one short line at a time that goes when it is done, credits for everything that
## asks for them, and never the same errand twice running while there is another.

const GROUP := "opening"
const FirstSteps := preload("res://scripts/ui/first_steps.gd")
const Credits := preload("res://scripts/ui/credits.gd")
const Waypoint := preload("res://scripts/waypoint.gd")
const Controls := preload("res://scripts/controls.gd")
const Settings := preload("res://scripts/settings.gd")

static func run(t: SceneTree) -> void:
	for pad in [false, true]:
		var was: bool = Controls.using_pad
		Controls.using_pad = pad
		var n := 0
		while FirstSteps.line(n) != "":
			t._check(FirstSteps.line(n).length() < 75, "step %d is one short line (%s)" % [n, FirstSteps.line(n)])
			t._check(not pad or not ("WASD" in FirstSteps.line(n) or "mouse" in FirstSteps.line(n)), "and speaks of the pad when that is in use")
			n += 1
		t._check(n == 5, "five steps (%d)" % n)
		Controls.using_pad = was
	var all := ""
	for e in Credits.ENTRIES:
		all += e[1] + "\n"
	for need in ["OpenStreetMap contributors", "openstreetmap.org/copyright", "Open Database License", "Copyright (c) 2020 Microsoft", "MIT License",
			"Daniel Zhabotinsky", "CC BY 4.0", "Changed for this game", "SIL Open Font License",
			"flaviomartil", "Apache License 2.0", "Godot Engine contributors", "All rights reserved"]:
		t._check(need in all, "the credits page has '%s'" % need)
	t._check(FileAccess.get_file_as_string("res://LICENSE-APACHE-2.0.txt").contains("Version 2.0, January 2004"), "the Apache License lies in the project")
	t._check(not "GDQuest" in all, "and nobody whose work isn't in the game any more")

	(load("res://scripts/player.gd") as GDScript).add_gamepad_bindings()
	var a := InputEventJoypadButton.new()
	a.button_index = JOY_BUTTON_A
	a.pressed = true
	t._check(InputMap.event_is_action(a, "ui_accept"), "A on a controller presses a menu's button")

	var none := [{"id": "bodega", "owned": false, "price": 600, "register": 0}]
	var got := []
	var last := ""
	for i in 6:
		last = Waypoint.choose("", 100, none, true, true, true, last)
		got.append(last)
	var twice := false
	for i in range(1, got.size()):
		twice = twice or got[i] == got[i - 1]
	t._check(got[0] == "car" and not twice, "short of money the arrow starts with a car and never sends you to the same thing twice running (%s)" % [got])
	t._check(Waypoint.choose("", 100, none, true, false, false, "car") == "car", "unless there is nothing else")
	t._check(Waypoint.choose("cassette player", 100, none, true, true, true, "car") == "fence" and Waypoint.choose("", 700, none, true, true, true, "car") == "bodega", "goods in hand and money enough still come first")

	Settings.picture(true)
	t._check(t.root.scaling_3d_scale < 0.9 and t.root.msaa_3d == Viewport.MSAA_2X, "low graphics draws a coarser picture")
	Settings.picture(false)
	t._check(t.root.scaling_3d_scale == 1.0 and t.root.msaa_3d == ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d"), "and the full one comes back")
	t._finished.append(GROUP)
