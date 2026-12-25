extends RefCounted
## Graffiti tags (scripts/graffiti.gd): the crew's fee by street width, spots on
## bare street-facing fronts clear of signs and gameplay, spaced and seeded by the
## run; spraying takes SPRAY_TIME, stops if you walk off or a cop comes, then pays,
## draws heat and leaves the tag; every spot tagged pays a bonus; tags are counted,
## saved, reset and shown, and the waypoint falls back to the nearest gate.

const GROUP := "graffiti"
const Graffiti := preload("res://scripts/graffiti.gd")
const Waypoint := preload("res://scripts/waypoint.gd")

static func run(t: SceneTree) -> void:
	var state: Node = t.root.get_node("GameState")
	var saved := [state.cash, state.heat, state.heat_scale, state.tags.duplicate()]

	# The fee: $40 on a narrow street up to $80 on an avenue, in steps of $5.
	t._check(Graffiti.pay_for(6.0) == Graffiti.PAY_MIN and Graffiti.pay_for(30.0) == Graffiti.PAY_MAX, "a tag pays $40 to $80")
	t._check(Graffiti.pay_for(12.0) > Graffiti.pay_for(9.5) and Graffiti.pay_for(12.0) % 5 == 0, "wider, busier streets pay more")
	t._check(Graffiti.HEAT > 0.0 and Graffiti.HEAT < 14.0, "a tag draws a little heat, less than a break-in")
	t._check(Graffiti.SPRAY_TIME >= 1.5 and Graffiti.SPRAY_TIME <= 3.0, "spraying takes about 2 s")
	t._check(Graffiti.style_for(Vector2(10, 20)) == Graffiti.style_for(Vector2(10.2, 19.9)), "a spot keeps its style")
	var styles := {}
	for i in 40:
		styles[Graffiti.style_for(Vector2(i * 17.0, i * 31.0))] = true
	t._check(styles.size() >= 3, "spots get a few different styles (%d)" % styles.size())
	for s in Graffiti.STYLES.size():
		var art := Graffiti.layout(s, 1234)
		t._check(art.segs.size() > 10 and art.segs.size() <= Graffiti.MAX_SEGS and art.radii.size() == art.segs.size(),
			"the %s style fits the shader (%d strokes)" % [Graffiti.STYLES[s].name, art.segs.size()])
		var fits := true
		for v: Vector4 in art.segs:
			if absf(v.x) > Graffiti.GATE_W * 0.5 or absf(v.z) > Graffiti.GATE_W * 0.5 or minf(v.y, v.w) < 0.0 \
					or maxf(v.y, v.w) > Graffiti.GATE_HI - Graffiti.GATE_LO:
				fits = false
		t._check(fits, "the %s tag stays on the gate" % Graffiti.STYLES[s].name)

	# Candidate fronts: a 60 m wall at z = 0 facing a road at z > 5; signs and gameplay
	# knock out the fronts next to them; a wall facing no road gets none.
	var on_road := func(p: Vector2, _m: float) -> bool: return p.y > 5.0 and p.y < 20.0
	var is_open := func(_p: Vector2) -> bool: return true
	var samples := [{"p": Vector2(30, 12), "w": 16.0}, {"p": Vector2(10, 12), "w": 16.0}, {"p": Vector2(50, 12), "w": 16.0}]
	var edge := [Vector2(0, 0), Vector2(60, 0), Vector2(0, 1)]
	var all := Graffiti.candidate_fronts([edge], on_road, is_open, samples, [])
	t._check(all.size() == 10, "every front along a street wall is a candidate (%d)" % all.size())
	var c0: Dictionary = all[0]
	t._check(c0.n == Vector2(0, 1) and is_equal_approx(c0.stand.y, Graffiti.STAND) and c0.w == 16.0, "a spot stands on the sidewalk in front of the gate")
	var clear := Graffiti.candidate_fronts([edge], on_road, is_open, samples, [Vector3(27, 0, Graffiti.SIGN_CLEAR), Vector3(45, 1, Graffiti.GAMEPLAY_CLEAR)])
	var near_sign := clear.any(func(c): return c.stand.distance_to(Vector2(27, 0)) < Graffiti.SIGN_CLEAR)
	var near_play := clear.any(func(c): return c.stand.distance_to(Vector2(45, 1)) < Graffiti.GAMEPLAY_CLEAR)
	t._check(clear.size() < all.size() and not near_sign and not near_play, "fronts by a sign or gameplay are left bare (%d left)" % clear.size())
	var back := Graffiti.candidate_fronts([[Vector2(0, 0), Vector2(60, 0), Vector2(0, -1)]], on_road, is_open, samples, [])
	t._check(back.is_empty(), "a wall facing no street gets no spots")

	# Choosing: spaced, inside the range, and the same for the same seed.
	var many := []
	for i in 80:
		var a := float(i) * 0.4
		many.append({"stand": Vector2(cos(a), sin(a)) * (30.0 + i * 2.0), "w": 12.0})
	var r1 := RandomNumberGenerator.new()
	r1.seed = 99
	var r2 := RandomNumberGenerator.new()
	r2.seed = 99
	var pick1 := Graffiti.choose(many, Vector2.ZERO, Graffiti.SPOTS, r1)
	var pick2 := Graffiti.choose(many, Vector2.ZERO, Graffiti.SPOTS, r2)
	t._check(pick1.size() >= 8 and pick1.size() <= 12, "8 to 12 spots are chosen (%d)" % pick1.size())
	t._check(pick1.map(func(c): return c.stand) == pick2.map(func(c): return c.stand), "the run's seed decides the spots")
	var spaced := true
	for c in pick1:
		var d: float = c.stand.length()
		if d < Graffiti.MIN_D or d > Graffiti.MAX_D:
			spaced = false
		for o in pick1:
			if o != c and o.stand.distance_to(c.stand) < Graffiti.SPACING:
				spaced = false
	t._check(spaced, "spots are spread out and within reach of the start")

	# One spot: spraying, walking off, a cop, finishing.
	var spot: Node3D = Graffiti.new()
	spot.pay = 60
	t.root.add_child(spot)
	spot.global_position = Vector3(500, 0, 500)
	spot.apply_saved()
	var spot2: Node3D = Graffiti.new()  # a second spot, so the first tag isn't the last
	spot2.pay = 40
	t.root.add_child(spot2)
	spot2.global_position = Vector3(560, 0, 500)
	spot2.apply_saved()
	var player := Node3D.new()
	t.root.add_child(player)
	player.global_position = spot.global_position + Vector3(0.5, 0, 0)
	state.cash = 0
	state.heat = 0.0
	state.heat_scale = 1.0
	state.tags.clear()
	t._check(not spot.tagged and spot.can.visible and spot._mat.get_shader_parameter("chalk") == 1.0, "an untagged spot shows chalk and a spray can")
	t._check(spot.prompt(player).ends_with("($60)"), "the prompt offers the tag and its pay (got '%s')" % spot.prompt(player))
	spot.use(player)
	spot._process(Graffiti.SPRAY_TIME * 0.5)
	t._check(spot.spraying() and not spot.tagged and state.cash == 0, "halfway through, nothing is paid yet")
	t._check(absf(spot._mat.get_shader_parameter("progress") - 0.5) < 0.01, "the tag sprays on as you go")
	player.global_position = spot.global_position + Vector3(Graffiti.REACH + 1.0, 0, 0)
	spot._process(0.1)
	t._check(not spot.spraying() and not spot.tagged and state.cash == 0 and spot._mat.get_shader_parameter("progress") == 0.0,
		"walking off stops the tag, unpaid")
	player.global_position = spot.global_position + Vector3(0.5, 0, 0)
	var cop := Node3D.new()
	cop.add_to_group("cops")
	t.root.add_child(cop)
	cop.global_position = spot.global_position + Vector3(Graffiti.COP_STOP - 2.0, 0, 0)
	spot.use(player)
	t._check(not spot.spraying() and spot.prompt(player).begins_with("Not with a cop"), "no tagging with a cop close by")
	cop.global_position = spot.global_position + Vector3(Graffiti.COP_STOP + 10.0, 0, 0)
	spot.use(player)
	spot._process(0.5)
	cop.global_position = spot.global_position + Vector3(Graffiti.COP_STOP - 2.0, 0, 0)
	spot._process(0.1)
	t._check(not spot.spraying() and not spot.tagged, "a cop closing in stops the spraying")
	cop.free()
	spot.use(player)
	for i in 40:
		spot._process(0.1)
	t._check(spot.tagged and state.cash == 60 and state.tags.size() == 1 and state.tagged_at(spot.spot_xz()), "a finished tag pays and is counted")
	t._check(is_equal_approx(state.heat, Graffiti.HEAT), "a tag with nobody around draws %.0f heat (%.1f)" % [Graffiti.HEAT, state.heat])
	t._check(spot._mat.get_shader_parameter("progress") == 1.0 and spot._mat.get_shader_parameter("chalk") == 0.0 and not spot.can.visible,
		"the tag stays up, and the chalk and can are gone")
	t._check(spot.prompt(player) == "", "a tagged gate can't be tagged again")
	# Every spot in the group tagged: the crew's bonus, once.
	var cash_before: int = state.cash
	spot2.finish()
	t._check(state.cash == cash_before + 40 + Graffiti.BONUS, "tagging every spot pays the $%d bonus" % Graffiti.BONUS)
	spot2.finish()
	t._check(state.cash == cash_before + 40 + Graffiti.BONUS, "and only once")
	# A spot built again over a saved tag comes back tagged.
	var again: Node3D = Graffiti.new()
	t.root.add_child(again)
	again.global_position = Vector3(500.3, 0, 499.8)
	again.apply_saved()
	t._check(again.tagged and not again.can.visible, "a saved tag is back on its gate")

	# The waypoint: tags come last, after everything else.
	t._check(Waypoint.choose("", 100, [{"id": "bodega", "owned": false, "price": 600, "register": 0}], false, true) == "tag", "with nothing more pressing, the waypoint points to a gate")
	t._check(Waypoint.choose("", 100, [{"id": "bodega", "owned": false, "price": 600, "register": 0}], true, true) == "car", "a car comes before a tag while money is short")
	t._check(Waypoint.choose("pager", 100, [{"id": "bodega", "owned": false, "price": 600, "register": 0}], false, true) == "fence", "goods come before a tag")
	spot2.tagged = false
	t._check(Waypoint.nearest_tag([spot, spot2, again], Vector3(500, 0, 500)) == spot2, "the arrow skips tagged gates")
	t._check(Waypoint.nearest_tag([spot, again], Vector3.ZERO) == null, "and has none when all are tagged")

	# Saved, reset and shown.
	var gs: Node = load("res://scripts/game_state.gd").new()
	var gs2: Node = load("res://scripts/game_state.gd").new()
	gs.tags.assign([Vector2(12.5, -40.25), Vector2(3, 4)])
	gs2.load_save(JSON.parse_string(JSON.stringify(gs.to_save())))
	t._check(gs2.tags.size() == 2 and gs2.tagged_at(Vector2(12.5, -40.25)) and not gs2.tagged_at(Vector2(50, 50)), "tags are saved")
	gs2.load_save({"tags": [[1, 2], "x", [1], ["a", 2], 5]})
	t._check(gs2.tags.size() == 1, "bad tag entries are skipped")
	gs2.load_save({"tags": "lots"})
	t._check(gs2.tags.is_empty(), "a bad tag list loads as none")
	gs2.tags.assign([Vector2.ONE])
	gs2.reset()
	t._check(gs2.tags.is_empty(), "a new run starts with no tags")
	gs.free()
	gs2.free()
	var results: CanvasLayer = load("res://scripts/results.gd").new()
	results._build()
	results.record = false
	t._check("Tags sprayed  2" in results.summary(), "the results screen shows tags sprayed")
	results.free()

	spot.free()
	spot2.free()
	again.free()
	player.free()
	state.cash = saved[0]
	state.heat = saved[1]
	state.heat_scale = saved[2]
	state.tags.assign(saved[3])
	t._finished.append(GROUP)
