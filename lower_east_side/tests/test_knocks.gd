extends RefCounted
## What cars knock over (scripts/world/knocks.gd): every kind goes over or bends at any speed, costs a
## little speed and never the car, ends up on the ground, out of the way of cars, and is back in its
## place later when nobody looks; and who works on the sidewalk (world/keeper.gd) gets out of the way,
## comes back and sets it all up again.

const GROUP := "knocks"
const Knocks := preload("res://scripts/world/knocks.gd")
const StreetKit := preload("res://scripts/world/street_kit.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")
const Solid := preload("res://scripts/world/solid.gd")
const X0 := 5200.0  # away from anything else the tests build
const DT := 1.0 / 60.0

static func run(t: SceneTree) -> void:
	for kind in StreetKit.SOLID:
		t._check(Knocks.KINDS.has(kind), "a car knows what to do with %s" % kind)
	for kind in Knocks.KINDS:
		for spd in [0.6, 3.0, 9.0, 20.0, 28.0]:
			var l := Knocks.lost(kind, spd)
			if l < 0.0 or l > Knocks.MOST_LOST or Knocks.damage(kind, spd) > 10.0:
				t._check(false, "%s at %.0f m/s costs too much: %.2f of the speed, %.1f health" % [kind, spd, l, Knocks.damage(kind, spd)])
	t._check(Knocks.lost("mailbox", 10.0) > Knocks.lost("basket", 10.0) and Knocks.lost("basket", 10.0) > Knocks.lost("box", 10.0), "the heavier, the slower")
	t._check(Knocks.damage("phone", 3.0) == 0.0 and Knocks.damage("phone", 20.0) > Knocks.damage("bag", 20.0), "a slow bump does nothing to the car")

	var root := Node3D.new()
	t.root.add_child(root)
	var floor := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 400)
	cs.shape = box
	floor.add_child(cs)
	floor.position = Vector3(X0, -0.5, 0)
	root.add_child(floor)
	var k: Node3D = Knocks.new()
	root.add_child(k)
	k.set_physics_process(false)
	await t.physics_frame
	await _each_kind(t, root, k)
	await _put_back(t, root, k)
	await _traffic(t, root, k)
	await _keeper(t, root, k)
	k.cars = []
	root.free()
	t._check(Knocks.now == null, "and it is gone with the city")
	t._finished.append(GROUP)

static func _thing(root: Node3D, k: Node3D, kind: String, at: Vector3, size: Vector3) -> Array:
	var n := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	n.mesh = m
	var holder := Node3D.new()
	holder.position = at
	n.position.y = size.y * 0.5
	holder.add_child(n)
	root.add_child(holder)
	var b := Solid.new()
	b.block(Vector3.ZERO, size)
	b.position = at
	root.add_child(b)
	return [k.add_node(kind, holder, b.get_child(0), root), holder, b]

static func _tick(k: Node3D, car: Node3D) -> void:
	k._tick += 1
	k.cars = [car] if car else []
	if car:
		k._car(car, Knocks.speed_of(car), DT)
	for x in k.moving.duplicate():
		k.step(x, DT)
	for x in k.keepers:
		x.step(DT)
	k._rest(DT)

static func _size(kind: String) -> Vector3:
	return StreetKit.SOLID.get(kind, {"lamp": Vector3(0.2, 5.5, 0.2), "sign": Vector3(0.1, 3.4, 0.1), "stand": Vector3(1.4, 1.0, 0.65), "truck": Vector3(0.5, 1.2, 0.4), "tire": Vector3(0.65, 0.2, 0.65)}.get(kind, Vector3(0.45, 0.6, 0.4)))

