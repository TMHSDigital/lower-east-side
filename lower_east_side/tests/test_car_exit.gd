extends RefCounted
## Getting out of a car at the edge of the map (#100): the invisible wall holds a car's middle
## just inside the line, so one side of it can be out of bounds. However the player leaves it
## (F, a wreck, a bust, a knockout), they stand inside the outline, clear of the car, and stay
## where they were put instead of being pulled back into the car.

const GROUP := "car_exit"
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const EnterExit := preload("res://scripts/vehicles/enter_exit.gd")
const Outline := preload("res://scripts/world/outline.gd")
const RoadGrid := preload("res://scripts/road_grid.gd")
const Player := preload("res://scripts/player.gd")

const MID := Vector2(900, 0)  # the test ground, away from anything else the tests build
const HALF := 30.0  # the test outline is a square this far each way
const CLEAR := 0.3  # metres from the car's side to the middle of whoever got out, at least

static func run(t: SceneTree) -> void:
	t.fast()
	var saved := [DrivableCar.edge, DrivableCar.roads, Player.edge]
	var arena := Node3D.new()
	t.root.add_child(arena)
	_box(arena, Vector3(200, 1, 200), Vector3(MID.x, -0.5, MID.y))
	DrivableCar.roads = null
	_set_edge(PackedVector2Array([MID + Vector2(-HALF, -HALF), MID + Vector2(HALF, -HALF), MID + Vector2(HALF, HALF), MID + Vector2(-HALF, HALF)]))
	await t.physics_frame
	await _ways_out(t, arena)
	await _off_a_moving_car(t, arena)
	await _boxed_in(t, arena)
	_whole_outline(t, arena)
	arena.free()
	DrivableCar.edge = saved[0]
	DrivableCar.roads = saved[1]
	Player.edge = saved[2]
	t._finished.append(GROUP)

static func _set_edge(area: PackedVector2Array) -> void:
	DrivableCar.edge = area
	Player.edge = area

static func _box(parent: Node, size: Vector3, at: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	parent.add_child(b)
	b.global_position = at
	return b

## A drivable car with its middle at `at`, pointing along `facing` (map directions).
static func _car(parent: Node, at: Vector2, facing: Vector2) -> Node3D:
	var c: Node3D = DrivableCar.new()
	c.transform = Transform3D(Basis(Vector3.UP, atan2(facing.x, facing.y)), Vector3(at.x, 0.02, at.y))
	parent.add_child(c)
	return c

static func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)

## The real player, out of a real car, in every way there is, with the physics running after.
static func _ways_out(t: SceneTree, arena: Node) -> void:
	var gs: Node = t.root.get_node("GameState")
	var side := HALF - Outline.INSET  # where the wall holds a car's middle
	var places := {
		"with the edge on its right": [Vector2(side, 0), Vector2(0, -1)],
		"with the edge on its left": [Vector2(side, 0), Vector2(0, 1)],
		"nose-on to the edge": [Vector2(side, 0), Vector2(1, 0)],
		"backed up to the edge": [Vector2(side, 0), Vector2(-1, 0)],
		"in a corner, along one side": [Vector2(side, side), Vector2(0, -1)],
		"in a corner, along the other": [Vector2(side, side), Vector2(1, 0)],
		"nose into a corner": [Vector2(side, side), Vector2(1, 1).normalized()],
		"away from the edge": [Vector2.ZERO, Vector2(0, 1)],
	}
	for where in places:
		for how in ["F", "F from a wreck", "a knockout", "a bust"]:
			var car := _car(arena, MID + places[where][0], places[where][1])
			var player: CharacterBody3D = Player.new()
			arena.add_child(player)
			await t.physics_frame
			var in_it: bool = player.enter_car(car)
			await t.physics_frame
			await t.physics_frame
			match how:
				"F":
					player.toggle_car()
				"F from a wreck":
					car.take_damage(500.0)
					player.toggle_car()
				"a knockout":
					player.force_exit()
				"a bust":
					gs.busted.emit(0)
			var put := _xz(player.global_position)
			var out: bool = in_it and not player.in_vehicle()
			for i in 40:
				await t.physics_frame
			var now := _xz(player.global_position)
			var gap := EnterExit.box_distance(car, player.global_position)
			t._check(out and Outline.within(Player.edge, now) and gap >= CLEAR and now.distance_to(put) < 0.1,
				"%s %s: out, inside the outline, clear of the car (put at %s, then %s, %.2f m from it)" % [how, where, put - MID, now - MID, gap])
			player.free()
			car.free()

