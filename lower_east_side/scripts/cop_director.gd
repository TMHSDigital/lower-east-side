extends Node
## Keeps the number of cops on foot in line with the heat level: once a second it
## sends extra cops away (farthest first; they walk off, and are gone once out of
## sight) or brings one in near the player. It also runs the one patrol car
## (patrol_car.gd): puts it on the streets once traffic is driving, brings it back near the player if it wanders off, and while you're
## Wanted or worse has it pull over and let the next cop out at the curb, instead
## of the cop walking in from the ring.
##
## It also runs the car chase (vehicles/pursuit.gd): while you drive at Wanted or worse
## the patrol cars pursue your car, heat holds, and Hunted and Manhunt bring a second
## and third patrol car in from at least Pursuit.EXTRA_AWAY off. Stay out of every
## patrol car's and cop's sight long enough and you've lost them ("Lost them."): the
## extra cars leave and heat cools. Stopped with a patrol car up against you for long
## enough, you're boxed in: pulled out of the car and busted.
##
## The way a spot for the next cop is picked (_cop_spot_in) comes from commit 12f7f20 by GitHub user flaviomartil, under the
## Apache License 2.0 (LICENSE-APACHE-2.0.txt). Changed since by TMHSDigital.

const Cop := preload("res://scripts/cop.gd")
const PatrolCar := preload("res://scripts/patrol_car.gd")
const Outline := preload("res://scripts/world/outline.gd")
const Pursuit := preload("res://scripts/vehicles/pursuit.gd")
const LOST_TOAST := "Lost them."
const FOUND_TOAST := "They're on you again."
const CHASE_LOOK := 0.25  # seconds between two looks for the player's car
const EXTRA_RING := 165.0  # an extra car joins between Pursuit.EXTRA_AWAY and this far off
const Tires := preload("res://scripts/vehicles/tires.gd")
const LEAVE_SEEN := 60.0  # an extra car only leaves out of sight or this far off
const PATROL_FAR := 170.0  # metres: further than this the patrol car is brought back
const PATROL_NEAR := 50.0  # it comes back on a street between these two distances,
const PATROL_RING := 130.0  # out of sight if it can

const CLOSE := 12.0  # metres: this near, the first cop has reached the player
const COMING_SECS := 30.0  # the longest heat waits for them
var _coming := 0.0  # seconds Wanted
var _came := false  # one has been close since
var player: CharacterBody3D
var city: Node3D  # cops are added here
var places  # placement.gd, set once the city is built
var verbose := false  # print each spawn (the autotest reads it)
var patrol: Node3D  # patrol_car.gd, once the streets are known
var extras: Array = []  # more patrol cars, while Hunted or worse and they haven't lost you
var pursuit := Pursuit.new()
var boxed_busts := 0  # busts by a box-in (the autotest reads it)

var _chase_look := 0.0
var _seen := false
var _seen_near := false

var _t := 0.0
## --pose=patrol / patrol_lights: park the patrol car in view for a screenshot. Set by
## main.gd from switches.gd, which is empty in release builds (#11, #81).
var pose := ""

func _physics_process(delta: float) -> void:
	_pursue(delta)
	_t += delta
	if _t > 1.0:
		_t = 0.0
		_keep_patrol()
		_keep_extras()
		_process_cops()

## Every patrol car that can give chase now: the one car and the extras, but for those with a flat
## tire. Those neither chase nor look for the player nor box them in.
func patrol_cars() -> Array:
	return _all_cars().filter(func(c): return c.flat_t < 0.0)

func _all_cars() -> Array:
	var out := []
	if _has_patrol():
		out.append(patrol)
	for e in extras:
		if is_instance_valid(e) and e.is_inside_tree():
			out.append(e)
	return out

## One step of the car chase: looks for the player's car, steps the pursuit, acts on a
## loss, a box-in or a fresh sighting, and tells the patrol cars whether to give chase.
func _pursue(delta: float) -> void:
	if player == null or not player.is_inside_tree():
		return
	var level: int = GameState.heat_level()
	var v = player.get("vehicle")
	var car: Node3D = v if v != null and is_instance_valid(v) else null
	var cars := patrol_cars()
	_chase_look -= delta
	if _chase_look <= 0.0:
		_chase_look = CHASE_LOOK
		_look_for(car if car != null else player, cars)
	var gap := INF
	if car != null:
		for c in cars:
			gap = minf(gap, Pursuit.footprint_gap(car.global_transform, c.global_transform))
	var ev := pursuit.step(delta, level, car != null, _seen, _seen_near, float(car.speed) if car != null else 0.0, gap)
	match ev:
		&"lost":
			GameState.toast.emit(LOST_TOAST)
			if verbose:
				print("PURSUIT lost them after %.1f s out of sight" % pursuit.LOSE_AFTER[clampi(level, 0, 4)])
		&"found":
			if car != null:
				GameState.toast.emit(FOUND_TOAST)
		&"boxed":
			boxed_busts += 1
			if verbose:
				print("PURSUIT boxed in: busted")
			if player.has_method("force_exit"):
				player.force_exit()  # pulled out of the car first: the arrest is on the street
			GameState.bust()
			pursuit.reset()
	if pursuit.chasing or _still_coming(delta, level):
		GameState.hold_heat()
	for c in cars:
		c.pursuing = pursuit.chasing and car != null
		c.chase_target = car
		c.gave_up = pursuit.lost

