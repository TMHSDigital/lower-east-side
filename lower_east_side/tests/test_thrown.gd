extends RefCounted
## People hit by a car (scripts/thrown.gd): thrown clear of it, farther the faster it goes, lying in
## no car and no wall, knocked down and never killed, and back on their feet afterwards.

const GROUP := "thrown"
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const Ped := preload("res://scripts/pedestrian.gd")
const Regular := preload("res://scripts/regular.gd")
const Fighter := preload("res://scripts/npc/fighter.gd")
const Cop := preload("res://scripts/cop.gd")
const Thrown := preload("res://scripts/thrown.gd")
const AT := Vector3(8400, 0, 0)  # far from everything else
const TICK := 1.0 / 60.0

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var was := [gs.heat, gs.rep, gs.heat_scale]
	gs.heat_scale = 0.0
	var floor_ := StaticBody3D.new()
	var flat := CollisionShape3D.new()
	flat.shape = BoxShape3D.new()
	flat.shape.size = Vector3(400, 2, 400)
	floor_.add_child(flat)
	t.root.add_child(floor_)
	floor_.global_position = AT - Vector3(0, 1, 0)
	await _clear_of_the_car(t)
	await _walls(t)
	await _up_again(t)
	await _back_to_the_line(t)
	await _rolled_aside(t)
	await _slow_bump(t)
	floor_.free()
	gs.heat = was[0]
	gs.rep = was[1]
	gs.heat_scale = was[2]
	t._finished.append(GROUP)

## Too slow to knock anybody over: pushed out of the way, never driven through, and one who sees it
## coming steps aside on foot, not in one frame.
static func _slow_bump(t: SceneTree) -> void:
	for kind in ["walker", "regular"]:
		var car := _car(t)
		car.speed = 3.0
		var who := _someone(t, kind, AT + Vector3(0.2, 0, -1.2), 0.0)
		if kind == "regular":
			who._home = who._at  # their place is right here
		await t.physics_frame
		car._hit[-who.get_instance_id()] = 9.0  # did not see it
		var deepest := 0
		for i in 120:
			car.global_position.z += 3.0 * TICK
			car._people(TICK)
			_step(who)
			var l: Vector3 = who.global_position - car.global_position
			deepest += 1 if absf(l.x) < 0.8 and absf(l.z) < 2.2 else 0
		t._check(deepest == 0 and not who.is_down() and who.health.hp == who.health.max_hp, "a slow bump pushes a %s aside, unhurt (%d steps inside)" % [kind, deepest])
		who.free()
		car.free()
	var w := _someone(t, "walker", AT, 0.0)
	await t.physics_frame
	var last := w.global_position
	var most := 0.0
	t._check(w.dodge(AT - Vector3(0, 0, 6), Vector3(0, 0, 1), 4.0), "a walker sees a slow car coming")
	for i in 60:
		_step(w)
		most = maxf(most, w.global_position.distance_to(last))
		last = w.global_position
	t._check(most < 0.2 and w._dodge.length() > 1.2, "and steps aside on foot (%.2f m in a step at most, %.1f m off)" % [most, w._dodge.length()])
	w.free()

static func _car(t: SceneTree) -> Node3D:
	var car: Node3D = DrivableCar.new()
	t.root.add_child(car)
	car.set_physics_process(false)
	car.global_position = AT - Vector3(0, 0, 4)
	return car

static func _someone(t: SceneTree, kind: String, at: Vector3, yaw: float) -> Node3D:
	var who: Node3D
	match kind:
		"walker":
			who = Ped.new()
			t.root.add_child(who)
			who.start(PackedVector2Array([Vector2(AT.x - 200, 0), Vector2(AT.x + 200, 0)]), 5.0, 0, 1.0, 1, 200.0)
			who._put(at)
		"regular":
			who = Regular.new()
			who.setup({"origin": AT + Vector3(0, 0, -6), "basis": Basis(), "turn": 0.0, "reach": [12.0, 12.0], "walk": 3.0, "front": 0.0},
				{"who": "Male_Adult_07", "seat": "", "x": 0.0, "z": 0.5}, 1.75)
			t.root.add_child(who)
			who._put(at)
		"rival", "cop":
			who = Fighter.new() if kind == "rival" else Cop.new()
			t.root.add_child(who)
			who.global_position = at
	who.set_physics_process(false)
	who.rotation.y = yaw
	return who

static func _step(who: Node3D) -> void:
	if who.has_method("step"):
		who.step(TICK)
	else:
		who._physics_process(TICK)

## The deepest any part of the body is inside the car's own outline, a hand's breadth inside its skin.
static func _inside(who: Node3D, car: Node3D) -> bool:
	var f := who.global_basis.z
	var r: Vector2 = Thrown.ON_FACE if who._face_down else Thrown.ON_BACK
	for i in 7:
		var p := who.global_position + f * lerpf(r.x, -r.y, i / 6.0)
		var l: Vector3 = car.global_transform.affine_inverse() * p
		if absf(l.x) < car.WIDTH * 0.5 - 0.1 and absf(l.z) < car.LENGTH * 0.5 - 0.1:
			return true
	return false

