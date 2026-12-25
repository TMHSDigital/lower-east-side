extends RefCounted
## Open hydrants: which days are hot, when Curtis Boone opens one and when it is shut, what a
## wrench and a spray cap do, cars that slow for the water and come out clean, and getting wet.

const GROUP := "hydrants"
const Hydrants := preload("res://scripts/world/hydrants.gd")
const Spray := preload("res://scripts/world/spray.gd")
const Street := preload("res://scripts/world/regulars.gd")
const Catalog := preload("res://scripts/catalog/regulars.gd")
const Weather := preload("res://scripts/weather.gd")
const Regular := preload("res://scripts/regular.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")
const Cars := preload("res://scripts/cars.gd")
const Rules := preload("res://scripts/catalog/rep.gd")
const DAY := 480.0

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.heat, gs.heat_scale, gs.rep, gs.elapsed, gs.wrench, gs.spray_cap, gs.on_title]
	_days(t)
	_water(t)
	await _running(t, gs)
	await _by_key(t, gs)
	await _cars(t)
	_saved(t, gs)
	for k in ["heat", "heat_scale", "rep", "elapsed", "wrench", "spray_cap", "on_title"]:
		gs.set(k, saved.pop_front())
	Spray.now = {}
	t._finished.append(GROUP)

static func _days(t: SceneTree) -> void:
	t._check(not Weather.hot_day(0, 5) and Weather.hot_day(1, 5), "the first day is mild, the second hot")
	var hot := 0
	for k in range(2, 402):
		hot += int(Weather.hot_day(k, 5))
	t._check(hot > 110 and hot < 210, "after that about two days in five (%d of 400)" % hot)
	t._check(Weather.heat_at(DAY + 170.0, 5) == 1.0 and Weather.heat_at(DAY + 20.0, 5) == 0.0 and Weather.heat_at(DAY + 330.0, 5) == 0.0, "hot from ten in the morning until dark")
	t._check(Weather.heat_at(170.0, 5) == 0.0, "and not on a mild day")

static func _water(t: SceneTree) -> void:
	Spray.now = {}
	t._check(Spray.limit(Vector2.ZERO, Vector2.RIGHT) == INF and Spray.reach(Vector2(0, 2)) == 0.0, "no water, nobody slows and nobody gets wet")
	Spray.now = {"at": Vector2.ZERO, "out": Vector2(0, 1), "capped": false}
	t._check(Spray.limit(Vector2(-60, 5), Vector2.RIGHT) == INF, "far off a car drives as ever")
	t._check(is_equal_approx(Spray.limit(Vector2(-3, 5), Vector2.RIGHT), Spray.SLOW) and Spray.limit(Vector2(-15, 5), Vector2.RIGHT) > Spray.SLOW, "it slows on the way there, and goes through at a crawl")
	t._check(Spray.limit(Vector2(8, 5), Vector2.RIGHT) == INF and Spray.limit(Vector2(8, 5), Vector2.LEFT) < INF, "once past, it goes on")
	t._check(Spray.limit(Vector2(0, 12), Vector2.DOWN) == INF, "a car on the street across has nothing to do with it")
	t._check(Spray.reach(Vector2(0, 4)) == 1.0 and Spray.reach(Vector2(2, 4)) == 0.0 and Spray.reach(Vector2(0, -1)) == 0.0, "the hard water is one arc, out over the street")
	Spray.now.capped = true
	t._check(Spray.reach(Vector2(1.5, 2.5)) == 1.0 and Spray.reach(Vector2(0, 6)) == 0.0, "with a cap it is wide and short")
	Spray.now = {}