## Whether the first cop sent after a Wanted player is still on the way: heat waits for them, so
## that being Wanted means something. They count as there within CLOSE of the player, and get
## COMING_SECS to make it; after that heat fades as it always did.
func _still_coming(delta: float, level: int) -> bool:
	if level < 2 or pursuit.lost:
		_coming = 0.0
		_came = false
		return false
	_coming += delta
	if not _came:
		for c in get_tree().get_nodes_in_group("cops"):
			if not _is_down(c) and c.global_position.distance_to(player.global_position) < CLOSE:
				_came = true
	return not _came and _coming < COMING_SECS

## Whether any patrol car or cop on its feet has a clear line (walls only) to `target`
## within Pursuit.SIGHT_RANGE, and within SPOT_RANGE. Nothing is looked for below Wanted.
func _look_for(target: Node3D, cars: Array) -> void:
	_seen = false
	_seen_near = false
	if GameState.heat_level() < 2:
		return
	var to := target.global_position + Vector3(0, 1.0, 0)
	var skip: Array[RID] = [player.get_rid()]
	if target != player and target is CollisionObject3D:
		skip.append((target as CollisionObject3D).get_rid())
	var lookers: Array = cars.duplicate()
	for c in get_tree().get_nodes_in_group("cops"):
		if c is CollisionObject3D and not _is_down(c):
			lookers.append(c)
	var space := player.get_world_3d().direct_space_state
	for s in lookers:
		var from: Vector3 = s.global_position + Vector3(0, 1.3, 0)
		var d := from.distance_to(to)
		if d > Pursuit.SIGHT_RANGE or (_seen and d > Pursuit.SPOT_RANGE):
			continue
		var ex := skip.duplicate()
		ex.append(s.get_rid())
		var q := PhysicsRayQueryParameters3D.create(from, to, 1, ex)
		if space.intersect_ray(q).is_empty():
			_seen = true
			if d <= Pursuit.SPOT_RANGE:
				_seen_near = true
				return

var _told := {}  # what was said of this response already; it ends when none are wanted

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
	if want == 0:
		_told.clear()
	if cops.size() >= want:
		cops.sort_custom(func(a, b): return a.global_position.distance_to(player.global_position) > b.global_position.distance_to(player.global_position))
		for i in cops.size():
			if i < cops.size() - want:
				cops[i].dismiss()
			else:
				cops[i].recall()
		return
	for c in cops:
		c.recall()
	if places != null and not places.street_samples.is_empty():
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
	if not _told.has(toast):  # once, not for every one of them
		_told[toast] = true
		GameState.toast.emit(toast)
	if verbose:
		print("cop spawn dist=%.1f%s gun=%s" % [spot.distance_to(pp), " (patrol car)" if toast.begins_with("A patrol") else "",
			cop.loadout.get("gun", "")])

func _has_patrol() -> bool:
	return patrol != null and is_instance_valid(patrol) and patrol.is_inside_tree()

## The curb beside the patrol car, if it can let a cop out there now: not too near the
## player nor too far, and the sidewalk there open.
func _drop_spot(pp: Vector2) -> Variant:
	if not _has_patrol() or patrol.dropping() or patrol.path.size() < 2 or patrol.pursuing or patrol.flat_t >= 0.0:
		return null
	if not patrol.street.get("foot", true):
		return null  # nobody gets out on the FDR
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
		patrol.places = places
		city.add_child(patrol)
		if pose.begins_with("patrol"):
			_park_in_view()
		elif not _place_patrol():
			patrol.queue_free()
			patrol = null
		return
	if patrol.hold or patrol.pinned or patrol.dropping():
		return
	if patrol.flat_t >= 0.0:
		if _may_replace(patrol) and _place_patrol():
			patrol.fix_tires()
		return
	if patrol.global_position.distance_to(player.global_position) > PATROL_FAR:
		_place_patrol()

