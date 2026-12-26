extends RefCounted
## The cop arrest and its warning (#62, #73): a cop within reach of a Wanted player
## fills its catch timer and busts after CATCH_TIME; stepping away lets it drain; the
## HUD's cop alert shows the progress, and marks cops close by but out of view.

const GROUP := "cop_alert"

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.heat, gs.cash, gs.busts]
	var Cop = load("res://scripts/cop.gd")
	var cop: CharacterBody3D = Cop.new()
	t.root.add_child(cop)
	var target := Node3D.new()
	t.root.add_child(target)
	cop.target = target
	cop.global_position = Vector3(0, 0, 0)
	target.global_position = Vector3(1.0, 0, 0)  # inside CATCH_DIST
	gs._bust_grace = 0.0
	gs.heat = 60.0  # Wanted
	gs.cash = 400
	var busts_before: int = gs.busts
	var dt := 1.0 / 60.0
	var steps := int(Cop.CATCH_TIME * 0.5 / dt)
	for i in steps:
		cop._physics_process(dt)
		target.global_position = cop.global_position + Vector3(1.0, 0, 0)
	var half: float = cop.catch_progress()
	t._check(half > 0.4 and half < 0.6, "halfway through the catch time the arrest is half done (%.2f)" % half)
	t._check(gs.busts == busts_before, "no bust before the catch time is up")
	# Step out of reach: the timer drains instead of busting.
	target.global_position = cop.global_position + Vector3(6.0, 0, 0)
	for i in steps:
		cop._physics_process(dt)
		target.global_position = cop.global_position + Vector3(6.0, 0, 0)
	t._check(cop.catch_progress() < half, "out of reach, the arrest drains (%.2f)" % cop.catch_progress())
	# Stay in reach the whole time: busted, half the cash gone, heat reset.
	for i in int(Cop.CATCH_TIME * 2.0 / dt):
		target.global_position = cop.global_position + Vector3(1.0, 0, 0)
		cop._physics_process(dt)
		if gs.busts > busts_before:
			break
	t._check(gs.busts == busts_before + 1, "staying in reach of a cop while Wanted is a bust")
	t._check(gs.cash == 200 and gs.heat == 0.0, "a bust takes half the cash and clears the heat (%d, %.0f)" % [gs.cash, gs.heat])
	t._check(cop.catch_progress() == 0.0, "the catch timer restarts after a bust")
	# Calm: a cop next to you can't arrest.
	gs._bust_grace = 0.0
	gs.heat = 10.0
	for i in int(Cop.CATCH_TIME * 2.0 / dt):
		target.global_position = cop.global_position + Vector3(1.0, 0, 0)
		cop._physics_process(dt)
	t._check(gs.busts == busts_before + 1 and cop.catch_progress() == 0.0, "a calm player is never arrested")

	# The HUD alert reads the highest catch progress among the cops.
	var A = load("res://scripts/cop_alert.gd")
	var alert: Control = A.new()
	t.root.add_child(alert)
	cop.set_catch_fraction(0.75)
	alert.scan([cop], null, Vector3.ZERO)
	t._check(is_equal_approx(alert.catch_progress(), 0.75), "the alert shows the arrest's progress (%.2f)" % alert.catch_progress())
	# Edge markers: straight ahead goes to the top edge, behind to the bottom.
	var area := Vector2(1600, 900)
	var top: Vector2 = A.edge_point(area, 0.0)
	var bottom: Vector2 = A.edge_point(area, PI)
	var right: Vector2 = A.edge_point(area, PI / 2.0)
	t._check(is_equal_approx(top.x, 800.0) and top.y < 100.0, "a cop ahead is marked at the top edge (%s)" % top)
	t._check(is_equal_approx(bottom.x, 800.0) and bottom.y > 800.0, "a cop behind is marked at the bottom edge (%s)" % bottom)
	t._check(right.x > 1500.0 and is_equal_approx(right.y, 450.0), "a cop to the right is marked at the right edge (%s)" % right)
	# None lies on the HUD: from every side, with the boxes of a real one.
	var figures := [Rect2(1140, 0, 460, 190), Rect2(1330, 800, 250, 60), Rect2(16, 700, 184, 184), Rect2(600, 780, 400, 90)]
	var over := 0
	for k in 360:
		var q: Vector2 = A.clear_of(A.edge_point(area, TAU * k / 360.0), area, figures)
		if figures.any(func(b): return b.grow(28.0).has_point(q)) or q.distance_to(area * 0.5) < 150.0:
			over += 1
	t._check(over == 0, "no marker lies on the HUD's figures or on the player (%d of 360)" % over)
	t._check(A.clear_of(right, area, figures) == right, "and one with nothing under it stays at the edge")
	# A cop behind the camera gets a marker; one too far away doesn't.
	var cam := Camera3D.new()
	t.root.add_child(cam)
	cam.global_position = Vector3(0, 2, 0)  # looking down -Z
	cop.global_position = Vector3(0, 0, 10)  # behind
	alert.scan([cop], cam, Vector3(0, 0, 0))
	t._check(alert.marker_count() == 1, "a cop close behind you gets an edge marker")
	cop.global_position = Vector3(0, 0, 80)
	alert.scan([cop], cam, Vector3(0, 0, 0))
	t._check(alert.marker_count() == 0, "a cop far away gets none")
	cam.free()
	alert.free()
	target.free()
	cop.free()
	gs.heat = saved[0]
	gs.cash = saved[1]
	gs.busts = saved[2]
	t._finished.append(GROUP)
