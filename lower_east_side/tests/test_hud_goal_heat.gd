extends RefCounted
## The HUD keeps the goal in view (#68) and reads the heat at a glance (#69): a goal line
## with the cash and the business part in words; heat level ticks, a colour per level,
## "(cooling)" once heat fades, and a toast when a chase ends.

const GROUP := "hud_goal_heat"

static func run(t: SceneTree) -> void:
	var H = load("res://scripts/hud.gd")
	t._check(H.goal_text(410, 0, 2000) == "GOAL  $410 / $2,000  +  OWN A BUSINESS", "goal line with no business: %s" % H.goal_text(410, 0, 2000))
	t._check(H.goal_text(1250, 1, 2000) == "GOAL  $1,250 / $2,000  +  BUSINESS OWNED", "goal line once a business is owned")
	t._check(H._commas(1234567) == "1,234,567" and H._commas(0) == "0", "money gets thousands separators")
	t._check(H.heat_text(2, true) == "Wanted: cops on foot  (cooling)", "a fading Wanted says it's cooling")
	t._check(H.heat_text(0, true) == "Calm", "Calm never says cooling")
	# Every level's label, cooling, fits its box (it used to run off the screen edge).
	var font: Font = load("res://scripts/art.gd").font()
	var widest := 0.0
	for lvl in H.HEAT_NAMES.size():
		widest = maxf(widest, font.get_string_size(H.heat_text(lvl, true), HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x)
	t._check(widest <= H.HEAT_LABEL_W, "the longest heat label fits its %d px box (%.0f px)" % [H.HEAT_LABEL_W, widest])

	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.heat, gs.cash, gs.goal_done, gs._since_crime]
	gs.heat = 0.0
	gs.goal_done = false
	var hud: CanvasLayer = H.new()
	t.root.add_child(hud)
	hud._process(0.0)
	t._check(hud.goal_label.visible and hud.goal_label.offset_top == 128.0, "the goal line sits right under the heat")
	t._check(hud.heat_bar.get_child_count() >= 3, "the heat bar has marks where each level starts")
	t._check(hud.heat_label.offset_right <= 0.0 and hud.heat_label.grow_horizontal == Control.GROW_DIRECTION_BEGIN,
		"the heat label ends at the screen edge and grows leftward")
	gs.heat = 60.0
	gs._since_crime = 0.0
	hud._on_heat(60.0)
	t._check(hud._heat_fill.bg_color == H.HEAT_COLORS[2] and not hud.heat_label.text.ends_with("(cooling)"), "Wanted right after a crime: red, not cooling")
	gs._since_crime = 30.0
	gs.heat = 40.0
	var toasts_before: int = hud.toast_box.get_child_count()
	hud._on_heat(40.0)
	t._check(hud.toast_box.get_child_count() == toasts_before + 1 and hud.toast_box.get_child(-1).text.begins_with("You lost them"),
		"dropping out of Wanted says you lost them")
	t._check(hud.heat_label.text == "Noticed  (cooling)", "and the label says the heat is cooling (%s)" % hud.heat_label.text)
	gs.goal_done = true
	hud._process(0.0)
	t._check(not hud.goal_label.visible, "the goal line goes once the goal is reached")
	hud.free()
	gs.heat = saved[0]
	gs.cash = saved[1]
	gs.goal_done = saved[2]
	gs._since_crime = saved[3]
	t._finished.append(GROUP)