static func _running(t: SceneTree, gs: Node) -> void:
	gs.on_title = false
	gs.elapsed = DAY + 120.0
	gs.heat = 0.0
	gs.heat_scale = 1.0
	gs.rep = 50
	gs.wrench = false
	gs.spray_cap = false
	var p: Node3D = load("res://scripts/player.gd").new()
	t.root.add_child(p)
	p.set_physics_process(false)
	p.set_process(false)
	var street := Street.new()
	t.root.add_child(street)
	street.set_process(false)
	street.player = p
	for def in Catalog.WATERS:
		var g := Street.frame(def)
		g.node = Node3D.new()
		street.add_child(g.node)
		street.groups.append(g)
	t._check(street.groups.all(func(g): return not g.on), "nobody stands round a shut hydrant")
	var h := Hydrants.new()
	t.root.add_child(h)
	h.setup(p, street, func(_p): return "Ludlow Street")
	h.set_process(false)
	var s: Dictionary = h.spots[1]
	p.global_position = Vector3(s.p.x, 0, s.p.y) + Vector3(20, 0, 0)

	h.day_step(12.0, 0.0, 0.0)
	t._check(not h.running(), "a mild day needs no hydrant")
	h.day_step(9.0, 1.0, 0.0)
	t._check(not h.running(), "nor does a hot morning yet")
	h.day_step(12.0, 1.0, 0.0)
	t._check(h.is_at(s.p) and not h.capped() and street.groups[1].on and not street.groups[0].on, "at noon Curtis opens the nearer of his two, and people come out")
	t._check(gs.heat == 0.0 and gs.rep == 50, "that is his doing, not the player's")

	# Rain, and out again after it.
	h.day_step(13.0, 1.0, 0.8)
	t._check(not h.running() and not street.groups[1].on, "rain shuts it")
	h.day_step(13.5, 1.0, 0.0)
	t._check(h.running(), "after the rain it runs again")
	h._left = 0.0
	h.day_step(14.0, 1.0, 0.0)
	h.day_step(14.1, 1.0, 0.0)
	t._check(not h.running(), "without a cap the city shuts it, and that is that for the day")

	# The player's turn.
	var tap = h.tap
	tap.spot = h.spots[0]
	h.hot = true
	t._check(tap.does() == "" and tap.prompt(p).contains("Curtis Boone"), "without a wrench it stays shut, and it says who has one")
	var curtis := Regular.new()
	curtis.setup(street.groups[1], Catalog.WATERS[1].people[0], 1.79)
	street.add_child(curtis)
	street.groups[1].people[curtis.who] = curtis
	h.greet(curtis)
	t._check(gs.wrench and not gs.spray_cap, "he hands over his spare")
	tap.use(p)
	t._check(h.is_at(h.spots[0].p) and is_equal_approx(gs.heat, Hydrants.HEAT) and gs.rep == 50 + Rules.GAINS[&"hydrant"], "opening it: a little heat, a little rep")
	tap.spot = h.spots[1]
	t._check(tap.does() == "" and tap.prompt(p).contains("one at a time"), "only one runs at a time")
	h.greet(curtis)
	t._check(gs.spray_cap, "the next time he has a spray cap")
	tap.spot = h.spots[0]
	t._check(tap.does() == "cap", "which goes on the open one")
	tap.use(p)
	t._check(h.capped() and not gs.spray_cap and gs.rep == 50 + Rules.GAINS[&"hydrant"] + Rules.GAINS[&"spray_cap"], "that makes it legal, and the block likes it")
	h._process(Hydrants.CITY * 2.0)
	h.day_step(18.0, 1.0, 0.0)
	t._check(h.running(), "with a cap nobody shuts it by day")
	h.day_step(21.2, 0.0, 0.0)
	t._check(not h.running(), "in the evening it is shut")
	var rep: int = gs.rep
	h.open(h.spots[0], true)
	t._check(gs.rep == rep, "the block thanks once a day")

	# Wet.
	var o: Vector2 = h.spots[0].out
	p.global_position = Vector3(h.spots[0].p.x + o.x * 3.0, 0, h.spots[0].p.y + o.y * 3.0)
	for i in 30:
		h._wet_step(1.0 / 60.0)
	t._check(h.wet == 1.0 and p._shove.length() > 1.0 and h.tags().has("wet"), "in the hard water you are soaked and pushed along")
	p.global_position += Vector3(0, 0, 40)
	for i in 60 * 40:
		h._wet_step(1.0 / 60.0)
	t._check(h.wet > 0.3 and h.wet < 0.6, "wet for a while (%.2f after 40 s)" % h.wet)
	for i in 60 * 40:
		h._wet_step(1.0 / 60.0)
	t._check(h.wet == 0.0, "and then dry")
	h.shut()
	t._check(Spray.now.is_empty(), "shut is shut")
	for n in [h, street, p]:
		n.queue_free()
	await t.process_frame

## A car in traffic drives through one.
static func _cars(t: SceneTree) -> void:
	var c := TrafficCar.new()
	t.root.add_child(c)
	c.set_physics_process(false)
	c.start(PackedVector2Array([Vector2(8300, 0), Vector2(8500, 0)]), 5.0, 0, 1)
	Spray.now = {"at": Vector2(8400, 5.4), "out": Vector2(0, -1), "capped": false}
	var there := INF
	var before := 0.0
	var secs := 0.0
	while c.global_position.x < 8420.0 and secs < 60.0:
		c._physics_process(1.0 / 60.0)
		secs += 1.0 / 60.0
		var x: float = c.global_position.x
		if x > 8340.0 and x < 8360.0:
			before = maxf(before, c._speed)
		if absf(x - 8400.0) < 1.0:
			there = c._speed
			if Spray.washes(Vector2(x, c.global_position.z)):
				Cars.wash(c)
	t._check(before > 7.0 and there < Spray.SLOW + 0.3 and secs < 40.0, "traffic comes at %.1f m/s, goes through at %.1f and drives on" % [before, there])
	var dirt := []
	for mi: MeshInstance3D in c.find_children("*", "MeshInstance3D", true, false):
		for i in (mi.mesh.get_surface_count() if mi.mesh else 0):
			var m = mi.get_active_material(i)
			if m is ShaderMaterial and m.shader.resource_path.ends_with("car_paint.gdshader"):
				dirt.append(m.get_shader_parameter("dirt"))
	t._check(not dirt.is_empty() and dirt.all(func(d): return d != null and d < 0.1), "and comes out clean (%s)" % [dirt])
	Spray.now = {}
	c.queue_free()
	await t.process_frame