## Every kind, met in the middle and at the edge, at a crawl and flat out, forward and in reverse.
static func _each_kind(t: SceneTree, root: Node3D, k: Node3D) -> void:
	var bad := []
	var i := 0
	for kind in Knocks.KINDS:
		for how in [[1.0, 0.0], [2.5, 0.6], [8.0, 0.0], [14.0, -0.9], [27.0, 0.2], [-4.0, 0.3]]:
			i += 1
			var at := Vector3(X0 + (i % 12) * 14.0 - 80.0, 0, (i / 12) * 9.0 - 70.0)
			var spd: float = how[0]
			var made := _thing(root, k, kind, at + Vector3(how[1], 0, 0), _size(kind))
			var thing = made[0]
			var car: Node3D = DrivableCar.new()
			car.position = at - Vector3(0, 0, signf(spd) * 4.2)
			root.add_child(car)
			car.set_physics_process(false)
			car.set_process(false)
			var health: float = car.health
			car.velocity = Vector3(0, 0, spd)
			car.speed = spd
			var least := INF
			var steps := int(9.0 / absf(spd) / DT) + 20
			var hop := 0.0
			for s in mini(steps, 700):
				_tick(k, car)
				car.velocity = Vector3(0, 0, move_toward(car.velocity.z, spd, 6.0 * DT))
				car.global_position += car.velocity * DT
				least = minf(least, absf(car.velocity.z))
				hop = maxf(hop, absf(car.global_position.y))
				if (car.global_position.z - at.z) * signf(spd) > 3.6:
					break
			var end := car.global_position.z
			for s in 260:
				if thing.state == k.LIES:
					break
				_tick(k, null)
			var low: float = thing.at.y - thing.reach(Vector3.UP, thing.basis())
			var what := "%s at %.0f m/s" % [kind, spd]
			if thing.state != k.LIES:
				bad.append(what + " never lies still")
			elif kind in k.BENDS:
				if thing.lean < 0.05 or thing.lean > k.BENT + 0.01:
					bad.append(what + " bends by %.2f" % thing.lean)
			elif absf(low) > 0.03:
				bad.append(what + " lies %.2f m off the ground" % low)
			elif Knocks.depth(car.global_transform, thing) > 0.12 and thing.reach(Vector3.UP, thing.basis()) * 2.0 > Knocks.LOW:
				bad.append(what + " stays under the car (%.2f)" % Knocks.depth(car.global_transform, thing))
			if (end - at.z) * signf(spd) < 3.0 or least < absf(spd) * 0.65:
				bad.append(what + " held the car: %.1f m/s left" % least)
			if hop > 0.001 or car.global_basis.z.z < 0.999:
				bad.append(what + " threw the car about")
			if health - car.health > 10.0 or absf(spd) < 3.0 and car.health < health:
				bad.append(what + " cost the car %.1f" % (health - car.health))
			car.free()
			k.forget(root)
			made[1].free()
			made[2].free()
	t._check(bad.is_empty(), "every kind goes over at any speed, and the car drives on (%d ways, %s)" % [i, bad.slice(0, 8)])
	var car: Node3D = DrivableCar.new()
	root.add_child(car)
	car.set_physics_process(false)
	car.health = 9.0
	for n in 20:
		car.met_thing(Vector3.BACK, 0.1, 3.0, 5.0)
	t._check(not car.is_wrecked() and car.health > 0.0, "only walls and cars wreck a car, not what stands on the curb")
	car.free()
	await t.physics_frame

## It lies there, solid to the player, until nobody sees it.
static func _put_back(t: SceneTree, root: Node3D, k: Node3D) -> void:
	var made := _thing(root, k, "phone", Vector3(X0, 0, 40), StreetKit.SOLID.phone)
	var thing = made[0]
	await t.physics_frame
	var car: Node3D = DrivableCar.new()
	car.position = Vector3(X0, 0, 37.0)
	root.add_child(car)
	car.set_physics_process(false)
	car.velocity = Vector3(0, 0, 10)
	for s in 60:
		_tick(k, car)
		car.global_position += car.velocity * DT
	for s in 240:
		_tick(k, null)
	await t.physics_frame
	t._check(thing.state == k.LIES and not made[2].get_child(0).disabled and made[2].get_child(0).global_position.distance_to(thing.at) < 0.1, "what lies there stops the player where it lies")
	var who := Node3D.new()
	root.add_child(who)
	who.global_position = thing.at + Vector3(10, 0, 0)
	k.player = who
	thing.rest = 1000.0
	_tick(k, null)
	t._check(thing.state == k.LIES, "it isn't put back while the player is there")
	who.global_position = Vector3(X0, 0, 40 + Knocks.GONE * 2.0)
	_tick(k, null)
	await t.physics_frame
	t._check(thing.state == k.STANDS and made[1].global_position.distance_to(Vector3(X0, 0, 40)) < 0.01 and absf(made[1].global_basis.y.y - 1.0) < 0.001 \
		and made[2].get_child(0).global_position.distance_to(Vector3(X0, StreetKit.SOLID.phone.y * 0.5, 40)) < 0.02, "but it is once they are far away, shape and all")
	k.player = null
	k.forget(root)
	t._check(k.things.is_empty() and k.lying.is_empty() and k.moving.is_empty(), "a tile that is left takes its things with it")
	car.free()
	who.free()
	made[1].free()
	made[2].free()

