extends RefCounted
## Polish pass: package run times by the walk, not the straight line; debug runs
## that don't pause on focus loss; and the visual fixes below.

const GROUP := "polish"

static func run(t: SceneTree) -> void:
	_debug_runs_keep_focus(t)
	_courier_walk(t)
	await _smooth_camera(t)
	_lamp_lights_fade(t)
	_small_window_hud(t)
	t._finished.append(GROUP)

static func _small_window_hud(t: SceneTree) -> void:
	# The first steps' line sits under the waypoint arrow, and gives way to a milestone's banner.
	var Hud = load("res://scripts/hud.gd")
	var Waypoint = load("res://scripts/waypoint.gd")
	t._check(Hud.STEP_TOP >= Waypoint.TOP + 50.0, "the first steps' line sits below the waypoint arrow and its words")
	var hud: CanvasLayer = Hud.new()
	t.root.add_child(hud)
	hud.show_step("WASD to walk")
	t._check(hud.step_label.visible and hud.step_label.text == "WASD to walk", "a step shows as one line")
	hud.show_milestone("first_business")
	hud.show_step("WASD to walk")
	t._check(not hud.step_label.visible, "but not over a milestone's banner")
	hud.free()

static func _lamp_lights_fade(t: SceneTree) -> void:
	# The real lights at the lamps nearest the player fade between lamps, never jump.
	var SL = load("res://scripts/street_lights.gd")
	var a := Vector3(0, 5, 0)
	var b := Vector3(20, 5, 0)
	var c := Vector3(40, 5, 0)
	t._check(SL.reassign([a, b, null], [1.0, 1.0, 0.0], [a, c]) == [a, b, c],
		"a light at a lamp no longer wanted stays while it fades; a free light takes the new lamp")
	t._check(SL.reassign([a, b], [1.0, 0.0], [a, c]) == [a, c], "once faded out, the light moves to the new lamp")
	t._check(SL.reassign([b, a], [1.0, 1.0], [a, b]) == [b, a], "lights already at wanted lamps don't swap")

	var was: float = SL.lit
	SL.glow(1.0)
	var lamps: Node3D = SL.new()
	t.root.add_child(lamps)
	var spots := []
	for i in 30:
		spots.append({"p": Vector2(i * 15.0, 0), "to_road": Vector2(0, 1)})
	var who := Node3D.new()
	t.root.add_child(who)
	lamps.player = who
	lamps.build(spots)
	var jumped_lit := 0
	var full_at_once := 0
	for step in 120:  # walk 6 m a step at 10 steps a second: the nearest lamps keep changing
		who.global_position = Vector3(step * 3.0, 0, 0)
		var before := []
		for l in lamps._lights:
			before.append([l.global_position, l.light_energy if l.visible else 0.0])
		lamps._retarget = 0.0
		lamps._update(false, 0.1)
		for i in lamps._lights.size():
			var l: OmniLight3D = lamps._lights[i]
			if l.visible and l.global_position != before[i][0]:
				if before[i][1] > 0.001:
					jumped_lit += 1
				if l.light_energy > SL.LIGHT_ENERGY * 0.5:
					full_at_once += 1
	t._check(jumped_lit == 0, "no real lamp light moves while it is still lit (%d did)" % jumped_lit)
	t._check(full_at_once == 0, "a light at a new lamp fades in, not on at once (%d popped)" % full_at_once)
	for i in 10:
		lamps._update(false, 0.1)
	var lit_now: Array = lamps._lights.filter(func(l): return l.visible and l.light_energy > SL.LIGHT_ENERGY * 0.99)
	t._check(lit_now.size() == SL.REAL_LIGHTS, "standing still, the %d nearest lamps come up to full (%d)" % [SL.REAL_LIGHTS, lit_now.size()])
	lamps.free()
	who.free()
	SL.glow(was)

static func _smooth_camera(t: SceneTree) -> void:
	# The body moves in physics steps; the drawn body and the camera go between them.
	var player: CharacterBody3D = load("res://scripts/player.gd").new()
	t.root.add_child(player)
	player.global_position = Vector3.ZERO
	await t.process_frame
	player.set_physics_process(false)
	player._tick_from = Vector3.ZERO  # as if one physics step had moved it 1 m
	player._tick_to = Vector3(1, 0, 0)
	player.global_position = Vector3(1, 0, 0)
	var half: Vector3 = player.drawn_position(0.5)
	t._check(half.is_equal_approx(Vector3(0.5, 0, 0)), "halfway between physics steps, the body is drawn halfway (%s)" % half)
	player._place_camera(0.0, half)
	var cam_half: Vector3 = player._cam.global_position
	var body_half: Vector3 = player._visual.global_position
	player._place_camera(0.0, player.drawn_position(1.0))
	var cam_step: float = player._cam.global_position.x - cam_half.x
	t._check(is_equal_approx(cam_step, 0.5) and is_equal_approx(body_half.x, 0.5) and is_equal_approx(player._visual.global_position.x, 1.0),
		"the camera and the drawn body move together between steps (camera %.2f m, body at %.2f then %.2f)" % [cam_step, body_half.x, player._visual.global_position.x])
	player.global_position = Vector3(50, 0, 0)  # a respawn or a pose, from outside the physics step
	t._check(player.drawn_position(0.3).is_equal_approx(Vector3(50, 0, 0)), "a move from outside shows at once, not slid to")
	player._tick_to = Vector3(1, 0, 0)
	player.global_position = Vector3(1.1, 0, 0)
	player._end_tick()
	t._check(player._tick_from.is_equal_approx(Vector3(1, 0, 0)), "a physics step's move is drawn between its two ends")
	player.global_position = Vector3(40, 0, 0)
	player._end_tick()
	t._check(player._tick_from.is_equal_approx(Vector3(40, 0, 0)), "a jump of more than %d m in one step (a respawn) is not slid across" % player.TELEPORT)
	player.free()

