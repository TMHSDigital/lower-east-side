extends RefCounted
## Gameplay feel (#67): analog stick speed, a wider view at a sprint, cash that counts
## to its new figure, a bust that takes the goods and never says "$0", and titles that
## hide behind buildings unless they're landmarks.

const GROUP := "feel_67"

static func run(t: SceneTree) -> void:
	var P = load("res://scripts/player.gd")
	t._check(P.sprint_fov(0.0, 4.5, 8.0) == P.FOV and P.sprint_fov(4.5, 4.5, 8.0) == P.FOV, "walking keeps the base field of view")
	t._check(is_equal_approx(P.sprint_fov(8.0, 4.5, 8.0), P.SPRINT_FOV), "a full sprint widens it")
	var H = load("res://scripts/hud.gd")
	t._check(H.bust_text(120) == "BUSTED\nThe cops took $120", "a bust says what the cops took")
	t._check(H.bust_text(0) == "BUSTED\nYou had no cash on you", "a bust with no cash doesn't say $0")

	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.cash, gs.heat, gs.busts, gs._bust_grace]
	var player: CharacterBody3D = P.new()
	t.root.add_child(player)
	player.carry("camcorder")
	gs._bust_grace = 0.0
	gs.bust()
	t._check(player.carrying == "", "a bust takes the goods in your hands")

	var hud: CanvasLayer = H.new()
	t.root.add_child(hud)
	gs.cash = 0
	hud._on_cash(0)
	hud._on_cash(300)
	hud._cash_tween.custom_step(1.0)
	t._check(hud.cash_label.text == "$300", "and lands on the new figure (%s)" % hud.cash_label.text)

	var I = load("res://scripts/card_table.gd")
	var table: Node3D = I.new()
	t.root.add_child(table)
	t._check(not table.label.no_depth_test, "an ordinary title hides behind buildings")
	table.free()
	var fence: Node3D = load("res://scripts/fence.gd").new()
	t.root.add_child(fence)
	t._check(fence.label.no_depth_test, "a landmark title shows through them")
	fence.free()
	hud.free()
	player.free()
	gs.cash = saved[0]
	gs.heat = saved[1]
	gs.busts = saved[2]
	gs._bust_grace = saved[3]
	t._finished.append(GROUP)
