extends RefCounted
## Who stands between the camera and the player goes faint (see_through.gd) and comes back whole:
## smoothly, without flickering, their shadow and anybody else's looks untouched. So do cars
## (see_past_cars.gd), which never push the camera; walls still do.

const GROUP := "see_through"
const SeeThrough := preload("res://scripts/see_through.gd")
const SeePastCars := preload("res://scripts/see_past_cars.gd")
const CarCamera := preload("res://scripts/vehicles/car_camera.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const Cars := preload("res://scripts/cars.gd")
const STEP := 1.0 / 60.0

## A player with just what see_through.gd asks for.
class Stub extends Node3D:
	var _cam: Camera3D
	var vehicle: Node3D

static func run(t: SceneTree) -> void:
	_hides(t)
	_comes_and_goes(t)
	_wall_behind(t)
	await _walls(t)
	await _vans(t)
	t._finished.append(GROUP)

## With a wall right behind the player the camera has hardly any room. It comes beside them: you see
## them to one side and the street ahead, it hardly looks further down, and it turns calmly.
static func _wall_behind(t: SceneTree) -> void:
	var P = load("res://scripts/player.gd")
	t._check(P.tightness(0.3) == 1.0 and P.tightness(P.ARM_LENGTH) == 0.0, "the camera comes beside you only with a wall behind")
	var p: CharacterBody3D = P.new()
	t.root.add_child(p)
	p.set_process(false)
	p.set_physics_process(false)
	p.global_position = Vector3(7100, 0, 7100)
	var was := t.root.get_camera_3d()
	p._cam.make_current()
	p._arm_ready = false
	var cam: Camera3D = p._cam
	var place := func(behind: float, frames: int) -> Array:  # the fastest turn, degrees a second, and the lowest look
		var fastest := 0.0
		var lowest := 0.0
		for i in frames:
			var last := cam.global_basis.get_rotation_quaternion()
			p._cam_dist = behind
			p._place_camera(STEP, p.global_position)
			fastest = maxf(fastest, rad_to_deg(last.angle_to(cam.global_basis.get_rotation_quaternion())) / STEP)
			lowest = maxf(lowest, rad_to_deg(asin(cam.global_basis.z.y)))
		return [fastest, lowest]
	place.call(4.5, 60)
	for behind: float in [0.1, 0.4, 0.8, 4.5, 0.1, 4.5]:
		var how: Array = place.call(behind, 120)
		t._check(how[0] <= 120.0, "to %.1f m behind you the view turns calmly (%.0f degrees a second)" % [behind, how[0]])
		t._check(how[1] <= 28.0, "and looks down by no more than 28 degrees (%.0f)" % how[1])
		var all := true
		for at in [Vector3(0, 0, -5), Vector3(0, 1.8, -5), Vector3(1, 0, -10), Vector3(1, 1.8, -10), Vector3(-1, 0, -10), Vector3(-1, 1.8, -10)]:
			all = all and cam.is_position_in_frustum(p.global_position + at)
		t._check(all, "with %.1f m behind you people 5 and 10 m ahead are in the picture from head to foot" % behind)
		var head: Vector3 = p._visual.global_position + Vector3(0, 1.7, 0)
		var shoulders: Vector3 = p._visual.global_position + Vector3(0, 1.4, 0)
		t._check(p._visual.visible and cam.is_position_in_frustum(head) and cam.is_position_in_frustum(shoulders), "and so are your own head and shoulders")
		if behind < 1.0:
			t._check(absf(_spot(cam, head).x - 0.5) > 0.15, "to one side (%.2f)" % _spot(cam, head).x)
	# Looking around still works there: the view follows as far as the mouse goes.
	place.call(0.1, 120)
	var yaw := cam.global_rotation.y
	p._pivot.rotation.y += 0.5
	p._tilt(-0.3)
	var up := cam.global_rotation.x
	place.call(0.1, 1)
	t._check(absf(wrapf(cam.global_rotation.y - yaw, -PI, PI) - 0.5) < 0.05 and absf(cam.global_rotation.x - up - 0.3) < 0.05, "the mouse turns and tilts the view there too")
	p._pivot.rotation.y = 0.0
	p._tilt(0.3)
	p._aim_blend = 1.0
	for behind: float in [0.1, 0.4, 0.8, 1.4, 4.5]:
		place.call(behind, 120)
		var held: Vector3 = p._visual.global_position + Vector3(0.1, 1.4, -0.55)
		t._check(p._visual.visible and cam.is_position_in_frustum(held), "with %.1f m behind you, you see yourself aim" % behind)
		t._check(cam.global_basis.z.angle_to(p._pivot.global_basis * p._arm.basis.z) < 0.01, "straight ahead")
	if was != null:
		was.make_current()
	p.free()

## Real walls: backing up to one, rounding a shop's corner, running into an inner corner, and aiming there.
static func _walls(t: SceneTree) -> void:
	var o := Vector3(7300, 0, 7300)
	var walls := Node3D.new()
	t.root.add_child(walls)
	# A front along x with its corner at x 0 (it goes on to the left), and 20 m on one with a wall at its right.
	for box in [[Vector3(-10, 3, 0.5), Vector3(20, 6, 1)], [Vector3(10, 3, 20.5), Vector3(20, 6, 1)], [Vector3(20.5, 3, 13), Vector3(1, 6, 16)]]:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = box[1]
		body.add_child(shape)
		walls.add_child(body)
		body.global_position = o + box[0]
	var p: CharacterBody3D = load("res://scripts/player.gd").new()
	t.root.add_child(p)
	p.set_process(false)
	p.set_physics_process(false)
	var was := t.root.get_camera_3d()
	p._cam.make_current()
	await t.physics_frame
	await t.physics_frame
	for way in [["backing up to a wall", Vector3(-6, 0, -2.8), Vector3(-6, 0, -0.36)], ["rounding a shop's corner", Vector3(4, 0, -0.36), Vector3(-3, 0, -0.36)],
			["running into an inner corner", Vector3(14, 0, 19.64), Vector3(19.64, 0, 19.64)], ["running out of it", Vector3(19.64, 0, 19.64), Vector3(14, 0, 19.64)]]:
		_go_there(t, p, o + way[1], o + way[2], way[0])
	t._check(absf(p._turned.x) < deg_to_rad(28.0), "with a wall behind, straight ahead is less than 28 degrees off the middle (%.0f)" % rad_to_deg(absf(p._turned.x)))
	# Aiming with a wall behind and one beside you.
	for at in [Vector3(-6, 0, -0.36), Vector3(19.64, 0, 19.64)]:
		p._aim_blend = 0.0
		_go(p, o + at, Vector3.ZERO, 60)
		p._aim_blend = 1.0
		_go(p, o + at, Vector3.ZERO, 60)
		var me: Vector3 = p._visual.global_position
		for part in [["head", Vector3(0, 1.65, 0)], ["left shoulder", Vector3(-0.2, 1.42, 0)], ["right shoulder", Vector3(0.2, 1.42, 0)], ["gun", Vector3(0.1, 1.45, -0.6)]]:
			var spot := _spot(p._cam, me + part[1])
			t._check(p._visual.visible and Rect2(0.04, 0, 0.92, 1).has_point(spot) and spot.distance_to(Vector2(0.5, 0.5)) > 0.06,
				"aiming with walls round you, your %s is in the picture, off the crosshair (%.2f, %.2f)" % [part[0], spot.x, spot.y])
	if was != null:
		was.make_current()
	p.free()
	walls.free()

## Where something is in a picture of 16 to 9, 0 to 1 across and down; the test's own is square.
static func _spot(cam: Camera3D, at: Vector3) -> Vector2:
	var l := cam.global_transform.affine_inverse() * at
	if l.z >= -0.05:
		return Vector2(-9, -9)
	var half := tan(deg_to_rad(cam.fov * 0.5))
	return Vector2(0.5 + l.x / -l.z / half / (16.0 / 9.0) * 0.5, 0.5 - l.y / -l.z / half * 0.5)

## Puts the player at `at`, moving at `speed`, for some frames of the camera.
static func _go(p: CharacterBody3D, at: Vector3, speed: Vector3, frames: int) -> void:
	p.global_position = at
	p.velocity = speed
	p._arm_ready = true
	for i in frames:
		p._arm.notification(Node.NOTIFICATION_INTERNAL_PHYSICS_PROCESS)
		p._place_camera(STEP, at)

## Runs from one place to the other: you stay in the picture, clear of the minimap, and the view turns calmly.
static func _go_there(t: SceneTree, p: CharacterBody3D, from: Vector3, to: Vector3, what: String) -> void:
	p._arm_ready = false
	p._cam_dist = p.ARM_LENGTH
	var speed := (to - from).normalized() * 4.5
	_go(p, from, Vector3.ZERO, 90)
	var gone := 0
	var off := 0
	var fastest := 0.0
	var leap := 0.0
	var at := from
	for i in 150:
		var last: Transform3D = p._cam.global_transform
		var was := at
		at = at.move_toward(to, 4.5 * STEP)
		_go(p, at, speed if at != to else Vector3.ZERO, 1)
		var head: Vector3 = p._visual.global_position + Vector3(0, 1.65, 0)
		var spot := _spot(p._cam, head)
		if not Rect2(0, 0, 1, 1).has_point(spot) or spot.x < 0.175 and spot.y > 0.67:
			gone += 1
		if not p._visual.visible:
			off += 1
		fastest = maxf(fastest, rad_to_deg(last.basis.get_rotation_quaternion().angle_to(p._cam.global_basis.get_rotation_quaternion())) / STEP)
		leap = maxf(leap, ((p._cam.global_position - at) - (last.origin - was)).length())
	t._check(gone == 0, "%s, your head stays in the picture and off the minimap (gone for %d frames)" % [what, gone])
	t._check(off == 0, "%s, you never blink out (%d frames)" % [what, off])
	t._check(fastest <= 120.0, "%s, the view turns by no more than 120 degrees a second (%.0f)" % [what, fastest])
	t._check(leap < 1.2, "%s, the camera does not leap (%.1f m in a frame)" % [what, leap])

static func _hides(t: SceneTree) -> void:
	var eye := Vector3(0, 2.3, 3.5)
	var me := Vector3.ZERO
	t._check(SeeThrough.hides(eye, me, Vector3(0, 0, 1.5)), "somebody in the line of sight hides the player")
	t._check(SeeThrough.hides(eye, me, Vector3(0.1, 0, 2.6)), "and so does somebody close to the camera")
	t._check(not SeeThrough.hides(eye, me, Vector3(0, 0, -1.0)), "nobody behind the player")
	t._check(not SeeThrough.hides(eye, me, Vector3(1.1, 0, 0.1)) and not SeeThrough.hides(eye, me, Vector3(1.1, 0, 1.5)), "nor beside them")
	t._check(not SeeThrough.hides(eye, me, Vector3(0, 0, 4.5)), "nor behind the camera")
	t._check(not SeeThrough.hides(eye, me, Vector3(0, 0, 2.6), SeeThrough.LYING), "nor somebody on the ground under it")
	var aim := Vector3(0.6, 1.7, 2.0)  # over the right shoulder
	t._check(not SeeThrough.hides(aim, me, Vector3(0.6, 0, -3.0)), "nor the one they aim at")

static func _comes_and_goes(t: SceneTree) -> void:
	var p := Stub.new()
	t.root.add_child(p)
	p.position = Vector3(7000, 0, 7000)
	p._cam = Camera3D.new()
	p.add_child(p._cam)
	p._cam.position = Vector3(0, 2.3, 3.5)
	var was := t.root.get_camera_3d()
	p._cam.make_current()
	var s: Node = SeeThrough.new()
	p.add_child(s)
	s.set_process(false)
	var guy := Node3D.new()
	t.root.add_child(guy)
	var f := load("res://scripts/crowd.gd").person("Male_Adult_18") as Node3D
	guy.add_child(f)
	var body: MeshInstance3D = f.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.name != "ContactShadow")[0]
	var shadow: MeshInstance3D = f.find_child("ContactShadow", true, false)
	guy.global_position = p.position + Vector3(0, 0, 1.5)
	var most := 0.0
	var last := 0.0
	for i in 60:
		s._process(STEP)
		most = maxf(most, absf(body.transparency - last))
		last = body.transparency
	t._check(is_equal_approx(last, SeeThrough.FAINT) and most < 0.15, "somebody in the way goes faint, not all at once (%.2f, %.2f a frame at most)" % [last, most])
	t._check(shadow.transparency == 0.0 and shadow.material_overlay == null and body.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "their shadows stay as they were")
	# In and out of the way five times a second: they stay faint.
	var least := 1.0
	for i in 120:
		guy.global_position = p.position + Vector3(0.0 if i / 6 % 2 == 0 else 1.2, 0, 1.5)
		s._process(STEP)
		least = minf(least, body.transparency)
	t._check(is_equal_approx(least, SeeThrough.FAINT), "at the edge nobody flickers (%.2f)" % least)
	guy.global_position = p.position + Vector3(3, 0, 1.5)
	for i in 90:
		s._process(STEP)
	t._check(body.transparency == 0.0 and body.material_overlay == null and s._faint.is_empty(), "out of the way they are whole again")
	guy.global_position = p.position + Vector3(0, 0, 1.5)
	for i in 30:
		s._process(STEP)
	p.vehicle = guy  # got into a car
	for i in 90:
		s._process(STEP)
	t._check(body.transparency == 0.0, "nor does anybody stay faint when the player gets into a car")
	p.vehicle = null
	for i in 30:
		s._process(STEP)
	guy.free()
	s._process(STEP)
	t._check(s._faint.is_empty(), "somebody who is gone is forgotten")
	if was != null:
		was.make_current()
	p.free()

