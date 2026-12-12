extends Node
## Keeps the number of cops on foot in line with the heat level: once a second it
## sends extra cops away (farthest first) or brings one in near the player.

const Cop := preload("res://scripts/cop.gd")

var player: CharacterBody3D
var city: Node3D  # cops are added here
var places  # placement.gd, set once the city is built
var verbose := false  # print each spawn (the autotest reads it)

var _t := 0.0

func _physics_process(delta: float) -> void:
	_t += delta
	if _t > 1.0:
		_t = 0.0
		_process_cops()

func _process_cops() -> void:
	var want: int = [0, 0, 2, 4][GameState.heat_level()]
	var cops := get_tree().get_nodes_in_group("cops")
	if cops.size() > want:
		cops.sort_custom(func(a, b): return a.global_position.distance_to(player.global_position) > b.global_position.distance_to(player.global_position))
		for i in cops.size() - want:
			cops[i].queue_free()
	elif cops.size() < want and places != null and not places.street_samples.is_empty():
		var samples: Array = places.street_samples
		var pp := Vector2(player.global_position.x, player.global_position.z)
		var spot = _cop_spot_in(pp, player.global_position, samples)
		if spot != null:
			var cop := Cop.new()
			cop.target = player
			city.add_child(cop)
			cop.global_position = Vector3(spot.x, 1.0, spot.y)
			GameState.toast.emit("Police on the block.")
			if verbose:
				print("cop spawn dist=%.1f" % spot.distance_to(pp))

func _cop_spot_in(pp: Vector2, player_pos: Vector3, samples: Array) -> Variant:
	# Filter by distance once instead of guessing random samples: only a few
	# percent of the street points sit in the ring, so repeated draws could
	# miss it for seconds. Prefer points with a clear line of sight, so the cop
	# walks into view down your street, then any open point in the 18-70 m
	# ring, then the nearest open point beyond 18 m.
	var ring: Array = []
	var visible: Array = []
	var nearest = null
	var nearest_d := INF
	for s in samples:
		var p: Vector2 = s.p
		if not _is_open(p):
			continue
		var d: float = p.distance_to(pp)
		if d > 18.0 and d < 70.0:
			ring.append(p)
			if _can_see(p, player_pos):
				visible.append(p)
		elif d > 18.0 and d < nearest_d:
			nearest = p
			nearest_d = d
	if not visible.is_empty():
		return visible[randi() % visible.size()]
	if not ring.is_empty():
		return ring[randi() % ring.size()]
	return nearest

func _is_open(p: Vector2) -> bool:
	return places != null and places.is_open(p)

func _can_see(from: Vector2, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(Vector3(from.x, 1.5, from.y), to + Vector3(0, 0.5, 0))
	q.exclude = [player.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_ray(q).is_empty()