## Into a car straight from the roof of a moving one, which drives on: whoever gets out later
## stays by the door, and isn't thrown off at the speed that other car has by then.
static func _off_a_moving_car(t: SceneTree, arena: Node) -> void:
	var step := 8.0 / 60.0  # metres it drives in a physics step, which is a 60th of a second here
	for how in ["F", "a knockout"]:
		var other := AnimatableBody3D.new()
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.9, 1.4, 4.4)
		cs.shape = box
		other.add_child(cs)
		other.position = Vector3(MID.x + 8, 0.7, MID.y - 10)
		arena.add_child(other)
		var car := _car(arena, MID, Vector2(0, 1))
		var player: CharacterBody3D = Player.new()
		player.position = Vector3(MID.x + 8, 1.45, MID.y - 10)
		arena.add_child(player)
		for i in 20:
			other.position.z += step
			await t.physics_frame
		var rode: bool = player.is_on_floor() and player.global_position.y > 1.3
		var in_it: bool = player.enter_car(car)
		for i in 20:
			other.position.z += step
			await t.physics_frame
		if how == "F":
			player.toggle_car()
		else:
			player.force_exit()
		var put := _xz(player.global_position)
		for i in 40:
			other.position.z += step
			await t.physics_frame
		var now := _xz(player.global_position)
		t._check(rode and in_it and not player.in_vehicle() and now.distance_to(put) < 0.1,
			"%s, after getting in from the roof of a moving car: they stay where they got out (rode it %s, moved %.2f m)" % [how, rode, now.distance_to(put)])
		player.free()
		car.free()
		other.free()

## A forced way out with nowhere to stand for 10 m round: the nearest street in the outline,
## not one outside it, nor the bit under the car; with no street, open ground further off.
static func _boxed_in(t: SceneTree, arena: Node) -> void:
	var block := _box(arena, Vector3(30, 12, 30), Vector3(MID.x + 16, 6, MID.y))
	var car := _car(arena, MID + Vector2(HALF - 0.05, 0), Vector2(0, 1))
	car.set_physics_process(false)
	await t.physics_frame
	t._check(car.exit_spot() == DrivableCar.NO_SPOT and car.vacate() == DrivableCar.NO_SPOT, "with no room at all there is no spot, and the driver stays in")
	for roads in ["a nearer street outside", "a street under the car", "a street that ends at the edge", "no streets"]:
		var grid := RoadGrid.new()
		var inner := [MID + Vector2(-25, -25), MID + Vector2(-25, 25), 5.0]
		match roads:
			"a nearer street outside":
				grid.segs = [[MID + Vector2(35, -80), MID + Vector2(35, 80), 5.0], inner]
			"a street under the car":
				grid.segs = [[MID + Vector2(HALF - 0.05, -0.5), MID + Vector2(HALF - 0.05, 0.5), 5.0], inner]
			"a street that ends at the edge":
				grid.segs = [[MID + Vector2(33, 0), MID + Vector2(80, 0), 5.0], [MID + Vector2(33, 24), MID + Vector2(-25, 24), 5.0]]
		grid.build()
		DrivableCar.roads = null if grid.segs.is_empty() else grid
		var p: Vector3 = car.vacate(true)
		var ok: bool = p != DrivableCar.NO_SPOT and Outline.within(DrivableCar.edge, _xz(p)) and EnterExit.box_distance(car, p) >= CLEAR
		t._check(ok and absf(p.x - MID.x - 16) + absf(p.z) > 15.0, "forced out with %s: somewhere inside the outline, clear of the car (%s)" % [roads, _xz(p) - MID])
	# With no edge (tests, trial scenes) the nearest street is the answer, wherever it is.
	var far := RoadGrid.new()
	far.segs = [[MID + Vector2(35, -80), MID + Vector2(35, 80), 5.0]]
	far.build()
	DrivableCar.roads = far
	DrivableCar.edge = PackedVector2Array()
	var free: Vector3 = car.vacate(true)
	t._check(free != DrivableCar.NO_SPOT and EnterExit.box_distance(car, free) >= CLEAR, "with no outline there is no such limit (%s)" % (_xz(free) - MID))
	DrivableCar.roads = null
	block.free()
	await t.physics_frame
	car.global_basis = Basis(Vector3.UP, PI)
	free = car.exit_spot()
	t._check(is_equal_approx(free.x, car.global_position.x + DrivableCar.EXIT_SIDE), "and the spot by the door is taken even past where the edge was (%s)" % (_xz(free) - MID))
	car.free()

## Along the whole of the real outline, at every corner and between them, whichever way the car
## points: there is a spot, inside the outline and clear of the car.
static func _whole_outline(t: SceneTree, arena: Node) -> void:
	_set_edge(Outline.POLY)
	var car := _car(arena, Vector2.ZERO, Vector2(0, 1))
	car.set_physics_process(false)
	var bad := []
	var none := 0
	var n := Outline.POLY.size()
	for i in n:
		for f in [0.0, 0.01, 0.5]:
			var on := Outline.POLY[i].lerp(Outline.POLY[(i + 1) % n], f)
			var at := Outline.nearest_inside(on + (on - MID).normalized() * 0.5)
			for k in 8:
				car.global_transform = Transform3D(Basis(Vector3.UP, TAU * k / 8.0), Vector3(at.x, 0.02, at.y))
				var p: Vector3 = car.exit_spot()
				if p == DrivableCar.NO_SPOT:
					none += 1
					p = car.vacate(true)
				if not Outline.contains(_xz(p)) or EnterExit.box_distance(car, p) < CLEAR:
					bad.append([at.round(), k, _xz(p).round()])
	t._check(none == 0, "anywhere on the real outline there is a spot within reach (none at %d)" % none)
	t._check(bad.is_empty(), "always inside the outline and clear of the car (%d aren't: %s)" % [bad.size(), bad.slice(0, 3)])
	car.free()
