extends RefCounted
## Driving (vehicles/): the handling numbers (pull, top speed, steering, the handbrake
## turn), damage making it handle worse, smoke below 40%, a wreck that won't drive and
## can't be got back into; Review Focus 4: a car on its roof is righted after 3 s, the
## map's edge ring stops a car as it stops people, a car pushed into a building is
## moved onto the street, and getting out lands on open ground (curb side, else the
## other side, else the nearest open spot), never inside a building or past a wall;
## people: a walker run down at speed is knocked down (assault heat once, rep), one in
## the way of a slow car jumps aside, a fighter takes speed-scaled melee damage;
## stealing a parked car (car_theft heat) and carjacking (carjack heat, the driver runs,
## the traffic car moves away); traffic swerves round a car left in its lane; the
## chase camera's framing and the HUD speed text.

const GROUP := "driving"
const Pursuit := preload("res://scripts/vehicles/pursuit.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const EnterExit := preload("res://scripts/vehicles/enter_exit.gd")
const CarCamera := preload("res://scripts/vehicles/car_camera.gd")
const CarTarget := preload("res://scripts/car_target.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")
const Pedestrian := preload("res://scripts/pedestrian.gd")
const Dummy := preload("res://scripts/combat/training_dummy.gd")
const RoadGrid := preload("res://scripts/road_grid.gd")
const HUD := preload("res://scripts/hud.gd")
const StreetRules := preload("res://scripts/street_rules.gd")

const X0 := 600.0  # the test ground, away from anything else the tests build
const DT := 1.0 / 60.0

static func _box(t: SceneTree, parent: Node, size: Vector3, at: Vector3, layer := 1) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = layer
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	parent.add_child(b)
	b.global_position = at
	return b

## A drivable car at `at` facing yaw, driven only by the test (its own step is off).
static func _car(parent: Node, at: Vector3, yaw := 0.0) -> Node3D:
	var c: Node3D = DrivableCar.new()
	c.transform = Transform3D(Basis(Vector3.UP, yaw), at)
	parent.add_child(c)
	c.set_physics_process(false)
	return c

static func _drive(c: Node3D, secs: float, throttle: float, steer := 0.0, handbrake := false) -> void:
	for i in int(secs / DT):
		c.drive_input(throttle, steer, handbrake, DT)

static func _yaw(c: Node3D) -> float:
	var f: Vector3 = c.global_basis.z
	return atan2(f.x, f.z)

static func run(t: SceneTree) -> void:
	t.fast()
	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.heat, gs.heat_scale, gs.rep, DrivableCar.edge, DrivableCar.roads]
	gs.heat_scale = 1.0
	var arena := Node3D.new()
	arena.name = "DrivingArena"
	t.root.add_child(arena)
	_box(t, arena, Vector3(400, 1, 400), Vector3(X0, -0.5, 0))
	# A street down x = X0 - 20 (10 m wide), for the curb side and getting unstuck.
	var grid := RoadGrid.new()
	grid.segs = [[Vector2(X0 - 20, -150), Vector2(X0 - 20, 150), 5.0]]
	grid.build()
	DrivableCar.roads = grid
	DrivableCar.edge = PackedVector2Array()
	var driver := Node3D.new()  # stands in for the player in the seat
	driver.add_to_group("player")
	arena.add_child(driver)
	await t.physics_frame
	await t.physics_frame

	# The plain numbers.
	t._check(is_equal_approx(DrivableCar.handling_for(100.0), 1.0) and is_equal_approx(DrivableCar.handling_for(0.0), DrivableCar.WORST_HANDLING)
		and DrivableCar.handling_for(50.0) < DrivableCar.handling_for(80.0), "a damaged car handles worse, down to %.2f" % DrivableCar.WORST_HANDLING)
	t._check(DrivableCar.crash_damage(3.0) == 0.0 and is_equal_approx(DrivableCar.crash_damage(10.0), 15.0), "a nudge does nothing; 10 m/s into a wall costs 15")
	var square := PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(0, 100)])
	t._check(DrivableCar.inside_edge(Vector2(500, 50), square).distance_to(Vector2(100, 50)) < 0.1
		and DrivableCar.inside_edge(Vector2(50, 50), square) == Vector2(50, 50), "the map's outline is the edge")
	var near_f := CarCamera.framing(0.0, DrivableCar.MAX_SPEED)
	var far_f := CarCamera.framing(DrivableCar.MAX_SPEED, DrivableCar.MAX_SPEED)
	t._check(far_f.x > near_f.x and far_f.z > near_f.z and far_f.y > near_f.y, "the chase camera sits further back and wider at speed")
	t._check(HUD.speed_text(10.0) == "22 MPH" and HUD.speed_text(-4.47) == "10 MPH", "the HUD shows MPH, either way round")

	# Pull, top speed and the brakes.
	var c := _car(arena, Vector3(X0, 0.02, -100))
	c.occupy(driver)
	_drive(c, 3.0, 1.0)
	var z3: float = c.global_position.z
	t._check(c.speed > 15.0 and c.speed < DrivableCar.MAX_SPEED and z3 > -80.0, "3 s of full gas: %.1f m/s, forward along the car's nose" % c.speed)
	_drive(c, 6.0, 1.0)
	t._check(c.speed <= DrivableCar.MAX_SPEED + 0.01 and c.speed > 22.0, "top speed is held at the limit (%.1f m/s)" % c.speed)
	_drive(c, 2.0, -1.0)
	t._check(absf(c.speed) < 1.0 or c.speed < 0.0, "the brakes stop it in 2 s (%.1f m/s)" % c.speed)
	_drive(c, 1.0, -1.0)
	t._check(c.speed < -1.0, "holding brake at a stop reverses (%.1f m/s)" % c.speed)
	t._check(c.odometer > 100.0, "the odometer counts the distance (%.0f m)" % c.odometer)
	c.free()

	# Steering, and the handbrake turn.
	var a := _car(arena, Vector3(X0 + 40, 0.02, -60))
	a.occupy(driver)
	_drive(a, 2.0, 1.0)
	var y0 := _yaw(a)
	_drive(a, 0.5, 0.5, 1.0)
	var turned := angle_difference(y0, _yaw(a))
	t._check(turned < -0.15, "steering right turns the car to its right (%.2f rad)" % turned)
	var b := _car(arena, Vector3(X0 + 80, 0.02, -60))
	b.occupy(driver)
	_drive(b, 2.0, 1.0)
	var y1 := _yaw(b)
	_drive(b, 0.5, 0.5, 1.0, true)
	var hb_turned := angle_difference(y1, _yaw(b))
	t._check(hb_turned < turned - 0.05, "the handbrake swings it round further (%.2f vs %.2f rad)" % [hb_turned, turned])
	a.free()
	b.free()

	# Damage: smoke below 40%, a wreck at 0 that won't drive or be got into.
	var d := _car(arena, Vector3(X0 + 120, 0.02, -60))
	var wrecked := [0]
	d.wrecked.connect(func(): wrecked[0] += 1)
	d.take_damage(59.0)
	t._check(is_equal_approx(d.health, 41.0) and not d.smoking() and not d._smoke.emitting, "at 41% the car does not smoke yet")
	d.take_damage(2.0)
	t._check(d.smoking() and d._smoke.emitting and d.handling() < 0.8, "below 40%% it smokes and handles worse (%.2f)" % d.handling())
	d.occupy(driver)
	_drive(d, 2.0, 1.0)
	var damaged_speed: float = d.speed
	d.take_damage(500.0)
	t._check(d.is_wrecked() and d.health == 0.0 and wrecked[0] == 1, "at 0 it is wrecked, once")
	_drive(d, 1.0, 1.0)
	t._check(d.speed < damaged_speed - 3.0, "a wreck won't drive: it rolls to a stop (%.1f m/s)" % d.speed)
	t._check(d.vacate() != DrivableCar.NO_SPOT and d.occupant == null, "you can get out of a wreck")
	t._check(not EnterExit.can_take(d), "a wreck can't be got back into")
	d.free()

	# Crashing into a wall: damage by how hard, and it stays outside the wall.
	var wall := _box(t, arena, Vector3(30, 12, 2), Vector3(X0 + 60, 6, 40))
	await t.physics_frame
	var e := _car(arena, Vector3(X0 + 60, 0.02, 10))
	e.occupy(driver)
	_drive(e, 4.0, 1.0)
	t._check(e.health < DrivableCar.MAX_HEALTH and e.global_position.z < 39.0 - 2.0 and not e.inside_building(),
		"driving into a wall hurts the car and it stays this side (health %.0f, z %.1f)" % [e.health, e.global_position.z])
	e.free()
	wall.free()

	# Review Focus 4: on its roof for 3 s, it is put back on its wheels.
	var f := _car(arena, Vector3(X0 - 60, 0.5, 60), 0.7)
	f.global_basis = Basis(Vector3.UP, 0.7) * Basis(Vector3.FORWARD, PI)
	t._check(not f.upright(), "the car is on its roof")
	_drive(f, 2.9, 1.0)
	t._check(not f.upright(), "after 2.9 s it is still on its roof")
	_drive(f, 0.2, 1.0)
	t._check(f.upright() and absf(angle_difference(_yaw(f), 0.7)) < 0.05, "after 3 s it is upright, facing the same way")
	f.free()

	# Review Focus 4: the map's outline stops a car as it stops people.
	DrivableCar.edge = PackedVector2Array([Vector2(X0 - 180, -180), Vector2(X0 + 80, -180), Vector2(X0 + 80, 80), Vector2(X0 - 180, 80)])
	var g := _car(arena, Vector3(X0 + 70, 0.02, 0), PI / 2)  # facing +X, at the edge
	g.occupy(driver)
	_drive(g, 4.0, 1.0)
	t._check(g.global_position.x <= X0 + 80.01 and g.global_position.x > X0 + 75.0, "the car stops at the outline (x %.2f)" % (g.global_position.x - X0))
	_drive(g, 1.0, 1.0, 0.0)
	t._check(g.global_position.x <= X0 + 80.01, "and stays inside it")
	g.free()
	DrivableCar.edge = PackedVector2Array()

	# Review Focus 4: a car pushed into a building is moved out onto the street.
	# Buildings are hollow trimeshes (city_builder.gd): a car inside one touches nothing.
	var block := StaticBody3D.new()
	var bcs := CollisionShape3D.new()
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(12, 15, 12)
	bcs.shape = bmesh.create_trimesh_shape()
	block.add_child(bcs)
	arena.add_child(block)
	block.global_position = Vector3(X0 + 10, 7.5, 100)
	await t.physics_frame
	var s := _car(arena, Vector3(X0 + 10, 0.02, 100))
	t._check(s.inside_building(), "a car placed inside a building knows it")
	_drive(s, 1.3, 0.0)
	t._check(not s.inside_building() and absf(s.global_position.x - (X0 - 20)) < 0.1, "after a second it is moved onto the street (x %.1f)" % (s.global_position.x - X0))
	s.free()
	block.free()
	# A street under a raised building (walls start above the car) is not "inside".
	var over := StaticBody3D.new()
	var ocs := CollisionShape3D.new()
	var omesh := BoxMesh.new()
	omesh.size = Vector3(12, 6, 30)
	ocs.shape = omesh.create_trimesh_shape()
	over.add_child(ocs)
	arena.add_child(over)
	over.global_position = Vector3(X0 + 40, 7.0, 100)
	await t.physics_frame
	var u := _car(arena, Vector3(X0 + 40, 0.02, 100))
	_drive(u, 1.5, 0.0)
	t._check(not u.inside_building() and absf(u.global_position.x - (X0 + 40)) < 0.1, "a car under a raised building or bridge is left alone")
	u.free()
	over.free()

	# Review Focus 4: getting out lands on open ground, curb side first.
	var h := _car(arena, Vector3(X0 - 17, 0.02, -40))  # on the street's left half, curb on +X
	h.occupy(driver)
	await t.physics_frame
	t._check(h.curb_side() == 1.0, "the curb is on the side off the street")
	var out: Vector3 = h.exit_spot()
	t._check(out != DrivableCar.NO_SPOT and out.x > h.global_position.x + 1.0, "with room, you get out on the curb side (%.1f)" % (out.x - h.global_position.x))
	var curb_wall := _box(t, arena, Vector3(1, 4, 20), Vector3(X0 - 17 + 1.6, 2, -40))
	await t.physics_frame
	out = h.exit_spot()
	t._check(out != DrivableCar.NO_SPOT and out.x < h.global_position.x - 1.0, "a wall on the curb side: you get out on the other side")
	var far_wall := _box(t, arena, Vector3(1, 4, 20), Vector3(X0 - 17 - 1.6, 2, -40))
	await t.physics_frame
	out = h.exit_spot()
	t._check(out != DrivableCar.NO_SPOT and absf(out.z - h.global_position.z) > 2.0 and h.global_position.distance_to(out) < 2.2 + 4.0 + 0.5,
		"walls on both sides: the nearest open spot within 4 m, ahead or behind (%s)" % (out - h.global_position))
	t._check(out == DrivableCar.NO_SPOT or h.spot_ok(out), "and it is open ground")
	curb_wall.free()
	far_wall.free()
	# A building flush beside the car: its door spot is inside the building, so not there.
	var flush := _box(t, arena, Vector3(10, 12, 20), Vector3(X0 - 17 + 1.2 + 5.0, 6, -40))
	await t.physics_frame
	out = h.exit_spot()
	t._check(out != DrivableCar.NO_SPOT and out.x < X0 - 17 + 1.2 and h.spot_ok(out), "never inside the building beside the car (x %.1f)" % (out.x - X0))
	var spot: Vector3 = h.vacate()
	t._check(spot == out and h.occupant == null, "vacate() empties the car and gives that spot")
	flush.free()
	h.free()
	DrivableCar.roads = null

	# People: run down at speed, dodging a slow car, ramming a fighter.
	gs.heat = 0.0
	gs.rep = 50
	var walker := _walker(arena, Vector3(X0 + 150, 0, 40))
	var k := _car(arena, Vector3(X0 + 150, 0.02, 0))
	k.occupy(driver)
	for i in int(6.0 / DT):
		k.drive_input(1.0, 0.0, false, DT)
		if k.global_position.z > 46.0:
			break
	t._check(walker.is_down(), "a walker hit at speed is knocked down (car at %.1f m/s)" % k.speed)
	t._check(is_equal_approx(gs.heat, StreetRules.HEAT_EVENTS[&"assault_civilian"].heat) and gs.rep == 45,
		"it's assaulting a civilian, once: heat %.1f, rep %d" % [gs.heat, gs.rep])
	k.free()
	var dodger := _walker(arena, Vector3(X0 + 170, 0, 30))
	var m := _car(arena, Vector3(X0 + 170, 0.02, 0))
	m.occupy(driver)
	var spd_ok := true
	for i in int(6.0 / DT):
		m.drive_input(clampf((8.0 - m.speed) * 0.5, -1.0, 1.0), 0.0, false, DT)
		dodger._physics_process(DT)  # they step aside on foot, which takes them a moment
		spd_ok = spd_ok and m.speed <= DrivableCar.DODGE_SPEED
	t._check(spd_ok and not dodger.is_down() and m.global_position.z > 32.0, "a walker in the way of a slow car jumps aside (x off %.1f)" % (dodger.position.x - X0 - 170))
	m.free()
	var dummy: Node3D = Dummy.new()
	arena.add_child(dummy)
	dummy.global_position = Vector3(X0 + 190, 0, 30)
	var r := _car(arena, Vector3(X0 + 190, 0.02, 0))
	r.occupy(driver)
	var hit_speed := [0.0]
	dummy.health.hurt.connect(func(_a, _k, _s): hit_speed[0] = r.speed)
	_drive(r, 2.0, 1.0)
	_drive(r, 1.0, 0.0)
	t._check(dummy.health.hp < Dummy.MAX_HP and dummy.health.outcome() != &"killed",
		"a fighter in the way takes melee damage by the speed, never a kill (hp %.0f at %.1f m/s)" % [dummy.health.hp, hit_speed[0]])
	r.free()

	# Stealing a parked car: car_theft heat, a drivable copy where it stood, the spot empty.
	gs.heat = 0.0
	var parked: Node3D = CarTarget.new()
	arena.add_child(parked)
	parked.global_position = Vector3(X0 - 100, 0, 0)
	await t.physics_frame
	driver.global_position = parked.global_position + Vector3(1.8, 0, 0)
	t._check(EnterExit.nearest(t, driver.global_position) == parked and EnterExit.prompt(parked).ends_with("Drive"), "a parked car in reach can be driven: %s" % EnterExit.prompt(parked))
	var stolen: Node3D = EnterExit.take(parked, driver)
	t._check(stolen != null and stolen.occupant == driver and parked.taken and not parked.visible and stolen.origin == parked,
		"taking it swaps it for a drivable car and empties the spot")
	t._check(is_equal_approx(gs.heat, StreetRules.HEAT_EVENTS[&"car_theft"].heat), "stealing a parked car is car_theft heat (%.1f)" % gs.heat)
	t._check(EnterExit.nearest(t, driver.global_position) == null and parked.prompt({"carrying": ""}) == "", "the stolen car's spot can't be broken into or taken")
	stolen.set_physics_process(false)
	stolen.vacate(true)
	stolen.recycle()
	t._check(not parked.taken and parked.visible, "once its car is recycled, the parked car is back")
	parked.free()

	# Carjacking: carjack heat, the driver runs, the traffic car goes elsewhere.
	gs.heat = 0.0
	var tc: Node3D = TrafficCar.new()
	var street := PackedVector2Array([Vector2(X0 - 150, -150), Vector2(X0 - 150, 150)])
	var far_street := PackedVector2Array([Vector2(X0 + 180, -150), Vector2(X0 + 180, 150)])
	tc.network = [{"pts": street, "w": 10.0}, {"pts": far_street, "w": 10.0}]
	arena.add_child(tc)
	tc.start(street, 5.0, 0, 1)
	tc.set_physics_process(false)
	tc._speed = 8.0
	driver.global_position = tc.global_position + tc.global_basis.x * 2.2
	t._check(not EnterExit.can_take(tc), "a traffic car going at speed can't be carjacked")
	tc._speed = 0.0
	var peds_before := t.get_nodes_in_group("pedestrians").size()
	var at: Vector3 = tc.global_position
	t._check(EnterExit.nearest(t, driver.global_position) == tc and EnterExit.prompt(tc).ends_with("Carjack"), "a stopped traffic car can be carjacked")
	var jacked: Node3D = EnterExit.take(tc, driver)
	jacked.set_physics_process(false)
	t._check(jacked != null and jacked.global_position.distance_to(at) < 0.2 and jacked.occupant == driver, "the drivable car is where the traffic car was")
	t._check(is_equal_approx(gs.heat, StreetRules.HEAT_EVENTS[&"carjack"].heat), "carjacking is carjack heat (%.1f)" % gs.heat)
	var runners := t.get_nodes_in_group("pedestrians")
	t._check(runners.size() == peds_before + 1 and runners[-1].fleeing() and runners[-1].leave_when_far, "the driver gets out and runs")
	t._check(tc.global_position.distance_to(at) >= TrafficCar.RESPAWN_AWAY - 1.0, "the traffic car re-enters traffic far away (%.0f m)" % tc.global_position.distance_to(at))
	runners[-1].free()
	jacked.free()
	# It stays there, on its wheels (#141): driven, after a bust and after stepping out, with the
	# traffic car driving on elsewhere.
	for way in ["at the wheel", "after a bust", "after stepping out"]:
		var moved := 0.0
		var high := 0.0
		var flying := 0
		for i in 10:
			tc.start(street, 5.0, 0, 1)
			tc._t = 20.0 * i
			tc._apply()
			tc._speed = 0.0
			tc.set_physics_process(false)
			await t.physics_frame
			await t.physics_frame
			at = tc.global_position
			driver.global_position = at + tc.global_basis.x * 2.2
			var own: Node3D = EnterExit.take(tc, driver)
			tc.set_physics_process(true)
			if way != "at the wheel":
				own.vacate(way == "after a bust")
			for step in 60:
				await t.physics_frame
				moved = maxf(moved, Vector2(own.global_position.x - at.x, own.global_position.z - at.z).length())
				high = maxf(high, own.global_position.y)
				flying += 1 if step > 20 and not own.is_on_floor() else 0
			own.free()
			t.get_nodes_in_group("pedestrians")[-1].free()
		t._check(moved < 0.05 and high < 0.1 and flying == 0,
			"a car taken from traffic stays where it stood, %s (10 times: %.2f m off, %.2f m up, %d steps off the ground)" % [way, moved, high, flying])
	tc.set_physics_process(false)

	# Traffic swerves round a car left standing in its lane.
	tc.start(street, 5.0, 0, 1)
	tc._speed = TrafficCar.CRUISE
	tc.player = null
	var left: Node3D = _car(arena, tc.global_position + Vector3(0, 0, 30) + Vector3(0, 0.02, 0))
	left.global_basis = tc.global_basis
	left.set_physics_process(false)
	tc.set_physics_process(true)
	var hit := 0
	for i in 600:  # it stands while it moves over
		await t.physics_frame
		hit += 1 if Pursuit.footprint_gap(tc.global_transform, left.global_transform) <= 0.0 else 0
		if tc.global_position.z > left.global_position.z + 8.0:
			break
	t._check(tc.global_position.z > left.global_position.z + 5.0, "traffic gets past a car left in its lane (%.1f m past)" % (tc.global_position.z - left.global_position.z))
	t._check(hit == 0, "without touching it (%d steps)" % hit)
	left.free()
	tc.free()

	arena.free()
	gs.heat = saved[0]
	gs.heat_scale = saved[1]
	gs.rep = saved[2]
	DrivableCar.edge = saved[3]
	DrivableCar.roads = saved[4]
	t._finished.append(GROUP)

## A walker standing still at `at` (its own step off), on a short path so it can dodge.
static func _walker(parent: Node, at: Vector3) -> Node3D:
	var w: Node3D = Pedestrian.new()
	parent.add_child(w)
	# The walking line runs north-south CURB metres east of `at`, so the sidewalk point is `at`.
	var a := Vector2(at.x + Pedestrian.CURB, at.z - 5.0)
	w.start(PackedVector2Array([a, a + Vector2(0, 10)]), 0.0, 0, 1.0, 1, 5.0)
	w.set_physics_process(false)
	w.position = at
	return w
