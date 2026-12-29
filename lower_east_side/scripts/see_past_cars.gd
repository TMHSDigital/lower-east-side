extends Node
## A parked van, a truck in traffic or any other car between the camera and the player, or the car
## they drive, goes faint, as people do (see_through.gd). The camera itself never makes way for a
## car: it would hop back and forth along every row of them. A child of the player (player.gd), it
## looks each frame after the camera has been placed.

const Art := preload("res://scripts/art.gd")
const EnterExit := preload("res://scripts/vehicles/enter_exit.gd")

const FAINT := 0.8  # how far they go: 1 would be out of sight
const GOING := 0.15  # seconds to get there...
const COMING := 0.4  # ...and back
const STAY := 0.5  # seconds they stay faint once out of the way, so none flickers at the edge
const NEEDED := 2  # points of what should be seen that one hides before it goes faint
const CARS := 1 | EnterExit.DrivableCar.PARKED_LAYER | EnterExit.DrivableCar.DRESSED  # the layers they are on
const AROUND := 0.6  # meters round the line of sight in which cars are looked for
const MOST := 24
## What should be seen: of the car they drive, and of someone on foot, from the ground up.
const OF_CAR: Array[Vector3] = [Vector3(0, 1.25, 0), Vector3(0, 0.9, -1.9), Vector3(0.8, 0.7, 2.0), Vector3(-0.8, 0.7, 2.0), Vector3(0.8, 0.7, -2.0), Vector3(-0.8, 0.7, -2.0)]
const OF_ONE: Array[Vector3] = [Vector3(0, 0.35, 0), Vector3(0, 0.95, 0), Vector3(0, 1.6, 0)]

static var _boxes := {}  # model id -> AABB of the whole car
var _faint := {}  # instance id of a body -> [the body, how faint 0..1, seconds it stays]
var _ball := CapsuleShape3D.new()
var _passed := []  # the cars the arm of the camera on foot goes through
var _passed_t := 0.0

func _init() -> void:
	name = "SeePastCars"
	process_priority = 51  # after see_through.gd, so that drivers go with their cars

## Whether `body` is a car, rather than a wall, a fence or a box on the sidewalk.
static func is_car(body: Object) -> bool:
	return body is Node and (body.is_in_group("parked_bodies") or body.is_in_group("traffic") or body.is_in_group("drivable"))

## The first thing between two points that may push a camera: a ray that goes on through cars.
static func wall_between(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, mask: int, but: Array[RID]) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, mask, but)
	for i in 6:
		var hit := space.intersect_ray(q)
		if hit.is_empty() or not is_car(hit.collider):
			return hit
		q.exclude = q.exclude + [hit.rid]
	return {}

## How many of `points` a box (in a car's own space, `inverse` leading there) hides from `eye`.
static func hides(eye: Vector3, points: Array, inverse: Transform3D, box: AABB) -> int:
	var from := inverse * eye
	var n := 0
	for p: Vector3 in points:
		if box.has_point(from) or box.intersects_segment(from, inverse * p) != null:
			n += 1
	return n

func _process(delta: float) -> void:
	var p := get_parent() as Node3D
	var cam := get_viewport().get_camera_3d()
	var mine: Node3D = p.get("vehicle")
	var on: bool = cam != null and p.is_visible_in_tree() and (cam == p.get("_cam") or cam == p.get("_car_cam"))
	if on:
		_look(p, mine, cam.global_position)
	for id in _faint.keys():
		var s: Array = _faint[id]
		if not is_instance_valid(s[0]):
			_faint.erase(id)
			continue
		var stays: bool = on and s[2] > 0.0 and s[0] != mine
		s[2] -= delta
		s[1] = move_toward(s[1], 1.0 if stays else 0.0, delta / (GOING if stays else COMING))
		_show(s[0], FAINT * smoothstep(0.0, 1.0, s[1]))
		if s[1] <= 0.0:
			_faint.erase(id)

## The arm that finds room for the camera on foot (player.gd) has a list of its own of what it
## goes through. Parked cars are on layers it doesn't look at.
func _physics_process(delta: float) -> void:
	_passed_t -= delta
	var arm = get_parent().get("_arm")
	if _passed_t > 0.0 or arm == null:
		return
	_passed_t = 0.25
	var cars := get_tree().get_nodes_in_group("traffic") + get_tree().get_nodes_in_group("drivable")
	var ids := cars.map(func(c): return c.get_instance_id())
	if ids == _passed:
		return
	_passed = ids
	arm.clear_excluded_objects()
	arm.add_excluded_object((get_parent() as CollisionObject3D).get_rid())
	for c: CollisionObject3D in cars:
		arm.add_excluded_object(c.get_rid())

func _look(p: Node3D, mine: Node3D, eye: Vector3) -> void:
	var at := mine if mine != null else p
	var stood: Transform3D = mine.drawn_transform() if mine != null else p.global_transform
	var points := (OF_CAR if mine != null else OF_ONE).map(func(q): return stood * q)
	var mid := stood.origin + Vector3(0, 0.9, 0)
	var line := mid - eye
	if line.length() < 0.3:
		return
	_ball.radius = AROUND
	_ball.height = line.length() + AROUND * 2.0
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _ball
	q.collision_mask = CARS
	q.exclude = [(at as CollisionObject3D).get_rid()] if at is CollisionObject3D else []
	var y := line.normalized()
	var x := y.cross(Vector3.UP if absf(y.y) < 0.99 else Vector3.RIGHT).normalized()
	q.transform = Transform3D(Basis(x, y, x.cross(y)), eye + line * 0.5)
	for hit in p.get_world_3d().direct_space_state.intersect_shape(q, MOST):
		var body: Node = hit.collider
		if body == at or not is_car(body) or not (body as Node3D).is_visible_in_tree():
			continue
		var id := body.get_instance_id()
		var been := _faint.has(id)
		var model := model_of(body)
		if model != null and hides(eye, points, model.global_transform.affine_inverse(), box_of(model)) >= (1 if been else NEEDED):
			if been:
				_faint[id][2] = STAY
			else:
				_faint[id] = [body, 0.0, STAY]

## How faint a car is now, 0 to 1.
func faintness(body: Node) -> float:
	var s = _faint.get(body.get_instance_id())
	return s[1] if s != null else 0.0

## The model (cars.gd's make()) of a car's body.
static func model_of(body: Node) -> Node3D:
	var model = body.get("car" if body.is_in_group("parked_bodies") else "model_holder" if body.is_in_group("traffic") else "model")
	return model if is_instance_valid(model) and model.is_inside_tree() else null

static func box_of(model: Node3D) -> AABB:
	var id := String(model.get_meta("car", ""))
	if id == "" or not _boxes.has(id):
		var box := Art._aabb(model, model.transform.affine_inverse()).grow(-0.06)  # not for a bumper's edge
		if id == "":
			return box
		_boxes[id] = box
	return _boxes[id]

static func _show(body: Node, much: float) -> void:
	for g: GeometryInstance3D in body.find_children("*", "GeometryInstance3D", true, false):
		if g.name != "ContactShadow" and g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			g.transparency = much
