extends RefCounted
## Task 18: street rep. Levels at 0 / 100 / 300 / 700, gains and losses by event,
## never below 0, one level-up signal per level, and a save round trip.

const GROUP := "rep"

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var Rep = load("res://scripts/catalog/rep.gd")
	var saved_rep: int = gs.rep

	t._check(Rep.LEVELS == [0, 100, 300, 700], "the thresholds are 0, 100, 300 and 700")
	t._check(Rep.level_for(0) == 0 and Rep.level_for(99) == 0, "under 100 is level 0")
	t._check(Rep.level_for(100) == 1 and Rep.level_for(299) == 1, "100 is level 1, 299 still is")
	t._check(Rep.level_for(300) == 2 and Rep.level_for(699) == 2, "300 is level 2")
	t._check(Rep.level_for(700) == 3 and Rep.level_for(5000) == 3, "700 is level 3, the top")
	for key in [&"job", &"zone_taken", &"push_defended", &"business", &"hustle", &"hydrant", &"spray_cap", &"bust", &"civilian"]:
		t._check(Rep.GAINS.has(key), "the %s event has a value" % key)
	t._check(Rep.GAINS[&"bust"] < 0 and Rep.GAINS[&"civilian"] < 0 and Rep.GAINS[&"hustle"] > 0, "losses are negative, hustles positive")

	var ups: Array[int] = []
	var catch := func(level: int) -> void: ups.append(level)
	gs.rep_level_up.connect(catch)
	gs.rep = 0
	gs.add_rep_for(&"bust")
	t._check(gs.rep == 0 and gs.rep_level() == 0, "a loss never takes rep below 0")
	gs.add_rep(-9999, "test")
	t._check(gs.rep == 0, "a huge loss stops at 0")
	gs.add_rep(99, "test")
	t._check(ups.is_empty(), "no level-up under 100")
	gs.add_rep(1, "test")
	t._check(ups == [1] and gs.rep_level() == 1, "reaching 100 fires level 1 once")
	gs.add_rep(10, "test")
	t._check(ups == [1], "more rep inside a level fires nothing")
	gs.add_rep(-5, "test")
	gs.add_rep(5, "test")
	t._check(ups == [1], "dipping and recovering inside a level does not fire again")
	gs.add_rep(1000, "test")
	t._check(ups == [1, 2, 3] and gs.rep_level() == 3, "one big gain fires every level it crosses, in order")
	gs.add_rep_for(&"job")
	t._check(ups == [1, 2, 3], "nothing past the top level")
	var before: int = gs.rep
	gs.add_rep_for(&"nope")
	t._check(gs.rep == before, "an unknown event changes nothing")
	gs.rep_level_up.disconnect(catch)

	gs.rep = 0
	gs.add_rep_for(&"hustle")
	t._check(gs.rep == Rep.GAINS[&"hustle"], "a hustle adds its value")
	t._check(Rep.readout(140) == "REP 1  140/300" and Rep.readout(700) == "REP 3  MAX", "the HUD readout shows progress, MAX at the top")

	# The save round trip keeps rep and its level.
	var Script = gs.get_script()
	var a: Node = Script.new()
	a.rep = 320
	var b: Node = Script.new()
	b.load_save(a.to_save())
	t._check(b.rep == 320 and b.rep_level() == 2, "rep and its level survive a save round trip")
	a.free()
	b.free()

	# The HUD follows rep through a load and a reset, and banners a level-up.
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	t.root.add_child(hud)
	t._check(hud.rep_label.text == Rep.readout(gs.rep), "the HUD readout starts at the current rep")
	var loaded: Node = Script.new()
	loaded.rep = 140
	var data: Dictionary = loaded.to_save()
	loaded.free()
	gs.load_save(data)
	t._check(gs.rep == 140 and hud.rep_label.text == "REP 1  140/300", "loading a save updates the HUD readout (%s)" % hud.rep_label.text)
	gs.rep_level_up.emit(2)
	t._check(hud.center_label.visible and hud.center_label.text == "REP LEVEL 2", "a level-up shows the REP LEVEL banner (%s)" % hud.center_label.text)
	gs.rep = 500
	gs.reset()
	t._check(gs.rep == 0 and hud.rep_label.text == "REP 0  0/100", "a reset puts the readout back to zero (%s)" % hud.rep_label.text)
	hud.queue_free()

	gs.rep = saved_rep
	t._finished.append(GROUP)
