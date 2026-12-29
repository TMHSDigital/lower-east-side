extends RefCounted
## The cars around the player's: every one has a number plate of its own, and those in traffic and
## the police ride on their springs, dip under the brakes, lean in turns and keep their dents, as
## the player's car does.

const GROUP := "street_cars"
const Cars := preload("res://scripts/cars.gd")
const CarBody := preload("res://scripts/vehicles/car_body.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")
const PatrolCar := preload("res://scripts/patrol_car.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const DT := 1.0 / 60.0

static func run(t: SceneTree) -> void:
	_plates(t)
	_brake_lamps(t)
	_doorways(t)
	await _rides(t)
	await _corner(t)
	_far_off(t)
	_dents(t)
	await _crash(t)
	await _at_the_curb(t)
	t._finished.append(GROUP)

## By day the brakes light the car's own lamps: every model has them, two and two alike, and they
## stand out no further than the car itself.
static func _brake_lamps(t: SceneTree) -> void:
	for id: String in Cars.MODELS:
		var car := Cars.make(id)
		var lamps := Cars.tail_lamps(car)
		t._check(lamps != null and lamps == Cars.tail_lamps(car), "%s has brake lamps of its own, made once" % id)
		_signals(t, car, id)
		if lamps != null:
			var a := lamps.get_aabb()
			var body := AABB()
			for mi in Cars._meshes(car):
				var to := Transform3D()
				var n: Node = mi
				while n != car:
					to = (n as Node3D).transform * to
					n = n.get_parent()
				var b: AABB = to * mi.mesh.get_aabb()
				body = b if body.size == Vector3.ZERO else body.merge(b)
			t._check(body.grow(0.01).encloses(a) and a.end.z < 0.0, "%s: they are on the car, at the back (%s in %s)" % [id, a, body])
			t._check(absf(a.position.x + a.end.x) < 0.1 and a.size.y < 0.6, "%s: one on either side, no taller than a lamp (%s)" % [id, a])
		car.free()

## No trash in front of a door.
static func _doorways(t: SceneTree) -> void:
	var d = load("res://scripts/world/dressing.gd").new()
	d._ways[Vector2(10, 0)] = Vector2(10, 12)
	t._check(not d._off_ways(Vector2(11.5, 3)) and not d._off_ways(Vector2(8.2, 0)), "trash keeps out of the way to a door")
	t._check(d._off_ways(Vector2(13.5, 3)) and d._off_ways(Vector2(60, 3)), "and lies beside it")
	d.free()

static func _plates(t: SceneTree) -> void:
	var seen := {}
	var form := RegEx.create_from_string("^[%s]{3} [0-9]{4}$" % Cars.LETTERS)
	var ok := true
	var near := 0  # that share the letters or the digits with one of the last few
	var last := []
	for i in 3000:
		var text := Cars.plate_text(Cars.next_plate())
		ok = ok and form.search(text) != null
		for l: String in last:
			near += int(l.left(3) == text.left(3) or l.right(4) == text.right(4))
		last = last.slice(-9) + [text]
		seen[text] = true
	t._check(ok and seen.size() == 3000, "3,000 cars in a row have 3,000 numbers, three letters and four digits (%d)" % seen.size())
	t._check(near < 30, "and next to each other they don't look alike (%d of 30,000 pairs share half)" % near)
	var there := {}
	for x in 40:
		for y in 40:
			there[Cars.plate_at(Vector2(x * 5.5 - 300.0, y * 9.0 + 12.0))] = true
	t._check(there.size() == 1600 and Cars.plate_at(Vector2(3, 4)) == Cars.plate_at(Vector2(3, 4)), "one at the curb goes by its place, so it has the same number when you come back")
	seed(5)
	var a := randi()
	seed(5)
	Cars.make("sedan80").free()
	t._check(randi() == a, "a number takes nothing from the run's random numbers")
	var one := Cars.make("sedan80")
	var two := Cars.make("sedan80")
	var trim := func(c: Node3D) -> Array:
		for mi in Cars._meshes(c):
			for i in mi.mesh.get_surface_count():
				if mi.mesh.surface_get_material(i).resource_name == "car_trim":
					return [mi.get_surface_override_material(i), mi.get_instance_shader_parameter("plate")]
		return []
	var p: Array = trim.call(one)
	var q: Array = trim.call(two)
	t._check(p[0] == q[0] and p[1] == Cars.plate_of(one) and p[1] != q[1], "two of a kind share the material and not the number")
	one.free()
	two.free()

## A long street, and a car on it that nothing is in the way of.
static func _on_a_street(t: SceneTree, car: Node3D, pts: PackedVector2Array) -> Node3D:
	var player := Node3D.new()
	car.add_child(player)
	player.top_level = true
	player.position = Vector3(5300, 0, 5300)
	car.player = player
	t.root.add_child(car)
	car.network = [{"pts": pts, "w": 12.0}]
	car.start(pts, 6.0, 0, 1)
	return car

static func _rides(t: SceneTree) -> void:
	for kind in [["a car in traffic", TrafficCar], ["a patrol car", PatrolCar]]:
		var car := _on_a_street(t, kind[1].new(), PackedVector2Array([Vector2(5000, 5000), Vector2(5000, 5600)]))
		var worst := 0.0
		var spun: float = car.chassis._spun
		for i in 40:
			await t.physics_frame
		t._check(car.chassis._spun != spun and car.chassis.tilt().length() < 0.01, "%s rolls along level (%.2f degrees)" % [kind[0], rad_to_deg(car.chassis.tilt().length())])
		if car is PatrolCar:
			car.hold = true
		else:
			car.cruise = 0.0
		for i in 45:
			await t.physics_frame
			worst = maxf(worst, car.chassis.tilt().x)
		t._check(worst > deg_to_rad(1.0) and worst < CarBody.PITCH_MOST * 1.5, "%s dips its nose under the brakes (%.1f degrees)" % [kind[0], rad_to_deg(worst)])
		t._check(car.light_mesh.get_parent() == car.chassis.sprung, "its lamps with it")
		car.free()

static func _corner(t: SceneTree) -> void:
	for side in [1.0, -1.0]:  # to its left, to its right: +X is its left
		var car := _on_a_street(t, TrafficCar.new(), PackedVector2Array([Vector2(5000, 5000), Vector2(5000, 5016), Vector2(5000 + side * 200, 5016)]))
		var most := Vector2.ZERO
		var wheel := 0.0
		for i in 260:
			await t.physics_frame
			var over: Vector2 = car.chassis.tilt()
			if absf(over.y) > absf(most.y):
				most = over
			if absf(car.chassis.steer) > absf(wheel):
				wheel = car.chassis.steer
		t._check(most.y * side < -deg_to_rad(1.5) and absf(most.y) < CarBody.ROLL_MOST * 1.4, "round a corner to its %s it leans out (%.1f degrees)" % ["left" if side > 0.0 else "right", rad_to_deg(most.y)])
		t._check(wheel * side > 0.1, "with its front wheels turned in (%.1f degrees)" % rad_to_deg(wheel))
		t._check(car.chassis.tilt().length() < 0.02, "and is level again after it")
		car.free()

## Far from the camera it is the model in one piece, with what the importer made to draw it cheaply.
static func _far_off(t: SceneTree) -> void:
	var car: Node3D = TrafficCar.new()
	t.root.add_child(car)
	var other: Node3D = TrafficCar.new()
	t.root.add_child(other)
	var b: Node3D = car.chassis
	var coat: Material = b._shell.get_surface_override_material(0)
	b._set_far(true)
	t._check(b._shell.mesh == b._whole and not b._wheels[0].visible and not b.is_processing(), "far off it is one piece and takes no time")
	t._check(b._shell.get_surface_override_material(0) == coat, "in the same paint")
	b._set_far(false)
	t._check(b._shell.mesh == b._parts.body and b._wheels[0].visible, "near by it has its wheels again")
	car.free()
	other.free()

static func _dents(t: SceneTree) -> void:
	var car: Node3D = TrafficCar.new()
	t.root.add_child(car)
	var b: Node3D = car.chassis
	car.struck(Vector3(0, 0, 1), 4.0)
	t._check(b.dents() == 0 and b._shell.mesh == b._parts.body, "a light knock leaves no dent, and it goes on sharing its mesh")
	car.struck(Vector3(0, 0, 1), 14.0, car.global_position + Vector3(0.4, 0.5, -2.2))
	t._check(b.dents() == 1 and b._shell.mesh != b._parts.body and b._tilt_v.length() > 0.1, "a hard one does, and it rocks")
	b._set_far(true)
	t._check(b._shell.mesh != b._whole and b._wheels[0].visible, "the dent is still there from far off")
	var plate := Cars.plate_of(car.model_holder)
	var d: Node3D = DrivableCar.new()
	d.model = car.model_copy()
	t.root.add_child(d)
	t._check(d.body.dents() == 1 and d.body._shell.mesh.get_aabb().is_equal_approx(b._shell.mesh.get_aabb()), "whoever takes it has the dent")
	t._check(Cars.plate_of(d.model) == plate and d.body._shell.get_instance_shader_parameter("plate") == plate, "and the number")
	t._check(d.body.get_node_or_null("Under") != null and d.model.position == Vector3.ZERO, "it stands on its wheels, with the dark under it")
	car.network = [{"pts": PackedVector2Array([Vector2(6000, 6000), Vector2(6000, 6400)]), "w": 12.0}]
	car.respawn_away(Vector2(5700, 6000))
	t._check(b.dents() == 0 and Cars.plate_of(car.model_holder) != plate, "the car that takes its place in traffic is another: whole, with a number of its own")
	d.free()
	car.free()
	var cop: Node3D = PatrolCar.new()
	t.root.add_child(cop)
	var chased: Node3D = DrivableCar.new()
	chased.model = Cars.make("sedan80")
	chased.position = cop.position + Vector3(0, 0, 4.6)
	t.root.add_child(chased)
	cop.chase_target = chased
	cop.ram(9.0)
	t._check(cop.chassis.dents() == 1 and chased.body.dents() == 1, "a ram dents the patrol car and the one it hits")
	cop.free()
	chased.free()

## The player's car runs into one standing in traffic.
static func _crash(t: SceneTree) -> void:
	var at := Vector3(5000, 0, 7000)
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = Vector3(200, 1, 200)
	ground.add_child(cs)
	t.root.add_child(ground)
	ground.global_position = at + Vector3(0, -0.5, 0)
	var hit: Node3D = TrafficCar.new()
	t.root.add_child(hit)
	hit.global_position = at + Vector3(0, 0.08, 14)
	var c: Node3D = DrivableCar.new()
	c.model = Cars.make("sedan88")
	c.position = at
	t.root.add_child(c)
	c.set_physics_process(false)
	await t.physics_frame
	await t.physics_frame
	c.velocity = Vector3(0, 0, 14)
	for i in 60:
		c.drive_input(0.5, 0.0, false, DT)
		if c.body.dents() > 0:
			break
		await t.physics_frame
	t._check(c.body.dents() == 1 and hit.chassis.dents() == 1, "driving into a car in traffic dents both (%d and %d)" % [c.body.dents(), hit.chassis.dents()])
	c.free()
	hit.free()
	ground.free()

## A parked car is the plain model until it is hit; then it rocks, stands still again and keeps the
## dent, which goes with it when it is stolen.
static func _at_the_curb(t: SceneTree) -> void:
	var parked: Node3D = load("res://scripts/car_target.gd").new()
	t.root.add_child(parked)
	parked.global_position = Vector3(8200, 0, 0)
	var solid: Node3D = parked._solid
	t._check(solid.chassis == null and not solid.is_physics_processing(), "a parked car nobody hit is just its model")
	var own: Node3D = DrivableCar.new()
	t.root.add_child(own)
	own.global_position = Vector3(8193, 0.0, 0)
	own.rotation.y = PI * 0.5
	own.velocity = Vector3(12, 0, 0)
	own.speed = 12.0
	own.scripted = func(): return [1.0, 0.0, false]
	for i in 90:
		await t.physics_frame
		if solid.chassis != null:
			break
	t._check(solid.chassis != null and solid.chassis.dents() == 1, "driven into at speed it takes a dent")
	own.free()
	if solid.chassis == null:
		parked.free()
		return
	solid.struck(Vector3(1, 0, 0), 9.0)
	var most := 0.0
	for i in 60:
		solid._physics_process(DT)
		most = maxf(most, solid.chassis.tilt().length())
	t._check(most > 0.01, "it rocks (%.3f)" % most)
	for i in 180:
		solid._physics_process(DT)
	t._check(solid.chassis.tilt() == Vector2.ZERO and not solid.is_physics_processing() and not solid.chassis.is_processing(), "and stands still again, at no cost")
	var copy: Node3D = parked.model_copy()
	t._check(copy != null and copy.has_meta("dents") and copy.get_meta("dents")[1] == solid.chassis.dents(), "stolen, it takes its dents along")
	copy.free()
	parked.take()
	parked.release()
	t._check(solid.chassis.dents() == 0, "and the next one at that curb is whole")
	parked.free()

## What is seen of a car goes round a corner in a curve: it doesn't jump from lane to lane, nor
## swing round in a few steps, and a little later it is where its car is.
static func _in_a_curve(t: SceneTree) -> void:
	for side in [1.0, -1.0]:
		var car := _on_a_street(t, TrafficCar.new(), PackedVector2Array([Vector2(8000, 0), Vector2(8000, 60), Vector2(8000 + 60 * side, 60)]))
		car.set_physics_process(false)
		car.chassis.set_physics_process(false)
		car.set("_speed", 6.0)
		car._t = 40.0
		car._apply()
		car.chassis._physics_process(DT)
		var at: Vector3 = car.chassis.global_position
		var way: Vector3 = car.chassis.global_basis.z
		var hop := 0.0
		var swing := 0.0
		for i in 360:
			car._physics_process(DT)
			car.chassis._physics_process(DT)
			hop = maxf(hop, car.chassis.global_position.distance_to(at))
			swing = maxf(swing, way.angle_to(car.chassis.global_basis.z))
			at = car.chassis.global_position
			way = car.chassis.global_basis.z
		t._check(car._seg == 1, "it took the corner")
		t._check(hop < 0.6 and rad_to_deg(swing) < 9.0, "in a curve: %.2f m and %.1f degrees in a step at most" % [hop, rad_to_deg(swing)])
		t._check(car.chassis.transform.is_equal_approx(car.chassis._rest), "and then it is where its car is")
		car.free()
	await t.process_frame

## The turn signals are the glass of the car's own lamps, at the corners of that side, front and rear (#139).
static func _signals(t: SceneTree, car: Node3D, id: String) -> void:
	for side in [1, -1]:
		var lamp := Cars.signal_lamps(car, side)
		t._check(lamp != null and lamp == Cars.signal_lamps(car, side), "%s has signals of its own on side %d, made once" % [id, side])
		if lamp == null:
			continue
		var front := false
		var rear := false
		var outside := 0
		var about := Cars.about(car)
		for p in lamp.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			outside += int(p.x * side < 0.3 or p.z > about.head[2] + 0.15 or p.z < about.tail[2] - 0.08)
			front = front or p.z > 1.0
			rear = rear or p.z < -1.0
		t._check(front and rear and outside == 0, "%s: front and rear, on that side, none of it off the car (%d)" % [id, outside])
	var traffic: Node3D = load("res://scripts/traffic_car.gd").new()
	t.root.add_child(traffic)
	t._check(traffic.blinker_meshes[0].mesh == Cars.signal_lamps(traffic.model_holder, 1) and traffic.blinker_meshes[1].mesh == Cars.signal_lamps(traffic.model_holder, -1), "traffic signals with them, left and right")
	traffic.free()
