extends RefCounted
## Pigeons (scripts/pigeons.gd): what scares a flock and what doesn't; flocks of 5
## to 12, a few of them, spaced apart, never more birds than the MultiMesh holds;
## fewer and smaller at night and none on the ground in a shower; a scared flock flies
## off and lands again away from the player; flocks left behind move near the player.

const GROUP := "pigeons"
const Pigeons := preload("res://scripts/pigeons.gd")

static func run(t: SceneTree) -> void:
	_rules(t)
	_flocks(t)
	_swept(t)
	_gunfire(t)
	_held(t)
	t._finished.append(GROUP)

## A sprint between two looks for threats still scares a flock it ran through (CI on a
## slow runner once skipped past one between looks).
static func _swept(t: SceneTree) -> void:
	var P = load("res://scripts/pigeons.gd")
	var hit: Vector2 = P.swept_point(Vector2(-3, 0.2), Vector2(3, 0.2), Vector2.ZERO)
	t._check(hit.is_equal_approx(Vector2(0, 0.2)), "the closest point on the path is beside the flock (%s)" % hit)
	t._check(P.scare_reason(Vector2.ZERO, hit, 8.0, [], [], []) == "close", "running straight through a flock between looks scares it")
	t._check(P.swept_point(Vector2(-3, 0), Vector2(-2, 0), Vector2.ZERO).is_equal_approx(Vector2(-2, 0)), "a path that stops short ends where the player is")
	t._check(P.swept_point(Vector2(5, 5), Vector2(5, 5), Vector2.ZERO) == Vector2(5, 5), "standing still is just the player's spot")

static func _rules(t: SceneTree) -> void:
	var at := Vector2(10, 0)
	var none := []
	t._check(Pigeons.scare_reason(at, Vector2(14, 0), 8.0, none, none, none) == "run", "someone sprinting past 4 m off scares a flock")
	t._check(Pigeons.scare_reason(at, Vector2(13, 0), 4.5, none, none, none) == "", "someone walking past 3 m off doesn't")
	t._check(Pigeons.scare_reason(at, Vector2(10.8, 0), 0.0, none, none, none) == "close", "anyone walking right into a flock scares it")
	t._check(Pigeons.scare_reason(at, Vector2(30, 0), 8.0, none, none, none) == "", "a sprint 20 m away doesn't")
	t._check(Pigeons.scare_reason(at, Vector2(50, 0), 0.0, [Vector2(10, 4)], none, none) == "car", "a car in the near lane scares a flock")
	t._check(Pigeons.scare_reason(at, Vector2(50, 0), 0.0, [Vector2(10, 7)], none, none) == "", "a car across the street doesn't")
	t._check(Pigeons.scare_reason(at, Vector2(50, 0), 0.0, none, [Vector2(20, 0)], none) == "chase", "a chase 10 m off scares a flock")
	t._check(Pigeons.scare_reason(at, Vector2(50, 0), 0.0, none, none, [Vector2(0, 5)]) == "crime", "a crime 11 m off scares a flock")
	t._check(Pigeons.scare_reason(at, Vector2(50, 0), 0.0, none, [Vector2(40, 0)], [Vector2(40, 0)]) == "", "a chase or crime 30 m off doesn't")

	t._check(Pigeons.wanted_flocks(0.0, 0.0) == Pigeons.MAX_FLOCKS and Pigeons.MAX_FLOCKS >= 3 and Pigeons.MAX_FLOCKS <= 6,
		"a handful of flocks by day (%d)" % Pigeons.wanted_flocks(0.0, 0.0))
	t._check(Pigeons.wanted_flocks(1.0, 0.0) < Pigeons.wanted_flocks(0.0, 0.0) and Pigeons.wanted_flocks(1.0, 0.0) >= 1,
		"fewer flocks at night (%d)" % Pigeons.wanted_flocks(1.0, 0.0))
	t._check(Pigeons.wanted_flocks(0.0, 0.6) == 0 and Pigeons.wanted_flocks(1.0, Pigeons.RAIN_HIDE) == 0, "no flocks out in a shower")
	t._check(Pigeons.wanted_flocks(0.0, 0.1) == Pigeons.MAX_FLOCKS, "a few drops don't send them off")
	var r := RandomNumberGenerator.new()
	r.seed = 5
	var day_ok := true
	var night_ok := true
	var day_sum := 0
	var night_sum := 0
	for i in 300:
		var d := Pigeons.flock_size(r, 0.0)
		var n := Pigeons.flock_size(r, 1.0)
		day_ok = day_ok and d >= 5 and d <= 12
		night_ok = night_ok and n >= 5 and n <= Pigeons.NIGHT_FLOCK_MAX
		day_sum += d
		night_sum += n
	t._check(day_ok and night_ok, "a flock is 5 to 12 birds, at most %d at night" % Pigeons.NIGHT_FLOCK_MAX)
	t._check(night_sum < day_sum, "night flocks are smaller")
	t._check(Pigeons.MAX_BIRDS == Pigeons.MAX_FLOCKS * Pigeons.FLOCK_MAX, "the MultiMesh holds every bird of the biggest flocks")
	t._check(Pigeons.needs_recycle(Vector2(100, 0), Vector2.ZERO) and not Pigeons.needs_recycle(Vector2(40, 0), Vector2.ZERO),
		"a flock left 100 m behind moves; one 40 m off stays")
	# Spots: both sidewalks of a 10 m street, on the sidewalk and not in the roadway.
	var sp := Pigeons.spots_from([{"p": Vector2(0, 0), "dir": Vector2(1, 0), "w": 10.0}], [])
	t._check(sp.size() == 2 and absf(absf(sp[0].p.y) - 6.6) < 0.01 and sp[0].p.y * sp[1].p.y < 0.0, "spots sit on both sidewalks")
	var mesh := Pigeons.bird_mesh()
	var tris := mesh.surface_get_array_len(0) / 3
	t._check(tris > 50 and tris < 300, "a pigeon is a cheap low-poly mesh (%d triangles)" % tris)
	t._check(Pigeons.flap_stream().get_length() > 0.5, "the wing claps are made in code")

