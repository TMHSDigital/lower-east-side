extends Node
## Keeps the number of cops on foot in line with the heat level: once a second it
## sends extra cops away (farthest first) or brings one in near the player. It also
## runs the one patrol car (patrol_car.gd): puts it on the streets once traffic is
## driving, brings it back near the player if it wanders off, and while you're
## Wanted or worse has it pull over and let the next cop out at the curb, instead
## of the cop walking in from the ring.

const Cop := preload("res://scripts/cop.gd")
const PatrolCar := preload("res://scripts/patrol_car.gd")
const PATROL_FAR := 170.0  # metres: further than this the patrol car is brought back
const PATROL_NEAR := 50.0  # it comes back on a street between these two distances,
const PATROL_RING := 130.0  # out of sight if it can

var player: CharacterBody3D
var city: Node3D  # cops are added here
var places  # placement.gd, set once the city is built
var verbose := false  # print each spawn (the autotest reads it)
var patrol: Node3D  # patrol_car.gd, once the streets are known

var _t := 0.0
## --pose=patrol / patrol_lights: park the patrol car in view for a screenshot. Set by
## main.gd from DebugTools.read_switches(), which is empty in release builds (#11, #81).
var pose := ""

func _physics_process(delta: float) -> void:
	_t += delta
	if _t > 1.0:
		_t = 0.0
		_keep_patrol()
		_process_cops()

## Cops on foot wanted per heat level: none while Calm or Noticed, 2 Wanted, 4 Hunted,
## 5 in a Manhunt (and those armed).
const COPS_PER_LEVEL := [0, 0, 2, 4, 5]

## How many cops on foot the director keeps at a heat level.
static func cops_wanted(level: int) -> int:
	return COPS_PER_LEVEL[clampi(level, 0, COPS_PER_LEVEL.size() - 1)]

func _process_cops() -> void:
	var want: int = cops_wanted(GameState.heat_level())
	# A cop on the ground doesn't count: it gets up (and maybe comes again) or fades
	# out on its own, and meanwhile a fresh one is sent.
	var cops := get_tree().get_nodes_in_group("cops").filter(func(c): return not _is_down(c))
	if cops.size() > want:
		cops.sort_custom(func(a, b): return a.global_position.distance_to(player.global_position) > b.global_position.distance_to(player.global_position))
		for i in cops.size() - want:
			cops[i].queue_free()
	elif cops.size() < want and places != null and not places.street_samples.is_empty():
		var pp := Vector2(player.global_position.x, player.global_position.z)
		if _has_patrol() and patrol.dropping():
			return  # the last cop is still getting out; the next one comes after
		var drop = _drop_spot(pp)
		if drop != null:
			patrol.pull_over()
			_spawn_cop(drop, pp, "A patrol car pulls up. A cop gets out.")
			return
		var spot = _cop_spot_in(pp, player.global_position, places.street_samples)
		if spot != null:
			_spawn_cop(spot, pp, "Police on the block.")

static func _is_down(c: Node) -> bool:
	var h = c.get("health")
	return h != null and h.is_down()

func _spawn_cop(spot: Vector2, pp: Vector2, toast: String) -> void:
	var cop := Cop.new()
	cop.target = player
	city.add_child(cop)
	cop.global_position = Vector3(spot.x, 1.0, spot.y)
	GameState.toast.emit(toast)
	if verbose:
		print("cop spawn dist=%.1f%s gun=%s" % [spot.distance_to(pp), " (patrol car)" if toast.begins_with("A patrol") else "",
			cop.loadout.get("gun", "")])

func _has_patrol() -> bool:
	return patrol != null and is_instance_valid(patrol) and patrol.is_inside_tree()

## The curb beside the patrol car, if it can let a cop out there now: not too near the
## player nor too far, and the sidewalk there open.
func _drop_spot(pp: Vector2) -> Variant:
	if not _has_patrol() or patrol.dropping() or patrol.path.size() < 2:
		return null
	var here := Vector2(patrol.global_position.x, patrol.global_position.z)
	if not PatrolCar.drop_ok(here.distance_to(pp)):
		return null
	var spot: Vector2 = patrol.curb_spot()
	return spot if _is_open(spot) else null