## A van as they stand at the curb (dressing.gd), or in traffic.
class Van extends StaticBody3D:
	var car: Node3D
	var model_holder: Node3D

static func _van(t: SceneTree, at: Vector3, group: String, layer: int) -> Van:
	var v := Van.new()
	v.car = Cars.make("van92")
	v.model_holder = v.car
	v.add_child(v.car)
	v.add_to_group(group)
	v.collision_layer = layer
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(2.0, 2.2, 5.4)
	shape.position.y = 1.1
	v.add_child(shape)
	t.root.add_child(v)
	v.global_position = at
	return v

static func _thin(v: Van) -> float:
	return v.car.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.name != "Under")[0].transparency

## A van between the camera and you, or your car (#129): the camera stays where it is and the van
## goes faint, parked or in traffic, smoothly and without flickering. Behind a wall it still comes closer.
static func _vans(t: SceneTree) -> void:
	var o := Vector3(7500, 0, 7500)
	var was := t.root.get_camera_3d()
	var p: CharacterBody3D = load("res://scripts/player.gd").new()
	t.root.add_child(p)
	p.set_process(false)
	p.set_physics_process(false)
	p.global_position = o
	p._cam.make_current()
	var s: Node = p.get_node("SeePastCars")
	s.set_process(false)
	for kind in [["parked_bodies", DrivableCar.DRESSED], ["parked_bodies", DrivableCar.PARKED_LAYER], ["traffic", 1]]:
		var v := _van(t, o + Vector3(0, 0, 2.6), kind[0], kind[1])
		v.rotation.y = PI * 0.5
		s._passed_t = 0.0
		s._physics_process(STEP)
		for i in 3:
			await t.physics_frame
		_go(p, o, Vector3.ZERO, 60)
		var most := 0.0
		var last := 0.0
		for i in 60:
			s._process(STEP)
			most = maxf(most, absf(_thin(v) - last))
			last = _thin(v)
		var what := "on foot, a van %s (layer %d)" % ["in traffic" if kind[0] == "traffic" else "at the curb", kind[1]]
		t._check(p._arm.get_hit_length() > p.ARM_LENGTH - 0.1, "%s doesn't push the camera (%.1f m back)" % [what, p._arm.get_hit_length()])
		t._check(is_equal_approx(last, SeePastCars.FAINT) and most < 0.2, "%s goes faint, not all at once (%.2f, %.2f a frame at most)" % [what, last, most])
		# In and out of the way five times a second.
		var least := 1.0
		for i in 90:
			v.global_position = o + Vector3(0 if i / 6 % 2 == 0 else 9, 0, 2.6)
			if i % 6 == 0:
				await t.physics_frame
				await t.physics_frame
			s._process(STEP)
			least = minf(least, _thin(v))
		t._check(is_equal_approx(least, SeePastCars.FAINT), "%s doesn't flicker (%.2f)" % [what, least])
		v.global_position = o + Vector3(0, 0, -3.5)  # behind you, seen from the camera
		await t.physics_frame
		await t.physics_frame
		for i in 90:
			s._process(STEP)
		t._check(_thin(v) == 0.0 and s._faint.is_empty(), "%s is whole again once out of the way" % what)
		v.free()
		s._process(STEP)
	# In the car: a van behind it, then a wall.
	var c: Node3D = DrivableCar.new()
	c.model = Cars.make("sedan88")
	t.root.add_child(c)
	c.set_physics_process(false)
	c.global_position = o
	var cam: Camera3D = CarCamera.new()
	t.root.add_child(cam)
	cam.follow(c)
	cam.current = true
	p.vehicle = c
	p._car_cam = cam
	var back := Vector3.ZERO  # where the camera is, seen from the car
	for i in 120:
		cam._process(STEP)
	var free_at: Vector3 = cam.global_position
	back = Vector3(0, 0, 4.6 * signf(free_at.z - o.z))
	var v := _van(t, o + back, "parked_bodies", DrivableCar.DRESSED)
	v.rotation.y = PI * 0.5
	for i in 3:
		await t.physics_frame
	for i in 60:
		cam._process(STEP)
		s._process(STEP)
	t._check(cam.global_position.distance_to(free_at) < 0.02, "in the car, a van behind doesn't push the camera (%.2f m)" % cam.global_position.distance_to(free_at))
	t._check(is_equal_approx(_thin(v), SeePastCars.FAINT), "but goes faint (%.2f)" % _thin(v))
	t._check(c.find_children("*", "GeometryInstance3D", true, false).all(func(g): return g.transparency == 0.0), "and your own car doesn't")
	v.remove_from_group("parked_bodies")  # now it is as good as a wall
	v.collision_layer = 1
	for i in 3:
		await t.physics_frame
	cam._process(STEP)
	t._check(cam.global_position.distance_to(o) < free_at.distance_to(o) - 1.0, "a wall brings the camera in front of it at once")
	v.free()
	await t.physics_frame
	await t.physics_frame
	var leap := 0.0
	for i in 180:
		var from: Vector3 = cam.global_position
		cam._process(STEP)
		leap = maxf(leap, from.distance_to(cam.global_position))
	t._check(leap < 0.25 and cam.global_position.distance_to(free_at) < 0.05, "and past it the camera eases back (%.2f m a frame at most)" % leap)
	# A crash at full speed: the view closes up gently, not in a frame.
	c.speed = 26.0
	for i in 240:
		cam._process(STEP)
	c.speed = 0.0
	leap = 0.0
	for i in 120:
		var from: Vector3 = cam.global_position
		cam._process(STEP)
		leap = maxf(leap, from.distance_to(cam.global_position))
	t._check(leap < 0.2, "a crash doesn't make the camera hop (%.2f m a frame at most)" % leap)
	if was != null:
		was.make_current()
	p.vehicle = null
	p._car_cam = null
	cam.free()
	c.free()
	p.free()
