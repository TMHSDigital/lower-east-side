extends StaticBody3D
## What a parked car is solid with. One that is hit rocks on its springs and keeps the dent, like
## the player's car and those in traffic (car_body.gd). Until then it is the plain model, which
## costs nothing more: the springs are put under it at the first knock.

const CarBody := preload("res://scripts/vehicles/car_body.gd")
const HALF := Vector2(0.95, 2.2)  # a car's half width and half length
const ROCKS := 3.0  # seconds after a knock until it stands still again

var car: Node3D  # the model (cars.gd's make()), anywhere in the tree
var chassis: Node3D  # vehicles/car_body.gd, once it has been hit
var _rocks := 0.0

func _ready() -> void:
	add_to_group("parked_bodies")
	set_physics_process(false)

## Somebody drove into it at `hard` m/s, throwing it `way`, and met it `at`.
func struck(way: Vector3, hard: float, at := Vector3.INF) -> void:
	if car == null:
		return
	if chassis == null:
		_put_on_springs()
	var local := global_basis.inverse() * Vector3(way.x, 0.0, way.z).normalized()
	chassis.knock(local, hard)
	if hard >= CarBody.DENTS_FROM:
		chassis.dent(CarBody.struck_at(local, HALF, to_local(at) if at != Vector3.INF else at), local, hard)
	_rocks = ROCKS
	set_physics_process(true)
	chassis.set_process(true)

## A shot let the air out of tire `k`.
func burst(k: int) -> bool:
	if car == null:
		return false
	if chassis == null:
		_put_on_springs()
	if not chassis.flatten(k):
		return false
	chassis.knock(Vector3(0.0, 0.0, 0.3), 2.0)
	_rocks = ROCKS
	set_physics_process(true)
	chassis.set_process(true)
	return true

## Where its tires are, for a shot (vehicles/tires.gd); [] while it isn't at the curb.
func wheels_at() -> Array:
	if car == null or collision_layer == 0 or not is_visible_in_tree():
		return []
	if chassis != null:
		return chassis.wheels_at()
	var about: Dictionary = CarBody.Cars.about(car)
	return [car.global_transform, about.wheels] if car.has_meta("car") and about.has("wheels") else []

func _put_on_springs() -> void:
	var up := car.get_parent()
	var stood := car.transform
	up.remove_child(car)
	car.transform = Transform3D.IDENTITY
	chassis = CarBody.new()
	chassis.transform = stood
	up.add_child(chassis)
	chassis.setup(car)
	# The wheels are meshes of their own now: seen from as far, and as dark, as the rest.
	var like := CarBody._mesh_of(car)
	if like:
		for hub in chassis._wheels:
			for mi: MeshInstance3D in hub.get_children():
				mi.visibility_range_end = like.visibility_range_end
				mi.cast_shadow = like.cast_shadow

func _physics_process(delta: float) -> void:
	_rocks -= delta
	if _rocks > 0.0:
		chassis.ride(0.0, 0.0, 0.0, 0.0, delta)
		return
	chassis.settle()
	chassis._process(0.0)
	chassis.set_process(false)
	set_physics_process(false)

## The car's model once more, dents and all.
func copy_model() -> Node3D:
	return chassis.copy_model() if chassis != null else car.duplicate() as Node3D if car != null else null

## As good as new.
func mend() -> void:
	if chassis != null:
		chassis.mend()