## Cars that keep to a line of their own do it too.
static func _traffic(t: SceneTree, root: Node3D, k: Node3D) -> void:
	for patrol in [false, true]:
		var made := _thing(root, k, "mailbox", Vector3(X0, 0, 60), StreetKit.SOLID.mailbox)
		var car: Node3D = (load("res://scripts/patrol_car.gd") if patrol else TrafficCar).new()
		root.add_child(car)
		car.set_physics_process(false)
		car.global_position = Vector3(X0 + 0.7, 0, 55)
		car._speed = 12.0
		for s in 50:
			_tick(k, car)
			car.global_position += Vector3(0, 0, car._speed * DT)
		t._check(made[0].state != k.STANDS and car._speed < 12.0 and car._speed > 8.0, "a %s car knocks it over and drives on (%.1f m/s)" % ["patrol" if patrol else "passing", car._speed])
		car.free()
		k.forget(root)
		made[1].free()
		made[2].free()
	await t.physics_frame

## The card game: at full speed, at a crawl, and with a car left on it.
static func _keeper(t: SceneTree, root: Node3D, k: Node3D) -> void:
	for path in ["res://scripts/card_table.gd", "res://scripts/street_dice.gd", "res://scripts/courier.gd", "res://scripts/fence.gd"]:
		var place: Area3D = load(path).new()
		place.position = Vector3(X0 + 60, 0, 0)
		root.add_child(place)
		place.visible = true
		k.add_place(place, place.knock_parts())
		await t.physics_frame
		var keeper = k.keepers[-1]
		var home: Vector3 = keeper.who.global_position
		var gone := Node3D.new()  # a car that traffic took away a moment ago
		k.cars = [gone]
		gone.free()
		t._check(keeper._danger() == null, "%s: a car that is gone is no danger" % path.get_file())
		var car: Node3D = DrivableCar.new()
		car.position = Vector3(X0 + 42, 0, 0.1)
		car.rotation.y = PI * 0.5
		root.add_child(car)
		car.set_physics_process(false)
		var touched := 0
		var name: String = path.get_file()
		for spd in [24.0, 5.0]:
			car.global_position = Vector3(X0 + 42, 0, 0.1)
			var steps := 0
			while car.global_position.x < X0 + 80 and steps < 900:
				steps += 1
				car.velocity = Vector3(spd, 0, 0)
				car.global_position += car.velocity * DT
				_tick(k, car)
				var off: Vector3 = keeper.who.global_position - car.global_position
				if absf(off.x) < 2.4 and absf(off.z) < 0.95 + 0.2:
					touched += 1
			t._check(touched == 0, "%s: they get out of the way of a car at %.0f m/s (%d)" % [name, spd, touched])
			t._check(keeper.busy() and keeper.things.all(func(x): return x.state != k.STANDS), "%s: and what they have goes over" % name)
			await t.process_frame
			t._check(not place.monitoring, "%s: nothing to do there meanwhile" % name)
			for s in 60 * 20:
				_tick(k, null)
				if not keeper.busy():
					break
			await t.process_frame
			t._check(not keeper.busy() and place.monitoring and keeper.who.global_position.distance_to(home) < 0.01 and keeper.things.all(func(x): return x.state == k.STANDS), "%s: then all of it is back, and so are they" % name)
		k.cars = [car]
		k._tick = 5  # not the tick that looks for cars anew
		car.free()  # as traffic does with a car out of sight
		k._physics_process(DT)
		t._check(k.cars.is_empty(), "%s: a car that is gone is no danger to them" % name)
		k.keepers.clear()
		k.forget(place)
		place.free()