static func _debug_runs_keep_focus(t: SceneTree) -> void:
	var PauseMenu = load("res://scripts/pause_menu.gd")
	t._check(PauseMenu.pauses_on_focus_loss(false, {}), "a windowed game pauses when it loses focus")
	t._check(not PauseMenu.pauses_on_focus_loss(false, {"--screenshot": "x.png", "--pose": "lamp"}),
		"a screenshot run keeps going when another window takes focus")
	t._check(not PauseMenu.pauses_on_focus_loss(true, {}), "a headless run never pauses on focus loss")

static func _courier_walk(t: SceneTree) -> void:
	var Courier = load("res://scripts/courier.gd")
	# An L of streets: the drop-off is 141 m away as the crow flies, 200 m on foot.
	var l_shape := [[Vector2(0, 0), Vector2(100, 0), 5.0], [Vector2(100, 0), Vector2(100, 100), 5.0]]
	var g: Dictionary = Courier.street_graph(l_shape)
	var walk: float = Courier.walk_length(Vector2(0, 0), Vector2(100, 100), g)
	t._check(is_equal_approx(walk, 200.0), "a run round the corner is timed by the 200 m walk (%.1f m)" % walk)
	t._check(Courier.time_for(walk) >= walk / 8.0 + 10.0, "a sprint along the walk makes it with 10 s to spare")
	t._check(Courier.pay_for(walk) > Courier.pay_for(Vector2(100, 100).length()), "the longer walk pays more")
	t._check(is_equal_approx(Courier.walk_length(Vector2(0, 0), Vector2(60, 0), g), 60.0), "a run down one street is the straight line")
	t._check(is_equal_approx(Courier.walk_length(Vector2(0, 0), Vector2(30, 40), {}), 50.0), "with no streets known, the straight line")

	# A long chain of uneven segments: every metre counts, none is dropped by rounding.
	var chain := []
	var total := 0.0
	var p := Vector2.ZERO
	for i in 60:
		var q := p + Vector2(7.31 + i * 0.173, 0.0).rotated(0.9 if i % 2 else -0.9)
		chain.append([p, q, 5.0])
		total += p.distance_to(q)
		p = q
	var along: float = Courier.walk_length(Vector2.ZERO, p, Courier.street_graph(chain))
	t._check(absf(along - total) < 0.01, "a 60-segment walk adds up exactly (%.2f of %.2f m)" % [along, total])

	# A building standing on a street closes it to the walk.
	var building := Rect2(40, -10, 20, 20)
	var is_open := func(pt: Vector2) -> bool: return not building.has_point(pt)
	var grid := [[Vector2(0, 0), Vector2(100, 0), 5.0],  # through the building
		[Vector2(0, 0), Vector2(0, 50), 5.0], [Vector2(0, 50), Vector2(100, 50), 5.0], [Vector2(100, 50), Vector2(100, 0), 5.0]]
	var open_segs: Array = Courier.walkable_segs(grid, is_open)
	t._check(open_segs.size() == 3, "the street under the building is left out (%d of 4 kept)" % open_segs.size())
	var round_walk: float = Courier.walk_length(Vector2(0, 0), Vector2(100, 0), Courier.street_graph(open_segs, is_open))
	t._check(is_equal_approx(round_walk, 200.0), "the walk goes round the building (%.1f m)" % round_walk)
	var post := func(pt: Vector2) -> bool: return pt.distance_to(Vector2(51, 0)) > 0.5
	t._check(Courier.walkable_segs(grid.slice(0, 1), post).size() == 1, "one post on a street doesn't close it")

	# A drop-off behind a building steps out to its own street, not the nearer one through the wall.
	# The drop-off at y 12 is 12 m from the street at y 0, but a building stands in between;
	# its own street is the one at y 40.
	var wall := Rect2(-50, 2, 100, 8)
	var wall_open := func(pt: Vector2) -> bool: return not wall.has_point(pt)
	var streets := [[Vector2(-60, 0), Vector2(60, 0), 4.0], [Vector2(-60, 40), Vector2(60, 40), 4.0],
		[Vector2(-60, 0), Vector2(-60, 40), 4.0], [Vector2(60, 0), Vector2(60, 40), 4.0]]
	var behind: float = Courier.walk_length(Vector2(0, -2), Vector2(0, 12), Courier.street_graph(streets, wall_open))
	t._check(is_equal_approx(behind, 190.0), "a drop-off behind a building is walked round to (%.1f m, 14 m straight)" % behind)