static func _clear_of_the_car(t: SceneTree) -> void:
	for kind in ["walker", "regular", "rival", "cop"]:
		var far := []
		for spd in [5.5, 12.0, 26.0]:
			var worst := 0
			var hurt := true
			var landed := true
			var least := INF
			for from in [[0.0, PI], [0.5, 0.0], [-0.9, PI / 2], [1.15, PI]]:  # how far off its middle, and turned which way
				var car := _car(t)
				var who := _someone(t, kind, AT + Vector3(from[0], 0, 0), from[1])
				if kind in ["walker", "regular"]:
					car._hit[-who.get_instance_id()] = 9.0  # doesn't jump aside
					who._hold_t = 99.0
				await t.physics_frame
				var start := who.global_position
				car.speed = spd
				var hp: float = who.health.hp
				var hit := -1
				for i in 200:
					car.global_position.z += car.speed * TICK
					car.velocity = Vector3(0, 0, car.speed)
					car._people(TICK)
					_step(who)
					if hit < 0 and who.health.hp < hp:
						hit = i
					if hit >= 0 and i > hit + 12 and who._down_t >= 0.0 and _inside(who, car):  # flat by then
						worst += 1
					if hit >= 0 and who._throw == null:
						break
				hurt = hurt and hit >= 0 and who.health.outcome() != &"killed"
				landed = landed and who._throw == null and absf(who.global_position.y) < 0.05
				least = minf(least, start.distance_to(who.global_position))
				car.free()
				who.free()
			t._check(hurt and landed, "a %s hit at %.0f m/s is knocked down, not killed, and lies on the ground" % [kind, spd])
			t._check(worst == 0, "...and never in the car as it drives on (%d)" % worst)
			far.append(least)
		t._check(far[0] > 1.0 and far[1] > far[0] and far[2] > far[1] + 3.0, "a %s flies farther the faster it goes (%s)" % [kind, far])

## A wall behind them: they lie in front of it or along it, whole.
static func _walls(t: SceneTree) -> void:
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(30, 6, 2)
	shape.position = Vector3(0, 3, 0)
	wall.add_child(shape)
	t.root.add_child(wall)
	for gap in [1.4, 3.0, 6.0]:
		for turned in [0.0, PI, PI / 2]:
			wall.global_position = AT + Vector3(0, 0, gap + 1.0)
			var car := _car(t)
			car.global_position.z = AT.z - 2.6
			var who := _someone(t, "walker", AT, turned)
			await t.physics_frame
			await t.physics_frame
			car.speed = 14.0
			car.run_down(who, 14.0)
			for i in 150:
				_step(who)
			var f := who.global_basis.z
			var r: Vector2 = Thrown.ON_FACE if who._face_down else Thrown.ON_BACK
			var deep: float = maxf((who.global_position + f * r.x).z, (who.global_position - f * r.y).z) - (AT.z + gap)
			t._check(deep < 0.05, "hit toward a wall %.1f m off, they don't end up in it (%.2f m)" % [gap, deep])
			car.free()
			who.free()
	wall.free()
	await t.physics_frame

## One with health left gets up at once and goes on; one who is out lies there as after any knockout.
static func _up_again(t: SceneTree) -> void:
	var car := _car(t)
	var who := _someone(t, "rival", AT, PI)
	who.hostile_to_player = true
	await t.physics_frame
	car.speed = 10.0
	car.run_down(who, 10.0)
	t._check(who.state == who.State.DOWN and not who.health.is_down() and not who.is_in_group("fightable"), "a rival with health left is knocked over all the same")
	var hp: float = who.health.hp
	var secs := 0.0
	while who.state == who.State.DOWN and secs < 10.0:
		_step(who)
		secs += TICK
	t._check(secs < 4.0 and who.state == who.State.FIGHT and who.is_in_group("fightable") and absf(who.health.hp - hp) < 8.0,
		"...and is up and in the fight again after %.1f s, with what health was left" % secs)
	who.health.take(who.health.hp - 1.0, 0, null)
	car.run_down(who, 20.0)
	secs = 0.0
	while who.state == who.State.DOWN and secs < 30.0:
		_step(who)
		secs += TICK
	t._check(secs > 10.0 and who.state == who.State.FLEE, "hit again and out cold, they lie as long as after a knockout (%.1f s)" % secs)
	car.free()
	who.free()

static func _back_to_the_line(t: SceneTree) -> void:
	var car := _car(t)
	var who := _someone(t, "walker", AT, PI)
	await t.physics_frame
	car.speed = 15.0
	car.run_down(who, 15.0)
	car.free()
	var most := 0.0
	var was := who.global_position
	for i in 60 * 16:
		_step(who)
		most = maxf(most, was.distance_to(who.global_position))
		was = who.global_position
	t._check(not who.is_down() and who._dodge.length() < 0.2 and not who.is_in_group("lying"), "a walker gets up and is back on the sidewalk (%.1f m off)" % who._dodge.length())
	t._check(most < 0.5, "...with no leap on the way (%.2f m in a tick at most)" % most)
	who.free()

## A body on the ground and a car creeping over it.
static func _rolled_aside(t: SceneTree) -> void:
	var car := _car(t)
	var who := _someone(t, "walker", AT, PI / 2)
	await t.physics_frame
	who.health.take(500.0, 0, null)
	for i in 60:
		_step(who)
	car.speed = 3.0
	var last := false
	for i in 150:
		car.global_position.z += 3.0 * TICK
		car._people(TICK)
		_step(who)
		last = _inside(who, car)
	t._check(who.is_down() and not last and absf(who.global_position.x - AT.x) > 0.8, "a car rolls somebody on the ground aside")
	car.free()
	who.free()