## A long straight street along x with sidewalk spots every 5 m on both sides.
static func _street_spots() -> Array:
	var samples := []
	for i in 160:
		samples.append({"p": Vector2(-400 + i * 5.0, 0), "dir": Vector2(1, 0), "w": 10.0})
	return Pigeons.spots_from(samples, [])

static func _make(t: SceneTree, player: Node3D) -> Node3D:
	var p: Node3D = Pigeons.new()
	p.player = player
	p.spots = _street_spots()
	p.dark_override = 0.0
	p.rain_override = 0.0
	p.rng.seed = 42
	t.root.add_child(p)
	return p

static func _run(p: Node3D, secs: float, each := Callable()) -> void:
	var n := int(secs * 60.0)
	for i in n:
		if each.is_valid():
			each.call(1.0 / 60.0)
		p.step(1.0 / 60.0)

## A shot scatters the flocks within 40 m and leaves the ones farther off alone (a fighter's
## shot as much as the player's: npc_gunfire adds no heat).
static func _gunfire(t: SceneTree) -> void:
	var player := Node3D.new()
	t.root.add_child(player)
	player.position = Vector3(0, 0, 6.6)
	var p := _make(t, player)
	p.start()
	var shot := Vector3(p.flocks[0].c.x, 0, p.flocks[0].c.y)
	var before: int = p.scatters
	var StreetRules = load("res://scripts/street_rules.gd")
	StreetRules.npc_gunfire(t, shot)
	var scattered: int = p.flocks.filter(func(f): return f.state == Pigeons.FLYING).size()
	var within: int = p.flocks.filter(func(f): return f.c.distance_to(Vector2(shot.x, shot.z)) <= StreetRules.GUNFIRE_SCARE_DIST).size()
	t._check(scattered == within and scattered >= 1 and p.scatters - before == within and p.last_reason == "gunshot",
		"a gunshot scatters the flocks within 40 m (%d of %d) and no others" % [scattered, p.flocks.size()])
	p.queue_free()
	player.queue_free()