## E as the player presses it, tap after tap, wherever one stands with Curtis Boone.
static func _by_key(t: SceneTree, gs: Node) -> void:
	gs.on_title = false
	var def: Dictionary = Catalog.WATERS[0].duplicate(true)
	def.at = Vector2(8700, 0)
	def.n = Vector2(0, 1)
	var p: Node3D = load("res://scripts/player.gd").new()
	t.root.add_child(p)
	p.set_physics_process(false)
	p.set_process(false)
	var street := Street.new()
	t.root.add_child(street)
	street.set_process(false)
	street.player = p
	var g := Street.frame(def)
	g.node = Node3D.new()
	g.node.transform = Transform3D(g.basis, g.origin)
	street.add_child(g.node)
	street.groups = [g]
	var h := Hydrants.new()
	t.root.add_child(h)
	h.setup(p, street, func(_p): return "Ludlow Street")
	h.set_process(false)
	var curtis: Node3D = street._put_out(g, def.people[0])
	var tap := func() -> void:
		for down in [true, false]:
			var e := InputEventAction.new()
			e.action = "interact"
			e.pressed = down
			p._unhandled_input(e)
	var from: Vector3 = g.origin + Vector3(def.people[0].x, 0, def.people[0].z)
	var water: Vector3 = Vector3(h.spots[0].p.x, 0, h.spots[0].p.y)
	var places := {"on his wall side": from + Vector3(0.7, 0, -0.9), "at his shoulder": from + Vector3(1.1, 0, 0), "between him and the hydrant": (from + water) * 0.5 + Vector3(0, 0, -0.7),
		"right at the hydrant": water + Vector3(0, 0, -0.6), "on its far side": water + Vector3(-1.0, 0, -0.4)}
	for where in places:
		gs.wrench = false
		gs.spray_cap = false
		gs.heat = 0.0
		gs.elapsed = DAY + 120.0
		h._heated = {}
		h.open(h.spots[0], false)
		h.hot = true
		p.global_position = places[where]
		h._reach()
		for i in 4:
			await t.physics_frame
		tap.call()
		t._check(gs.wrench and not gs.spray_cap and h.running(), "%s: the first E gets the wrench" % where)
		tap.call()
		t._check(gs.spray_cap and h.running() and not h.capped(), "%s: the second, while he still speaks, the cap" % where)
		tap.call()
		t._check(h.capped() and not gs.spray_cap, "%s: the third fits it" % where)
		for i in 10:
			tap.call()
		t._check(h.running() and h.capped() and gs.heat == 0.0, "%s: and ten more do no harm" % where)
	# Without a cap to give or to fit, taps don't shut it either; a held key does.
	p.global_position = water + Vector3(-0.6, 0, -0.3)
	for i in 4:
		await t.physics_frame
	t._check(p.nearest_interactable() == h.tap and h.tap.prompt(p).begins_with("Hold "), "at the hydrant itself: %s" % h.tap.prompt(p))
	tap.call()
	t._check(h.running(), "a tap doesn't shut it")
	p.use_press(h.tap)
	p.use_tick(p.HOLD_TO_USE)
	p.use_release()
	t._check(not h.running(), "holding the key does")

	# Open and shut, again and again.
	gs.spray_cap = true
	gs.heat = 0.0
	for i in 5:
		h.open(h.spots[0], true)
		h.shut()
	t._check(is_equal_approx(gs.heat, Hydrants.HEAT), "opening the same one five times is one heat, not five (%.0f)" % gs.heat)
	gs.elapsed += Hydrants.HEAT_AGAIN
	h.open(h.spots[0], true)
	t._check(is_equal_approx(gs.heat, Hydrants.HEAT * 2.0), "half a day later it counts again")
	curtis.scare(curtis.global_position + Vector3(3, 0, 0))
	gs.spray_cap = false
	t._check(p._nearby.all(func(n): return not (n.has_method("comes_first") and n.comes_first())), "when he has run off he is not in the way of anything")
	h.shut()
	for n in [h, street, p]:
		n.queue_free()
	await t.process_frame

static func _saved(t: SceneTree, gs: Node) -> void:
	gs.wrench = true
	gs.spray_cap = true
	var d: Dictionary = gs.to_save()
	t._check(d.wrench == true and d.spray_cap == true, "the wrench and the cap are saved")
	gs.wrench = false
	gs.spray_cap = false