## Hunted or worse (and not lost): brings in more patrol cars, up to
## Pursuit.cars_wanted(level) in all, one a second, each on a street at least
## Pursuit.EXTRA_AWAY from the player and out of sight if it can be. Fewer wanted
## (the heat fell, or they lost you): the farthest extra that is out of the player's
## sight drives off, one a second.
func _keep_extras() -> void:
	extras = extras.filter(func(e): return is_instance_valid(e) and e.is_inside_tree() and not e.is_queued_for_deletion())
	if not _has_patrol() or player == null or city == null:
		return
	var want := 0 if pursuit.lost else Pursuit.cars_wanted(GameState.heat_level()) - 1
	if extras.size() < want:
		var e = PatrolCar.new()
		e.player = player
		e.bounds = patrol.bounds
		e.network = patrol.network
		e.places = places
		city.add_child(e)
		if _place_car(e, Pursuit.EXTRA_AWAY, EXTRA_RING):
			extras.append(e)
			if verbose:
				print("patrol car joins dist=%.0f cars=%d" % [e.global_position.distance_to(player.global_position), extras.size() + 1])
		else:
			e.queue_free()
		return
	if extras.size() > want:
		var far := extras.duplicate()
		far.sort_custom(func(a, b): return a.global_position.distance_to(player.global_position) > b.global_position.distance_to(player.global_position))
		for e in far:
			var d: float = e.global_position.distance_to(player.global_position)
			if d > LEAVE_SEEN or not _can_see(Vector2(e.global_position.x, e.global_position.z), player.global_position):
				extras.erase(e)
				e.queue_free()
				break
		return
	for e in extras:
		if e.flat_t >= 0.0:
			if _may_replace(e) and _place_car(e, Pursuit.EXTRA_AWAY, EXTRA_RING):
				e.fix_tires()
		elif not e.pinned and e.global_position.distance_to(player.global_position) > PATROL_FAR:
			_place_car(e, Pursuit.EXTRA_AWAY, EXTRA_RING)

## Whether another car may take the place of one with a flat: not for a while, and not while the
## player sees it stand there.
func _may_replace(car: Node3D) -> bool:
	return car.flat_t > Tires.POLICE_BACK and (car.global_position.distance_to(player.global_position) > PATROL_FAR
		or not _can_see(Vector2(car.global_position.x, car.global_position.z), player.global_position))

## Starts the patrol car on a street segment PATROL_NEAR-PATROL_RING m from the
## player, out of their sight if one of a few tries is; else anywhere in the city.
func _place_patrol() -> bool:
	return _place_car(patrol, PATROL_NEAR, PATROL_RING)

## Starts a patrol car on a street segment `near`-`ring` m from the player, out of
## their sight if one of a few tries is; else anywhere further than `near`.
func _place_car(car: Node3D, near: float, ring_far: float) -> bool:
	var pp := Vector2(player.global_position.x, player.global_position.z)
	var ring := []
	var any := []
	for st in car.network:
		var pts: PackedVector2Array = st.pts
		for k in pts.size() - 1:
			var mid := (pts[k] + pts[k + 1]) * 0.5
			if not Outline.within(car.bounds, mid):
				continue
			# Its nearer end: the car starts at one end, so both are at least `near` off.
			var d := minf(pts[k].distance_to(pp), pts[k + 1].distance_to(pp))
			if d > near and d < ring_far:
				ring.append([st, k, mid])
			elif d > near:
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
	car.start(pick[0].pts, pick[0].w * 0.5, pick[1], 1 if randf() < 0.5 else -1)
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
		var d: float = p.distance_to(pp)
		# The distance first: looking whether a spot is open costs a ray, and most of the
		# map's streets are far away.
		if d <= 18.0 or (d >= 70.0 and d >= nearest_d) or not _is_open(p):
			continue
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
	return places != null and places.is_open(p, true)  # a cop isn't dropped inside a passing car

func _can_see(from: Vector2, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(Vector3(from.x, 1.5, from.y), to + Vector3(0, 0.5, 0))
	q.collision_mask = 1  # walls only: people (layer 2) don't block a cop's sight
	var skip: Array[RID] = [player.get_rid()]
	# At the wheel the end point is inside the car's own box (layer 1): look past it.
	var v = player.get("vehicle")
	if v is CollisionObject3D and is_instance_valid(v):
		skip.append((v as CollisionObject3D).get_rid())
	q.exclude = skip
	return player.get_world_3d().direct_space_state.intersect_ray(q).is_empty()