## While hold_management is on no flock is added, moved or sent off, however far the
## player has gone and whatever the weather, and one that is away stays away.
static func _held(t: SceneTree) -> void:
	var player := Node3D.new()
	t.root.add_child(player)
	player.position = Vector3(0, 0, 6.6)
	var p := _make(t, player)
	p.start()
	p.flocks.pop_back()  # one short, so there is one to add
	p.flocks[0].state = Pigeons.AWAY
	p.flocks[0].t = 0.5  # due to land
	player.position = Vector3(300, 0, 6.6)  # and every flock is far enough behind to move
	var spots: Array = p.flocks.map(func(f): return f.c)
	p.hold_management = true
	p.step(2.0)
	p.step(2.0)
	t._check(p.flocks.map(func(f): return f.c) == spots, "held, no flock is added or moved (%d)" % p.flocks.size())
	p.rain_override = 1.0
	p.step(2.0)
	t._check(p.flocks.size() == spots.size() and p.scatters == 0, "nor sent off by a shower")
	p.rain_override = 0.0
	p.hold_management = false
	_run(p, 5.0)
	t._check(p.flocks.size() == Pigeons.MAX_FLOCKS and p.flocks.map(func(f): return f.c) != spots, "let go, they are managed again")
	p.free()
	player.free()

