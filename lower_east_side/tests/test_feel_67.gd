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
	var spots: Node3D = load("res://scripts/fence.gd").new()
	t.root.add_child(spots)
	await _behind_a_wall(t, table.label, spots.label)
	table.free()
	spots.free()
	var fence: Node3D = load("res://scripts/fence.gd").new()
	t.root.add_child(fence)
	t._check(fence.label.no_depth_test and fence.label.fixed_size, "a landmark title is drawn over everything")
	fence.free()
	hud.free()
	player.free()
	gs.cash = saved[0]
	gs.heat = saved[1]
	gs.busts = saved[2]
	gs._bust_grace = saved[3]
	t._finished.append(GROUP)

## An ordinary title is hidden whole by a building before it, but never cut by the wall beside it (it
## turns to the camera, so half of it would be inside) and not hidden by a car. A landmark always shows.
static func _behind_a_wall(t: SceneTree, plain: Label3D, landmark: Label3D) -> void:
	var cam := Camera3D.new()
	t.root.add_child(cam)
	cam.position = Vector3(9500, 2, 10)
	for l in [plain, landmark]:
		l.global_position = Vector3(9500, 2, 0)
	var Titles := load("res://scripts/ui/titles.gd")
	var found := []
	for c in [[Vector3(9500.4, 2, 5), Vector3(0.2, 6, 20), true], [Vector3(9500, 2, 5), Vector3(8, 6, 0.2), true], [Vector3(9500, 2, 5), Vector3(8, 6, 0.2), false]]:
		var body: PhysicsBody3D = StaticBody3D.new() if c[2] else CharacterBody3D.new()
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = c[1]
		body.add_child(shape)
		t.root.add_child(body)
		body.global_position = c[0]
		for i in 2:
			await t.physics_frame
		found.append([Titles.behind_wall(cam, plain), Titles.behind_wall(cam, landmark)])
		body.free()
	t._check(plain.no_depth_test, "a wall beside a title doesn't cut its words off")
	t._check(found == [[false, false], [true, false], [false, false]], "a title is hidden by a building before it, not by a wall beside it or a car, and a landmark never (%s)" % [found])
	cam.free()
