extends StaticBody3D
## What stops the player where they work, buy and talk: whoever stands there and the things about
## them. On a layer of its own that only the player looks at, so nothing else changes: walkers
## go by their lines, the camera and shots pass, and a car is never stopped by it: it knocks the
## things over, and who works there gets out of its way (world/knocks.gd, world/keeper.gd).
##
## The shapes stand where people have their place. Somebody who steps up to take a package
## (taker.gd) leaves theirs behind, so a hand-over pushes nobody.

const LAYER := 64
const STEPS := 32  # world/stoop.gd's, and what else is solid along the curb
const CARS := 4  # the parked cars that can be taken (car_target.gd), solid since #138
const PERSON := 0.3  # meters: half as wide as a person
const BODY := 0.35  # and the player (player.gd)
const FAR := 3.0  # meters: as far as somebody caught inside is moved

func _init() -> void:
	name = "Solid"
	collision_layer = LAYER
	collision_mask = 0

## Somebody who stands at `at`. Round on top, so that nobody comes to stand on their head.
func person(at: Vector3) -> void:
	var c := CapsuleShape3D.new()
	c.radius = PERSON
	c.height = 1.8
	_add(c, at + Vector3(0, 0.9, 0))

## Something `size` large that stands on the ground, its middle over `at`, turned by `turn` degrees.
func block(at: Vector3, size: Vector3, turn := 0.0) -> void:
	var b := BoxShape3D.new()
	b.size = size
	_add(b, at + Vector3(0, size.y * 0.5, 0), turn)

func _add(shape: Shape3D, at: Vector3, turn := 0.0) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = at
	cs.rotation.y = deg_to_rad(turn)
	add_child(cs)

## There or not: somebody who isn't about yet is in nobody's way.
func stand(on: bool) -> void:
	collision_layer = LAYER if on else 0

## Moves a player who is caught inside one (a save from before it was solid, somebody who turns up
## where they stand) to the nearest spot with room, on this side of the walls.
static func let_out(player: CharacterBody3D) -> void:
	var at := player.global_position
	for i in 2:  # until what is new counts; the physics may have put them on top of it meanwhile
		await player.get_tree().physics_frame
		if not is_instance_valid(player) or not player.is_inside_tree():
			return
	if player.get("vehicle") != null or _room(player, at, BODY - 0.05, LAYER | STEPS | CARS):
		return
	var spot = free_spot(player, at)
	if spot != null:
		player.global_position = spot
		player.velocity = Vector3.ZERO

## The nearest spot to `at` where the player has room, or null.
static func free_spot(player: CharacterBody3D, at: Vector3) -> Variant:
	var space := player.get_world_3d().direct_space_state
	var up := Vector3(0, 1.0, 0)
	for ring in range(1, int(FAR / 0.15) + 1):
		for i in 24:
			var to := at + Vector3(ring * 0.15, 0, 0).rotated(Vector3.UP, i * TAU / 24)
			if _room(player, to, BODY + 0.02, player.collision_mask) \
					and space.intersect_ray(PhysicsRayQueryParameters3D.create(at + up, to + up, 1, [player.get_rid()])).is_empty():
				return to
	return null

static func _room(player: CharacterBody3D, at: Vector3, radius: float, mask: int) -> bool:
	var c := CapsuleShape3D.new()
	c.radius = radius
	c.height = 1.65
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = c
	q.transform = Transform3D(Basis(), at + Vector3(0, 0.15 + 0.825, 0))
	q.collision_mask = mask
	q.exclude = [player.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()