static func _flocks(t: SceneTree) -> void:
	var state: Node = t.root.get_node("GameState")
	var saved := [state.heat, state.elapsed]
	state.heat = 0.0
	var player := Node3D.new()
	t.root.add_child(player)
	player.position = Vector3(0, 0, 6.6)
	var p := _make(t, player)
	p.start()
	var fl: Array = p.flocks
	var sizes_ok: bool = fl.all(func(f): return f.birds.size() >= 5 and f.birds.size() <= 12)
	t._check(fl.size() == Pigeons.MAX_FLOCKS and sizes_ok, "a run starts with %d flocks of 5 to 12 (%d)" % [Pigeons.MAX_FLOCKS, fl.size()])
	var near: bool = fl.all(func(f): return f.c.distance_to(Vector2(0, 6.6)) <= Pigeons.START_MAX + 0.1)
	var spaced := true
	for a in fl:
		for b in fl:
			if a != b and a.c.distance_to(b.c) < Pigeons.SPACING - 0.01:
				spaced = false
	t._check(near and spaced, "the first flocks are near the player and spread apart")
	_run(p, 10.0)
	var stray := 0
	for f in p.flocks:
		for b in f.birds:
			if Vector2(b.p.x, b.p.z).distance_to(f.c) > Pigeons.RADIUS + 0.6 or absf(b.p.y) > 0.01:
				stray += 1
	t._check(stray == 0 and p.scatters == 0, "left alone, the birds peck about on the ground by their spot")
	t._check(p.drawn() == p.bird_count(), "every bird on the ground is drawn (%d)" % p.drawn())
	# The buffer holds each bird's turn, tilt, size and place, as a Transform3D would.
	var b0: Dictionary = p.flocks[0].birds[0]
	b0.yaw = 0.7
	b0.pitch = 0.4
	p._update_mesh()
	var want := Transform3D((Basis(Vector3.UP, 0.7) * Basis(Vector3.RIGHT, 0.4)).scaled(Vector3.ONE * b0.s), b0.p)
	var got := Transform3D(Basis(Vector3(p._buf[0], p._buf[4], p._buf[8]), Vector3(p._buf[1], p._buf[5], p._buf[9]),
		Vector3(p._buf[2], p._buf[6], p._buf[10])), Vector3(p._buf[3], p._buf[7], p._buf[11]))
	t._check(got.is_equal_approx(want), "a bird's transform goes into the MultiMesh buffer intact")
	var pecked := false
	for f in p.flocks:
		for b in f.birds:
			pecked = pecked or b.head > 0.3
	_run(p, 1.0, func(_d): pass)
	for f in p.flocks:
		for b in f.birds:
			pecked = pecked or b.mode == Pigeons.PECK
	t._check(pecked, "some birds peck")

	# Walking past 3 m off leaves a flock be; sprinting through it sends it up.
	var f: Dictionary = p.flocks[0]
	var c: Vector2 = f.c
	player.position = Vector3(c.x - 12.0, 0, c.y + (3.0 if c.y < 0.0 else -3.0))
	_run(p, 0.5)
	_run(p, 5.0, func(d): player.position.x += 4.5 * d)
	t._check(f.state == Pigeons.GROUND, "walking past 3 m off doesn't scare a flock")
	player.position = Vector3(c.x - 8.0, 0, c.y)
	_run(p, 0.5)
	_run(p, 1.0, func(d): player.position.x += 8.0 * d)
	t._check(f.state == Pigeons.FLYING and p.last_reason in ["run", "close"], "sprinting through a flock scatters it (%s)" % p.last_reason)
	_run(p, 1.2, func(d): player.position.x += 8.0 * d)
	var up: bool = f.birds.all(func(b): return b.p.y > 1.0 and b.open > 0.9)
	var away: bool = f.birds.all(func(b): return absf(b.p.x - c.x) > 2.0)
	t._check(up and away, "the scattered birds fly up and off along the street, wings beating")
	_run(p, Pigeons.FLY_TIME)
	t._check(f.state == Pigeons.AWAY and p.drawn() == p.bird_count() - f.birds.size(), "a flock out of sight isn't drawn")
	_run(p, Pigeons.SETTLE_MAX + Pigeons.LAND_TIME + 1.0)
	var pxz := Vector2(player.position.x, player.position.z)
	t._check(f.state == Pigeons.GROUND and f.c.distance_to(c) <= Pigeons.LAND_MAX + 0.1 and f.c.distance_to(pxz) >= Pigeons.LAND_CLEAR,
		"after a while it lands again nearby, away from the player (%.1f m off)" % f.c.distance_to(c))
	t._check(f.birds.all(func(b): return absf(b.p.y) < 0.01 and b.open == 0.0), "landed birds fold their wings on the ground")

	# A car close by scares a flock too.
	var g: Dictionary = p.flocks.filter(func(x): return x.state == Pigeons.GROUND and x.c.distance_to(pxz) > 8.0)[0]
	var car := Node3D.new()
	car.add_to_group("traffic")
	t.root.add_child(car)
	car.global_position = Vector3(g.c.x, 0, 2.5 if g.c.y > 0.0 else -2.5)
	_run(p, 0.3)
	t._check(g.state == Pigeons.FLYING and p.last_reason == "car", "a car passing close scatters a flock (%s)" % p.last_reason)
	car.free()

	# A crime (heat going up) near the player scatters flocks around them.
	_run(p, 25.0)
	var h: Array = p.flocks.filter(func(x): return x.state == Pigeons.GROUND)
	if not h.is_empty():
		player.position = Vector3(h[0].c.x + 9.0, 0, h[0].c.y)
		_run(p, 0.3)
		state.heat += 10.0
		_run(p, 0.3)
		t._check(h[0].state == Pigeons.FLYING and p.last_reason == "crime", "a crime close by scatters a flock (%s)" % p.last_reason)
		state.heat = 0.0

	# Walking away: flocks left behind move near the player; the count stays bounded.
	player.position = Vector3(250, 0, 6.6)
	_run(p, 25.0)
	pxz = Vector2(250, 6.6)
	var close: bool = p.flocks.all(func(x): return x.c.distance_to(pxz) <= Pigeons.RECYCLE_DIST)
	t._check(close and p.flocks.size() == Pigeons.MAX_FLOCKS and p.bird_count() <= Pigeons.MAX_BIRDS,
		"walking on, flocks are moved near the player (%d flocks, %d birds)" % [p.flocks.size(), p.bird_count()])
	t._check(p.drawn() <= Pigeons.MAX_BIRDS, "never more birds than the MultiMesh holds")

	# Night: all but one fly off to roost; dawn brings them back.
	p.dark_override = 1.0
	_run(p, 10.0)
	t._check(p.flocks.size() == Pigeons.NIGHT_FLOCKS, "at night only %d flock stays out (%d)" % [Pigeons.NIGHT_FLOCKS, p.flocks.size()])
	p.dark_override = 0.0
	_run(p, 8.0)
	t._check(p.flocks.size() == Pigeons.MAX_FLOCKS, "by day they're back (%d)" % p.flocks.size())

	# A shower: every flock flies off and none stays on the ground; after it they come back.
	p.rain_override = 0.6
	_run(p, 10.0)
	t._check(p.flocks.size() == 0 and p.drawn() == 0, "no pigeons huddle in the open in a shower (%d flocks)" % p.flocks.size())
	p.rain_override = 0.0
	_run(p, 8.0)
	t._check(p.flocks.size() == Pigeons.MAX_FLOCKS, "after the shower they're back (%d)" % p.flocks.size())

	# A teleport (a respawn) is no sprint.
	var scared: int = p.scatters
	player.position = Vector3(-250, 0, 6.6)
	_run(p, 0.5)
	t._check(p.scatters == scared, "being moved across the map doesn't count as running")

	p.free()
	player.free()
	state.heat = saved[0]
	state.elapsed = saved[1]
