extends RefCounted
## The parked cars that can be broken into or taken (scripts/car_target.gd) stop the player, from
## every side and in a jump (#138), and still let them break in, get in and get out. Nobody ends
## up behind a wall beside one, and the camera, the placing of things and shots take no notice.

const GROUP := "take_cars"
const CarTarget := preload("res://scripts/car_target.gd")
const Cars := preload("res://scripts/cars.gd")
const Solid := preload("res://scripts/world/solid.gd")
const AT := Vector3(-200, 0, 300)
const APART := 14.0
const WAYS := [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1), Vector3(1, 0, 1.6), Vector3(-1, 0, 1.6), Vector3(1, 0, -1.6), Vector3(-1, 0, -1.6)]

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var heat: float = gs.heat
	var world := Node3D.new()
	t.root.add_child(world)
	_box(world, AT + Vector3(40, -0.5, 0), Vector3(200, 1, 60))
	var cars := []
	for id in Cars.PARKED:
		if cars.any(func(c): return c.model == id):
			continue
		var c := CarTarget.new()
		c.model = id
		world.add_child(c)
		c.global_position = AT + Vector3(APART * cars.size(), 0, 0)
		c.rotation.y = 0.7 * cars.size()
		cars.append(c)
	var p: CharacterBody3D = load("res://scripts/player.gd").new()
	t.root.add_child(p)
	p.global_position = AT + Vector3(-12, 0.1, 0)
	for i in 4:
		await t.physics_frame
	t._check(p._arm.collision_mask & cars[0]._solid.collision_layer == 0, "the camera on foot isn't pushed by a car that can be taken")
	t._check(cars.all(func(c): return c._solid.collision_layer & 3 == 0), "nor is it a wall to the police, or to what is placed")
	await _walk(t, world, p, cars)
	await _take(t, p, cars)
	await _wall(t, world, p, cars[1])
	gs.heat = heat
	p.free()
	world.free()
	t._finished.append(GROUP)

static func _box(parent: Node3D, at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = size
	body.add_child(cs)
	parent.add_child(body)
	body.global_position = at
	return body

## How far inside the car's own outline somebody at `at` has got.
static func _inside(c: Node3D, at: Vector3) -> float:
	var box: BoxShape3D = c._solid.get_child(0).shape
	var l: Vector3 = c.global_transform.affine_inverse() * at
	return minf(0.9 - absf(l.x), box.size.z * 0.5 - 0.1 - absf(l.z))

## Bodies like the player's sent at each car from all round, walking, and in a running jump.
static func _walk(t: SceneTree, world: Node3D, p: CharacterBody3D, cars: Array) -> void:
	var out := []
	for c: Node3D in cars:
		for way: Vector3 in WAYS:
			for jump in [false, true]:
				var b := CharacterBody3D.new()
				b.collision_layer = 0
				b.collision_mask = p.collision_mask
				var cs := CollisionShape3D.new()
				cs.shape = p._shape.shape
				cs.position = p._shape.position
				b.add_child(cs)
				world.add_child(b)
				b.global_position = c.global_transform * (way.normalized() * 4.4 + Vector3(0, 0.02, 0))
				out.append([b, c, (c.global_position - b.global_position).normalized(), jump, -9.0])
	for i in 90:
		await t.physics_frame
		for o in out:
			var b: CharacterBody3D = o[0]
			var pace := 7.0 if o[3] else 4.0
			b.velocity = Vector3(o[2].x * pace, b.velocity.y - 14.2 / 60.0, o[2].z * pace)
			if o[3] and i == 25:
				b.velocity.y = 3.0  # not enough to get onto it
			b.move_and_slide()
			if b.global_position.y < 0.6:
				o[4] = maxf(o[4], _inside(o[1], b.global_position))
	var through := out.filter(func(o): return o[4] > 0.0)
	t._check(through.is_empty(), "nobody walks or jumps into a car that can be taken (%d of %d do, up to %.2f m)" % [through.size(), out.size(), out.map(func(o): return o[4]).max()])
	for o in out:
		o[0].free()

## The prompt from every side, breaking in, getting in and getting out; the empty spot at the curb.
static func _take(t: SceneTree, p: CharacterBody3D, cars: Array) -> void:
	for c: Node3D in cars:
		for way: Vector3 in WAYS.slice(0, 4):
			p.global_position = c.global_transform * (way * 4.0) + Vector3(0, 0.02, 0)
			p.velocity = Vector3.ZERO
			p.face_yaw(atan2(p.global_position.x - c.global_position.x, p.global_position.z - c.global_position.z))
			Input.action_press("move_forward")
			for i in 50:
				await t.physics_frame
			Input.action_release("move_forward")
			t._check(p.nearest_interactable() == c and p.nearest_car() == c, "%s can be broken into and taken from %s" % [c.model, way])
	var car: Node3D = cars[0]
	p.global_position = car.global_transform * Vector3(1.4, 0.02, 0)
	for i in 4:
		await t.physics_frame
	car.use(p)
	t._check(p.carrying != "", "the player breaks into it")
	p.carry("")
	t._check(p.enter_car(car) and car._solid.collision_layer == 0, "gets in, and it is gone from the curb")
	for i in 5:
		await t.physics_frame
	t._check(p.exit_car(), "gets out")
	for i in 5:
		await t.physics_frame
	t._check(Solid._room(p, p.global_position, Solid.BODY - 0.05, p.collision_mask) and not p.frozen, "and stands in the open")
	for d in t.get_nodes_in_group("drivable"):
		if d.get("origin") == car:
			d.recycle()
	await t.physics_frame
	t._check(car._solid.collision_layer != 0, "back at the curb, it stops people again")

## With a wall close to the car: room to walk between them, and whoever is caught inside the car (a
## save from before it was solid) comes out on the street's side of the wall.
static func _wall(t: SceneTree, world: Node3D, p: CharacterBody3D, car: Node3D) -> void:
	for gap in [0.3, 1.0]:
		var wall := _box(world, car.global_transform * Vector3(-1.0 - gap - 0.15, 1.5, 0), Vector3(0.3, 3, 12))
		wall.global_rotation = car.global_rotation
		await t.physics_frame
		for x in [-0.8, 0.0, 0.5]:
			p.global_position = car.global_transform * Vector3(x, 0.02, 0.4)
			p.velocity = Vector3.ZERO
			await Solid.let_out(p)
			for i in 10:
				await t.physics_frame
			var l: Vector3 = car.global_transform.affine_inverse() * p.global_position
			t._check(l.x > -1.0 - gap and l.y < 0.3 and Solid._room(p, p.global_position, Solid.BODY - 0.05, p.collision_mask), "caught inside a car %.1f m from a wall, the player comes out on this side of it (%s)" % [gap, l])
		if gap > 0.7:
			p.global_position = car.global_transform * Vector3(-1.0 - gap * 0.5, 0.02, 0)
			p.velocity = Vector3.ZERO
			var from := p.global_position
			p.face_yaw(car.global_rotation.y)
			Input.action_press("move_forward")
			for i in 60:
				await t.physics_frame
			Input.action_release("move_forward")
			t._check(p.global_position.distance_to(from) > 3.0, "and walks out from between them (%.1f m)" % p.global_position.distance_to(from))
		wall.free()
