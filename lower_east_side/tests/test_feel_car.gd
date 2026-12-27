extends RefCounted
## Cars with weight: the body leans out of a turn, dips under the brakes and squats on the gas; the
## wheels are its own, roll and steer; the tyres hold only so much, so a fast car turns wide, yet a slow
## one is as nimble as before; a crash dents the car, rocks it and shakes the view; you get in and out
## in under half a second, and the pedals answer once you sit.

const GROUP := "feel_car"
const Boarding := preload("res://scripts/vehicles/boarding.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const CarBody := preload("res://scripts/vehicles/car_body.gd")
const CarCamera := preload("res://scripts/vehicles/car_camera.gd")
const CrashFx := preload("res://scripts/vehicles/crash_fx.gd")
const Cars := preload("res://scripts/cars.gd")
const Player := preload("res://scripts/player.gd")
const DT := 1.0 / 60.0

static func run(t: SceneTree) -> void:
	_wheels(t)
	_run_true(t)
	_as_parked(t)
	_springs(t)
	_dents(t)
	_sounds(t)
	await _driving(t)
	await _in_and_out(t)
	_view_waits(t)
	t._finished.append(GROUP)

## Every model comes apart into a body and four round wheels, and nothing gets lost on the way.
static func _wheels(t: SceneTree) -> void:
	for id: String in Cars.MODELS.keys() + Cars.COATS.keys():
		var model := Cars.make(id)
		var whole := _corners(model)
		var b: Node3D = CarBody.new()
		t.root.add_child(b)
		b.setup(model)
		var parts := _corners(b.sprung)
		var ok: bool = b._wheels.size() == 4
		for hub: Node3D in b._wheels:
			var mi: MeshInstance3D = hub.get_child(0)
			parts += _corners(hub)
			var box := mi.mesh.get_aabb()
			ok = ok and absf(box.size.y - box.size.z) < 0.09 and box.size.y > 0.5 and box.get_center().length() < 0.2 and hub.position.y - box.size.y * 0.5 < 0.05
		t._check(ok and parts == whole, "%s: four round wheels on the road, all of its %d triangles still there (%d)" % [id, whole / 3, parts / 3])
		b.free()

## The wheels of every model run true (#125): driving straight on, steering, backing up, at top speed
## and after a crash, each wheel's face stays in line with its axle through a full turn, and nothing
## turns with it but the wheel.
static func _run_true(t: SceneTree) -> void:
	for id: String in Cars.MODELS.keys() + Cars.COATS.keys():
		var w: Array = Cars.about(Cars.make(id)).wheels
		for watched in [false, true]:  # the player's; one in traffic, the police's among them
			var b: Node3D = CarBody.new()
			t.root.add_child(b)
			var car := Going.new() if watched else null
			if car:
				t.root.add_child(car)
			b.setup(Cars.make(id), car)
			b.set_physics_process(false)
			for i in 120:  # one that stood parked has straightened its wheels
				b.ride(0.0, 0.0, 6.0, 0.0, DT)
			var off := 0.0  # degrees between a wheel's face and its axle
			var steers := 0.0
			var turned := 0.0
			var faces := []
			for k in 4:
				faces.append(CarBody._looks(b._wheels[k].get_child(0).mesh.surface_get_arrays(0), 1.0 if k % 2 == 0 else -1.0))
			for how in [[9.0, 0.0], [9.0, 0.35], [9.0, -0.35], [-5.0, 0.2], [DrivableCar.MAX_SPEED, 0.0], [12.0, 0.0]]:
				if how[0] == 12.0:
					b.knock(Vector3(0, 0, -1), 16.0)
					b.dent(Vector3(0, 0.65, 2.0), Vector3(0, 0, -1), 16.0)
				for i in 40:
					b.ride(0.0, 0.0, how[0], how[1], DT)
				var from: float = b._spun
				turned = 0.0
				while turned < TAU:
					b.ride(0.0, 0.0, how[0], how[1], 0.2 / absf(how[0]) * w[1])  # 0.2 radians at a time
					b._process(0.0)
					turned += absf(angle_difference(from, b._spun))
					from = b._spun
					for k in 4:
						var out := 1.0 if k % 2 == 0 else -1.0
						var axle := Basis(Vector3.UP, how[1] if k < 2 else 0.0) * Vector3(out, 0, 0)
						var looks: Vector3 = b._wheels[k].basis * faces[k]
						off = maxf(off, rad_to_deg(looks.angle_to(axle)))
				steers = maxf(steers, absf(b.steer))
			t._check(off < 0.6 and steers > 0.3, "%s%s: every wheel runs true, and the front ones steer (%.2f degrees off at most)" % [id, " in traffic" if watched else "", off])
			var wide := 0.0
			var far := 0.0
			var least := INF
			for hub: Node3D in b._wheels:
				var ring := PackedFloat32Array()
				ring.resize(12)
				for p: Vector3 in (hub.get_child(0).mesh as Mesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
					wide = maxf(wide, absf(p.x))
					var r := Vector2(p.y, p.z).length()
					far = maxf(far, r)
					var at := int(fposmod(atan2(p.y, p.z), TAU) / TAU * 12.0) % 12
					ring[at] = maxf(ring[at], r)
				for r in ring:
					least = minf(least, r)
			t._check(wide < w[4] + 0.04 and far < w[1] + 0.012 and far - least < 0.03, "%s: no piece of the body turns with a wheel, and each is round (%.2f m wide, %.3f to %.3f m)" % [id, wide * 2.0, least, far])
			b.free()
			if car:
				car.free()

class Going extends Node3D:
	func current_speed() -> float:
		return 0.0

## A car left at the curb keeps its front wheels as they were, and brings them straight as it rolls.
static func _as_parked(t: SceneTree) -> void:
	for id: String in Cars.MODELS:
		var model := Cars.make(id)
		var stood: Array = CarBody._mesh_of(model).mesh.surface_get_arrays(0)
		var b: Node3D = CarBody.new()
		t.root.add_child(b)
		b.setup(model)
		b._process(0.0)
		var was: float = b._wheels[0].rotation.y
		t._check(not stood.is_empty() and absf(was - b._parts.turned) < 0.001, "%s stands as it was parked (front wheels at %.0f degrees)" % [id, rad_to_deg(was)])
		for i in 60:
			b.ride(0.0, 0.0, 0.0, 0.0, DT)
		b._process(0.0)
		t._check(absf(b._wheels[0].basis.get_euler().y - was) < 0.001, "%s: getting in and waiting doesn't move them" % id)
		var jump := 0.0
		var last := was
		for i in 90:
			b.ride(3.0, 0.0, minf(i * 0.1, 8.0), 0.0, DT)
			var now: float = clampf(b.steer + b._left, -0.6, 0.6)
			jump = maxf(jump, absf(now - last))
			last = now
		t._check(jump < 0.012 and last == 0.0, "%s: pulling out they come straight, without a jump (%.2f degrees in a step)" % [id, rad_to_deg(jump)])
		var again: Node3D = b.copy_model()
		var c: Node3D = CarBody.new()
		t.root.add_child(c)
		c.setup(again)
		t._check(c._left == 0.0, "%s: whoever takes it over finds them straight" % id)
		# From far off one in traffic is drawn in one piece: with straight wheels too.
		var whole: Mesh = b._parts.whole
		var parts := CarBody._take_apart(whole, Cars.about(model).wheels)
		t._check(absf(parts.turned) < 0.02, "%s: straight from far off as well (%.1f degrees)" % [id, rad_to_deg(parts.turned)])
		b.free()
		c.free()

static func _corners(of: Node) -> int:
	var n := 0
	for mi: MeshInstance3D in of.find_children("*", "MeshInstance3D", true, false):
		if mi.name != "Under":
			for i in mi.mesh.get_surface_count():
				n += mi.mesh.surface_get_array_index_len(i)
	return n

static func _springs(t: SceneTree) -> void:
	var b: Node3D = CarBody.new()
	t.root.add_child(b)
	for c in [["turning to its left", 0.0, 13.0, Vector2(0, -1)], ["turning to its right", 0.0, -13.0, Vector2(0, 1)], ["braking hard", -20.0, 0.0, Vector2(1, 0)], ["pulling away", 9.5, 0.0, Vector2(-1, 0)]]:
		for i in 90:
			b.ride(c[1], c[2], 12.0, 0.0, DT)
		var over: Vector2 = b.tilt()
		var deg := rad_to_deg(over.dot(c[3]))
		t._check(deg > 1.5 and deg < 8.0 and absf(over.dot(c[3].orthogonal())) < 0.001, "%s, it leans the right way (%.1f degrees)" % [c[0], deg])
	for i in 120:
		b.ride(0.0, 0.0, 12.0, 0.0, DT)
	t._check(b.tilt().length() < 0.002, "and sits level again on a straight")
	b.knock(Vector3(0, 0, -1), 14.0)
	b.ride(0.0, 0.0, 0.0, 0.0, DT)
	var rocked: float = b.tilt().length()
	for i in 6:
		b.ride(0.0, 0.0, 0.0, 0.0, DT)
		rocked = maxf(rocked, b.tilt().length())
	t._check(rocked > 0.03, "a knock rocks it (%.1f degrees)" % rad_to_deg(rocked))
	b.free()

static func _dents(t: SceneTree) -> void:
	var b: Node3D = CarBody.new()
	t.root.add_child(b)
	b.setup(Cars.make("sedan80"))
	var other: Node3D = CarBody.new()
	t.root.add_child(other)
	other.setup(Cars.make("sedan80"))
	var nose := func(of: Node3D) -> float: return of._shell.mesh.get_aabb().end.z
	var before: float = nose.call(b)
	t._check(b.dent(Vector3(0, 0.65, 2.25), Vector3(0, 0, -1), 15.0) and nose.call(b) < before - 0.02, "a crash pushes the nose in (%.2f m)" % (before - nose.call(b)))
	t._check(is_equal_approx(nose.call(other), before), "on that car only")
	for i in 20:
		b.dent(Vector3(0, 0.65, 2.25), Vector3(0, 0, -1), 25.0)
	t._check(b.dents() == CarBody.DENTS and nose.call(b) > before - 1.2, "it is never crumpled away (%.2f m)" % (before - nose.call(b)))
	b.free()
	other.free()

static func _sounds(t: SceneTree) -> void:
	for n in ["crunch", "glass", "door"]:
		var s := CrashFx.sound(n)
		var loud := 0
		for i in range(0, s.data.size(), 2):
			loud = maxi(loud, absi(s.data.decode_s16(i)))
		t._check(loud > 6000 and s.get_length() < 1.0, "there is a sound for '%s' (%d, %.1f s)" % [n, loud, s.get_length()])
	var last := DrivableCar.revs(0.0)
	var changes := 0
	for i in 280:
		var r := DrivableCar.revs(i * 0.1)
		changes += 1 if r < last - 0.1 else 0
		last = r
	t._check(changes == 3 and last < 1.8, "the engine climbs through four gears")

static func _ground(t: SceneTree, at: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = Vector3(400, 1, 400)
	cs.shape = s
	b.add_child(cs)
	t.root.add_child(b)
	b.global_position = at + Vector3(0, -0.5, 0)
	return b

static func _driving(t: SceneTree) -> void:
	var at := Vector3(2000, 0, 0)
	var made: Array[Node] = [_ground(t, at)]
	var c: Node3D = DrivableCar.new()
	c.model = Cars.make("sedan80")
	c.position = at
	t.root.add_child(c)
	c.set_physics_process(false)
	await t.physics_frame
	await t.physics_frame
	# How fast it comes round at a pace, in degrees a second.
	var turn := func(pace: float, handbrake: bool) -> float:
		c.velocity = c.global_basis.z * pace
		c._steer = 0.0
		for i in 12:
			c.drive_input(0.4, 1.0, handbrake, DT)
		var from: float = c.rotation.y
		for i in 12:
			c.drive_input(0.4, 1.0, handbrake, DT)
		return rad_to_deg(absf(angle_difference(from, c.rotation.y))) / (12 * DT)
	var slow: float = turn.call(6.0, false)
	var town: float = turn.call(10.0, false)
	var fast: float = turn.call(22.0, false)
	t._check(slow > 55.0 and town > 60.0, "at a town pace it still turns in its own street (%.0f and %.0f degrees a second)" % [slow, town])
	t._check(fast > 25.0 and fast < 50.0, "at 49 mph only gently (%.0f degrees a second; it was 120)" % fast)
	t._check(rad_to_deg(c.body.tilt().y) > 4.0, "leaning well over (%.1f degrees)" % rad_to_deg(c.body.tilt().y))
	c.velocity = c.global_basis.z * 15.0
	for i in 20:
		c.drive_input(0.0, 1.0, true, DT)
	var side: float = absf(c.velocity.dot(c.global_basis.x))
	t._check(side > 3.0, "the handbrake lets the back go (%.1f m/s sideways)" % side)
	for i in 60:
		c.drive_input(0.3, 0.0, false, DT)
	t._check(absf(c.velocity.dot(c.global_basis.x)) < 0.5, "and it is caught again within a second")
	var hits := []
	c.jolted.connect(func(h): hits.append(h))
	var health: float = c.health
	c.knocked(Vector3(0, 0, -1), 4.0)
	t._check(c.body.dents() == 0 and hits == [4.0], "a light knock leaves no dent")
	c.knocked(Vector3(0, 0, -1), 14.0)
	t._check(c.body.dents() == 1 and c.health == health, "a hard one does; what it costs is counted elsewhere")
	var cam: Camera3D = CarCamera.new()
	t.root.add_child(cam)
	cam.follow(c)
	c.jolted.emit(14.0)
	t._check(cam._shake > 0.6, "and the view shakes")
	cam.free()
	c.free()
	for m in made:
		m.free()

## The view waits where it was until they sit, and only then comes round behind, the short way.
static func _view_waits(t: SceneTree) -> void:
	var c: Node3D = DrivableCar.new()
	t.root.add_child(c)
	c.set_physics_process(false)
	c.global_position = Vector3(2700, 0, 0)
	var cam: Camera3D = CarCamera.new()
	t.root.add_child(cam)
	cam.current = true
	var was := Transform3D(Basis(), Vector3(2700, 2, 0) + Vector3(0.5, 0, 6)).looking_at(Vector3(2700, 1, 0))
	cam.follow(c, was, 0.9)
	var strayed := 0.0
	for i in 52:
		cam._process(DT)
		strayed = maxf(strayed, cam.global_position.distance_to(was.origin))
	t._check(strayed < 0.01, "the view stays put while they get in (%.2f m)" % strayed)
	var turned := 0.0
	var last := atan2(cam.global_position.x - 2700.0, cam.global_position.z)
	for i in 70:
		cam._process(DT)
		var now := atan2(cam.global_position.x - 2700.0, cam.global_position.z)
		turned += absf(angle_difference(last, now))
		last = now
	t._check(cam.global_position.z < -5.0 and turned < PI + 0.05, "then comes round behind the short way (%.0f degrees)" % rad_to_deg(turned))
	cam.free()
	c.free()

static func _in_and_out(t: SceneTree) -> void:
	var at := Vector3(2600, 0, 0)
	var ground := _ground(t, at)
	var c: Node3D = DrivableCar.new()
	c.model = Cars.make("sedan88")
	c.position = at
	t.root.add_child(c)
	var p: Node3D = Player.new()
	p.position = at + Vector3(1.9, 0.05, 0)
	t.root.add_child(p)
	p.set_process(false)
	await t.physics_frame
	await t.physics_frame
	t._check(p.enter_car(c) and p._boarding != null, "getting in has a move of its own")
	Input.action_press("move_forward")
	t._check(p.drive_controls() == [0.0, 0.0, true], "no driving off before sitting")
	var frames := 0
	var roof: float = Cars.about(c.model).floor + Cars.about(c.model).room
	var sk: Skeleton3D = p._model.find_children("*", "Skeleton3D", true, false)[0]
	var through := 0.0  # meters a head was above the roof while it was under it
	var wide := 0.0
	while p._boarding != null and frames < 200:
		p._climb_in(DT)
		c.body._process(DT)
		p._seat_visual()
		Art.anim_player(p._model).advance(DT)
		var head: Vector3 = c.seen_transform().affine_inverse() * (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("head"))).origin
		if absf(head.x) < 0.6:
			through = maxf(through, head.y + 0.12 - roof)
		wide = maxf(wide, c.body.door_open(1.0))
		frames += 1
	t._check(wide == 1.0 and through <= 0.0, "through the open door, with the head never through the roof (%.2f m over it)" % through)
	for i in 60:
		c.body._process(DT)
	t._check(c.body.door_open(1.0) == 0.0 and c.body._doors.is_empty(), "the door is shut behind them, and the car in one piece again")
	t._check(frames * DT < 1.05 and Art.anim_player(p._model).current_animation == "sit_drive" and p.drive_controls()[0] == 1.0, "sitting, with the pedals answering, after %.2f s" % (frames * DT))
	Input.action_release("move_forward")
	for spot in [[Vector3(-0.4, 0, 3.2), 1.4], [Vector3(0.6, 0, -3.4), 1.4], [Vector3(-1.9, 0, 0), 1.3]]:
		var b = Boarding.into(c, p._model, spot[0], 0.0)
		t._check(b.total() <= spot[1], "from %s it takes %.2f s" % [spot[0], b.total()])
	t._check(Boarding.out_of(c, p._model, 1.0).total() <= 1.05, "and getting out about a second")
	t._check(p.exit_car() and Art.anim_player(p._model).current_animation == "sit_drive" and p.global_position.distance_to(at) > 1.2 and p._rising > 0.5, "and out again beside it, from the seat")
	for i in 3:
		p._physics_process(1.0 / 60.0)
	t._check(Art.anim_player(p._model).current_animation == "sit_drive" and p._model.position.y == 0.0, "they stay seated until the door is open")
	frames = 0
	var seen: Vector3 = p._visual.global_position
	var jump := 0.0
	while p._boarding != null and frames < 200:
		p._step_out(DT, p.global_position)
		jump = maxf(jump, p._visual.global_position.distance_to(seen) if frames > 0 else 0.0)
		seen = p._visual.global_position
		frames += 1
	t._check(frames * DT < 2.0 and jump < 0.12 and p._visual.global_position.distance_to(p.global_position) < 0.05, "on their feet where they stand after %.2f s, without a jump (%.2f m in a step)" % [frames * DT, jump])
	# The car stands on its wheels, not in the ground.
	for i in 30:
		await t.physics_frame
	c._process(1.0)
	t._check(c.is_on_floor() and absf(c.seen_transform().origin.y) < 0.02, "the wheels stand on the ground (%.2f m)" % c.seen_transform().origin.y)
	# A car that is gone while they get out of it leaves them standing.
	p.global_position = c.global_position + Vector3(1.9, 0.15, 0)
	t._check(p.enter_car(c), "in once more")
	while p._boarding != null:
		p._climb_in(DT)
	t._check(p.exit_car() and p._boarding != null, "and on the way out")
	c.free()
	p._step_out(DT, p.global_position)
	t._check(p._boarding == null, "the car gone from under them: on their feet")
	# A landing is never drawn in the ground.
	p.global_position = at + Vector3(0, 1.2, 0)
	p.velocity = Vector3(0, -5.0, 0)
	var lowest := INF
	for i in 40:
		await t.physics_frame
		lowest = minf(lowest, p._tick_to.y)
	t._check(p.is_on_floor() and lowest > -0.02, "down from a jump the feet stay on the ground (%.3f m)" % lowest)
	p.free()
	ground.free()