## Puts the patrol car on the streets once there is traffic to take the street
## network from, and brings it back if it has wandered far from the player.
func _keep_patrol() -> void:
	if places == null or player == null or city == null:
		return
	if not _has_patrol():
		var src: Node = null
		for c in get_tree().get_nodes_in_group("traffic"):
			if not c.is_in_group("patrol") and not c.network.is_empty():
				src = c
				break
		if src == null:
			return
		patrol = PatrolCar.new()
		patrol.player = player
		patrol.bounds = src.bounds
		patrol.network = src.network
		city.add_child(patrol)
		if pose.begins_with("patrol"):
			_park_in_view()
		elif not _place_patrol():
			patrol.queue_free()
			patrol = null
		return
	if patrol.hold or patrol.dropping():
		return
	if patrol.global_position.distance_to(player.global_position) > PATROL_FAR:
		_place_patrol()

## Starts the patrol car on a street segment PATROL_NEAR-PATROL_RING m from the
## player, out of their sight if one of a few tries is; else anywhere in the city.
func _place_patrol() -> bool:
	var pp := Vector2(player.global_position.x, player.global_position.z)
	var ring := []
	var any := []
	for st in patrol.network:
		var pts: PackedVector2Array = st.pts
		for k in pts.size() - 1:
			var mid := (pts[k] + pts[k + 1]) * 0.5
			if patrol.bounds.has_area() and not patrol.bounds.has_point(mid):
				continue
			var d := mid.distance_to(pp)
			if d > PATROL_NEAR and d < PATROL_RING:
				ring.append([st, k, mid])
			elif d > PATROL_NEAR:
				any.append([st, k, mid])
	var pick = null
	for i in mini(8, ring.size()):
		var c: Array = ring[randi() % ring.size()]
		pick = c
		if not _can_see(c[2], player.global_position):
			break
	if pick == null and not any.is_empty():
		pick = any[randi() % any.size()]
	if pick == null:
		return false
	patrol.start(pick[0].pts, pick[0].w * 0.5, pick[1], 1 if randf() < 0.5 else -1)
	return true

## The screenshot poses: the patrol car stands on the street nearest the player,
## 12 m along it, and the camera looks at it; patrol_lights has its lights going.
func _park_in_view() -> void:
	var pp := Vector2(player.global_position.x, player.global_position.z)
	var best := []
	var best_d := INF
	for st in patrol.network:
		var pts: PackedVector2Array = st.pts
		for k in pts.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(pp, pts[k], pts[k + 1])
			if q.distance_to(pp) < best_d and pts[k].distance_to(pts[k + 1]) > 20.0:
				best_d = q.distance_to(pp)
				best = [st, k, pts[k].distance_to(q)]
	if best.is_empty():
		return
	patrol.start(best[0].pts, best[0].w * 0.5, best[1], 1)
	var seg_len: float = best[0].pts[best[1]].distance_to(best[0].pts[best[1] + 1])
	patrol.show_lights = pose == "patrol_lights"
	patrol.park(clampf(best[2] + 12.0, 0.0, seg_len - 0.5))
	var fwd: Vector2 = (best[0].pts[best[1] + 1] - best[0].pts[best[1]]).normalized()
	patrol.rotation.y = atan2(fwd.x, fwd.y)
	# The player at the curb ahead of the car, looking back at it.
	var stand: Vector2 = patrol.curb_spot() - Vector2(-fwd.y, fwd.x) * 0.5 + fwd * 9.0
	player.global_position = Vector3(stand.x, 0.6, stand.y)
	var look: Vector3 = patrol.global_position - player.global_position
	player.face_yaw(atan2(-look.x, -look.z))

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
	q.collision_mask = 1  # walls only: people (layer 2) don't block a cop's sight
	q.exclude = [player.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_ray(q).is_empty()
