extends RefCounted
## Placement.is_open means "no building here". Traffic cars share layer 1 with the
## buildings, and a car driving over a walker's spot used to read as a building: the
## autotest's "nobody runs into a building" failed now and then on a walker a car was
## passing (final review follow-up). Buildings still count; passing traffic doesn't.

const GROUP := "open_ground"
const Placement := preload("res://scripts/placement.gd")
const X0 := 3000.0  # far from anything else the tests build

static func run(t: SceneTree) -> void:
	var arena := Node3D.new()
	arena.name = "OpenGroundArena"
	t.root.add_child(arena)
	_body(arena, StaticBody3D.new(), Vector3(60, 1, 60), Vector3(X0, -0.5, 0))  # the ground
	_body(arena, StaticBody3D.new(), Vector3(10, 12, 10), Vector3(X0 + 20, 6, 0))  # a building
	var car := _body(arena, AnimatableBody3D.new(), Vector3(2, 1.4, 4.5), Vector3(X0, 0.7, 0))
	car.add_to_group("traffic")  # as traffic_car.gd does
	var car2 := _body(arena, AnimatableBody3D.new(), Vector3(2, 1.4, 4.5), Vector3(X0 - 10, 0.7, 0))
	car2.add_to_group("traffic")
	var other := _body(arena, AnimatableBody3D.new(), Vector3(2, 1.4, 4.5), Vector3(X0 - 20, 0.7, 0))  # not traffic: a stopped car the player left, say
	await t.physics_frame
	await t.physics_frame
	var places := Placement.new(arena.get_world_3d(), null, [])
	t._check(places.is_open(Vector2(X0 + 5, 10)), "bare ground is open")
	t._check(not places.is_open(Vector2(X0 + 20, 0)), "a building is not open")
	t._check(places.is_open(Vector2(X0, 0)), "a spot with a traffic car driving over it is still open ground")
	t._check(not places.is_open(Vector2(X0, 0), true),
		"with traffic_blocks (a cop or crew member put there), a traffic car over the spot still blocks it")
	# The player stands on the buildings' layer too (#98): a walker beside them isn't indoors.
	var player := _body(arena, CharacterBody3D.new(), Vector3(0.7, 1.8, 0.7), Vector3(X0 + 5, 0.9, 10))
	player.add_to_group("player")
	await t.physics_frame
	t._check(places.is_open(Vector2(X0 + 5, 10)), "a spot the player stands on is still open ground")
	t._check(not places.is_open(Vector2(X0 + 5, 10), true), "but nobody is put down on top of them")
	_job_crews(t, places)
	player.global_position = Vector3(X0 + 20, 12.9, 0)
	await t.physics_frame
	t._check(not places.is_open(Vector2(X0 + 20, 0)), "and the player on a roof doesn't make the building open")
	# A building under a car (not on the map, but the look-past must not hide one).
	car2.global_position = Vector3(X0 + 20, 13.0, 0)
	await t.physics_frame
	t._check(not places.is_open(Vector2(X0 + 20, 0)), "a traffic car above a building doesn't make the building open")
	t._check(not places.is_open(Vector2(X0 - 20, 0)), "a body that isn't traffic still blocks the spot")
	arena.free()
	t._finished.append(GROUP)

## Where main.gd lets a job's crew be put down: nowhere on the player, who doesn't get in
## the way of can_stand_at (a place to stand, whoever is there now).
static func _job_crews(t: SceneTree, places) -> void:
	var road := GDScript.new()
	road.source_code = "extends RefCounted\nfunc on_road(p: Vector2, _margin: float) -> bool:\n\treturn p.y > 14.0\n"
	road.reload()
	places.roads = road.new()
	var main: Node = load("res://scripts/main.gd").new()
	main._places = places
	var on_player := Vector2(X0 + 5, 10)
	t._check(main.can_stand_at(on_player) and not main.can_place_crew(on_player), "a job's crew isn't put down on top of the player")
	t._check(main.can_place_crew(Vector2(X0 + 8, 10)), "but is a few steps from them")
	t._check(not main.can_place_crew(Vector2(X0 + 5, 16)) and not main.can_place_crew(Vector2(X0 + 20, 0)), "and never on a street or in a building")
	main.free()

static func _body(parent: Node3D, b: CollisionObject3D, size: Vector3, at: Vector3) -> CollisionObject3D:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	parent.add_child(b)
	b.global_position = at
	return b
