extends Node
## Holding turf (world/turf.gd): rival pushes on the zones you hold, and the protection
## points those zones pay into.
##
## A push: every so often (next_push_in) the crew next door moves on one of your zones
## that borders theirs. 3 to 5 of its members gather on open ground at the zone's
## middle for PUSH_SECS; each second they stand there the zone loses a point of control.
## Down them all (or run them off) and the push is beaten: push_defended rep, the zone's
## control is back in full, and the next push waits longer. Let control reach 0 and the zone goes back to the crew. The
## members are only there while the player is within SPAWN_DIST of the zone; further
## off the push runs on without bodies (control still drops). A push is saved with the
## run and goes on when it is continued (to_save(), _take_up()).
##
## Protection: each zone you hold gets a protection point (world/protection_point.gd)
## on a sidewalk near its middle, picked from the zone's own generator (world.gd), so
## it is in the same spot every run.

## A push began on one of your zones.
signal push_started(zone_id: String, crew_id: String)
## A push is over: &"defended" (all its members down or gone), &"faded" (its time ran
## out) or &"lost" (the zone went back to the crew).
signal push_ended(zone_id: String, result: StringName)

const CrewCatalog := preload("res://scripts/catalog/crews.gd")
const CrewMember := preload("res://scripts/npc/crew_member.gd")
const ProtectionPoint := preload("res://scripts/world/protection_point.gd")
const World := preload("res://scripts/world/world.gd")
const DayNight := preload("res://scripts/day_night.gd")

const PLAYER := "player"  # turf.gd's owner id for the player
const PUSH_SECS := 90.0
const MIN_MEMBERS := 3
const MAX_MEMBERS := 5  # one push at a time, its own cap: the corner guys' isn't touched
const DROP_PER_SEC := 1.0
## Seconds between pushes with one border zone, by day; each further border zone takes
## PER_BORDER off, down to MIN_WAIT.
const BASE_WAIT := 240.0
const PER_BORDER := 30.0
const MIN_WAIT := 150.0
const NIGHT_FACTOR := 1.5  # crews push less at night
const CALM_AFTER_DEFENSE := 300.0  # a beaten crew keeps its head down this long, on top
const SPAWN_DIST := 120.0
const DESPAWN_DIST := 160.0
const SHADOW_DIST := 40.0
const TICK := 0.25

var turf: Node  # world/turf.gd
var player: Node3D
var city: Node  # where members and points are added; the parent if unset
## Street-name spots (city_builder.gd's sign_spots: {name, p}) for the warning.
var sign_spots: Array = []

## The push under way, or {} for none: {zone, crew, left (seconds), standing (members
## not yet beaten, counted while there are no bodies), at (Vector2 gather point),
## street}.
var active := {}
## The push's members while they are out (the player is near).
var members: Array = []
## Protection points by zone id.
var points := {}
## A Node3D at the push's gather point, for the waypoint arrow; null with no push.
var marker: Node3D

var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _drop := 0.0  # control drain not yet applied (applied in whole points)
var _wait := 0.0  # seconds since the next push was scheduled
var _due := -1.0  # seconds that push waits for; < 0 when none is scheduled
var _gather := {}  # zone id -> Vector2, worked out once

## Seconds until the next push, given how many of your zones border a crew's, whether
## it is night and how long ago you last beat one: none (INF) while no zone of yours
## borders a crew, longer at night, and longer still for CALM_AFTER_DEFENSE after a
## defense, so the player gets a breather after holding.
static func next_push_in(owned_border_zones: int, night: bool, since_last_defense: float) -> float:
	if owned_border_zones <= 0:
		return INF
	var wait := maxf(BASE_WAIT - PER_BORDER * (owned_border_zones - 1), MIN_WAIT)
	if night:
		wait *= NIGHT_FACTOR
	if since_last_defense < CALM_AFTER_DEFENSE:
		wait += CALM_AFTER_DEFENSE - since_last_defense
	return wait

func _ready() -> void:
	add_to_group("pushes")
	_rng.randomize()

## Hooks onto turf once it has started (its zones and the player are in), and puts a
## protection point on every zone the player already holds.
func start(the_turf: Node, who: Node3D, spots: Array) -> void:
	turf = the_turf
	player = who
	sign_spots = spots
	if not turf.flipped.is_connected(_on_flipped):
		turf.flipped.connect(_on_flipped)
	refresh_points()
	_take_up(GameState.push)
	GameState.push = {}

## The push on now for the save (GameState.push), or {}.
func to_save() -> Dictionary:
	if active.is_empty():
		return {}
	return {"zone": active.zone, "crew": active.crew, "left": active.left, "standing": standing().size() if _bodies_out else int(active.standing)}

## Goes on with the push a loaded save was in the middle of, and says so: with as many of the crew
## as still stood and the time that was left. One that can't be (the zone is no longer yours, or no
## longer beside that crew) is dropped.
func _take_up(was: Dictionary) -> void:
	if was.is_empty() or not active.is_empty():
		return
	var zone := String(was.zone)
	if turf.zones.by_id(zone).is_empty() or turf.owner_of(zone) != PLAYER or CrewCatalog.by_id(String(was.crew)).is_empty() or turf.crew_next_to(zone) != was.crew:
		return
	_begin(zone, was.crew, minf(was.left, PUSH_SECS), clampi(was.standing, 1, MAX_MEMBERS))
	var line := "The %s are still on %s." % [CrewCatalog.name_of(was.crew), active.street if active.street != "" else "your blocks"]
	if GameState.on_title:  # shown once play begins (main.gd)
		GameState.queued_toast = line if GameState.queued_toast == "" else GameState.queued_toast + "\n" + line
	else:
		GameState.toast.emit(line)
	print("PUSH goes on %s crew=%s left=%.0f members=%d" % [zone, was.crew, active.left, active.standing])

func _process(delta: float) -> void:
	_t += delta
	if _t >= TICK:
		advance(_t)
		_t = 0.0

## Runs pushes forward by `delta` seconds: the schedule, the drain, the members coming
## and going, and the end. _process calls it four times a second; tests call it directly.
func advance(delta: float) -> void:
	if turf == null or turf.zones == null:
		return
	GameState.since_defense += delta
	if active.is_empty():
		_schedule(delta)
		return
	var zone := String(active.zone)
	if turf.owner_of(zone) != PLAYER:
		_end(&"lost")
		return
	_keep_bodies()
	if not members.is_empty() or _bodies_out:
		var up := standing()
		if up.is_empty():
			_end(&"defended")
			return
	elif int(active.standing) <= 0:
		_end(&"defended")
		return
	active.left = float(active.left) - delta
	_drop += DROP_PER_SEC * delta
	if _drop >= 1.0:
		var whole := floorf(_drop)
		_drop -= whole
		turf.add_control(zone, -whole, &"push", false)
		if turf.control(zone) <= 0.0:
			print("PUSH lost %s" % zone)
			turf.lose_zone(zone, String(active.crew))  # flipped -> _on_flipped ends the push
			return
	if float(active.left) <= 0.0:
		_end(&"faded")

var _bodies_out := false  # members were put out for this push and the player is still near

func _schedule(delta: float) -> void:
	var border: Array = turf.border_zone_ids()
	if border.is_empty():
		_due = -1.0
		return
	if _due < 0.0:
		var night := DayNight.darkness(GameState.elapsed) >= 0.5
		_due = next_push_in(border.size(), night, GameState.since_defense)
		_wait = 0.0
	_wait += delta
	if _wait >= _due:
		start_push(border[_rng.randi_range(0, border.size() - 1)])

## Starts a push on one of the player's zones that borders a crew's (the schedule picks
## one; the autotest and the push pose name it). Returns false if it can't be pushed.
func start_push(zone_id: String) -> bool:
	if not active.is_empty() or turf.owner_of(zone_id) != PLAYER:
		return false
	var crew: String = turf.crew_next_to(zone_id)
	if crew == "":
		return false
	_begin(zone_id, crew, PUSH_SECS, _rng.randi_range(MIN_MEMBERS, MAX_MEMBERS))
	var at: Vector2 = active.at
	var where := String(active.street) if active.street != "" else "your blocks"
	var dist := ""
	if player != null and is_instance_valid(player):
		dist = " (%d m)" % roundi(Vector2(player.global_position.x, player.global_position.z).distance_to(at))
	GameState.toast.emit("The %s are moving on %s%s" % [CrewCatalog.name_of(crew), where, dist])
	if is_inside_tree():
		var hud = get_tree().get_first_node_in_group("hud")
		if hud != null and hud.has_method("banner"):
			hud.banner("PUSH ON YOUR TURF", 2.5)
	print("PUSH start %s crew=%s members=%d street=%s" % [zone_id, crew, active.standing, active.street])
	push_started.emit(zone_id, crew)
	_keep_bodies()
	return true

func _begin(zone_id: String, crew: String, left: float, count: int) -> void:
	_due = -1.0
	_drop = 0.0
	var at := gather_point(zone_id)
	active = {"zone": zone_id, "crew": crew, "left": left, "at": at, "street": street_near(at), "standing": count}
	marker = Node3D.new()
	marker.name = "PushMarker"
	marker.position = Vector3(at.x, 0.0, at.y)
	_holder().add_child(marker)

## The push's members still in it: standing, not running and not walking off.
func standing() -> Array:
	return members.filter(func(g): return is_instance_valid(g) and not g.is_queued_for_deletion() \
		and g.holding() and g.state_name() != "FLEE")

## Puts the members out when the player comes within SPAWN_DIST, and takes them in
## (keeping how many still stand) past DESPAWN_DIST.
func _keep_bodies() -> void:
	if active.is_empty():
		return
	if player == null or not is_instance_valid(player):
		return  # no player (tests): bodies are put out by hand, and stay
	var zone := String(active.zone)
	var d: float = turf.zones.distance_to(zone, Vector2(player.global_position.x, player.global_position.z))
	if _bodies_out and d > DESPAWN_DIST:
		active.standing = standing().size()
		for g in members:
			if is_instance_valid(g):
				g.queue_free()
		members = []
		_bodies_out = false
	elif not _bodies_out and d <= SPAWN_DIST and int(active.standing) > 0:
		spawn_members()
	for g in standing():
		g.set_shadows(g.global_position.distance_to(player.global_position) < SHADOW_DIST)

## One crew member who came to fight: the crew's colours, weapons from its mix drawn
## from `rng`, after `target`. Not yet in the tree; the caller places him and, once he
## is in, makes him hostile. Pushes and jobs (jobs/job_spawns.gd) both send these.
static func make_member(crew: String, zone: String, rng: RandomNumberGenerator, target: Node3D) -> Node3D:
	var g := CrewMember.new()
	g.setup(crew, zone, CrewCatalog.loadout_for(crew, rng.randf(), rng.randf()))
	g.target = target
	return g

## Puts the push's standing members on the gather point, hostile: they came to fight.
## Returns how many.
func spawn_members() -> int:
	if active.is_empty():
		return 0
	var crew := String(active.crew)
	var at: Vector2 = active.at
	var n := int(active.standing)
	for k in n:
		var g := make_member(crew, String(active.zone), _rng, player)
		var off := Vector2.ZERO if k == 0 else Vector2.RIGHT.rotated(TAU * k / maxf(n - 1, 1)) * 1.6
		var p := at + off
		if turf.places != null and not turf.places.is_open(p, true):  # not inside a passing car
			p = at
		g.position = Vector3(p.x, 0.1, p.y)
		g.rotation.y = _rng.randf() * TAU
		_holder().add_child(g)
		g.hostile_to_player = true
		members.append(g)
	_bodies_out = true
	print("PUSH members %s n=%d" % [active.zone, n])
	return n

func _end(result: StringName) -> void:
	var zone := String(active.zone)
	var crew := String(active.crew)
	var where := String(active.street) if active.street != "" else "your blocks"
	for g in members:
		if is_instance_valid(g) and not g.is_queued_for_deletion() and g.holding():
			g.walk_off()
	members = []
	_bodies_out = false
	active = {}
	_due = -1.0
	if marker != null and is_instance_valid(marker):
		marker.queue_free()
	marker = null
	if result == &"defended":
		turf.add_control(zone, turf.FLIP_AT, &"held", false)
	print("PUSH end %s %s control=%.0f" % [zone, result, turf.control(zone)])
	match result:
		&"defended":
			GameState.since_defense = 0.0
			GameState.add_rep_for(&"push_defended")
			GameState.toast.emit("You held %s. The %s back off." % [where, CrewCatalog.name_of(crew)])
			if is_inside_tree():
				var hud = get_tree().get_first_node_in_group("hud")
				if hud != null and hud.has_method("banner"):
					Art.sfx(get_tree(), "goal")
					hud.banner("TURF HELD", 2.5)
		&"faded":
			GameState.toast.emit("The %s pulled back from %s." % [CrewCatalog.name_of(crew), where])
	push_ended.emit(zone, result)

## Ends the push at once with nothing paid: a new or continued run, a test's tidy-up.
func cancel() -> void:
	if active.is_empty():
		return
	for g in members:
		if is_instance_valid(g):
			g.queue_free()
	members = []
	_bodies_out = false
	active = {}
	_due = -1.0
	if marker != null and is_instance_valid(marker):
		marker.queue_free()
	marker = null

## Seconds left in the push, or 0 with none.
func time_left() -> float:
	return maxf(float(active.get("left", 0.0)), 0.0)

## Where a push on the zone gathers: open ground off the road nearest the zone's middle
## (block middles are mostly buildings), worked out once. Without the placement (tests),
## the middle itself.
func gather_point(zone_id: String) -> Vector2:
	if _gather.has(zone_id):
		return _gather[zone_id]
	var c: Vector2 = turf.zones.by_id(zone_id).get("center", Vector2.ZERO)
	var best := c
	var places = turf.places
	if places != null:
		var found := false
		var fallback = null
		for r in range(0, 64, 3):
			for k in (1 if r == 0 else 16):
				var p := c + Vector2.RIGHT.rotated(TAU * k / 16.0) * float(r)
				if turf.zone_at(p) != zone_id or not places.is_open(p, true):  # people stand here
					continue
				if places.on_road(p, 0.5):
					if fallback == null:
						fallback = p
					continue
				if places.clearance(p, 2.0) >= 6:
					best = p
					found = true
					break
			if found:
				break
		if not found and fallback != null:
			best = fallback
	_gather[zone_id] = best
	return best

## The name of the street nearest a point ("" if the map has none).
func street_near(at: Vector2, not_this := "") -> String:
	var best := ""
	var best_d := INF
	for s in sign_spots:
		var d: float = at.distance_squared_to(s.p)
		if d < best_d and String(s.name) != not_this:
			best_d = d
			best = String(s.name)
	return best

# ---------------------------------------------------------------- protection

## A protection point on each zone the player holds, none on any other (what a lost
## zone had waiting is gone with it). Each point learns how many there are now, as they
## share what protection pays.
func refresh_points() -> void:
	if turf == null or turf.zones == null:
		return
	for z in turf.zones.zones:
		var id: String = z.id
		var mine: bool = turf.owner_of(id) == PLAYER
		if mine and not points.has(id):
			_make_point(id)
		elif not mine and points.has(id):
			if is_instance_valid(points[id]):
				points[id].queue_free()
			points.erase(id)
			GameState.protection.erase(id)
	for id in points:
		if is_instance_valid(points[id]):
			points[id].zones_held = points.size()

func _make_point(zone_id: String) -> void:
	var spot := protection_spot(zone_id)
	var pp := ProtectionPoint.new()
	pp.zone_id = zone_id
	var at: Vector2 = spot[0]
	pp.street = street_near(at)
	pp.corner = street_near(at, pp.street)
	pp.position = Vector3(at.x, 0.0, at.y)
	var face: Vector2 = spot[1]
	pp.rotation.y = atan2(face.x, face.y)
	_holder().add_child(pp)
	points[zone_id] = pp
	print("PROTECT point %s at (%d,%d)" % [zone_id, roundi(at.x), roundi(at.y)])

## Where a zone's protection point stands: [Vector2 spot, Vector2 facing the street].
## Open sidewalk beside the zone's streets, one of the four nearest its middle, picked
## by the zone's own generator so it is the same every run.
func protection_spot(zone_id: String) -> Array:
	var c: Vector2 = turf.zones.by_id(zone_id).get("center", Vector2.ZERO)
	var cands := []
	for s in turf.street_samples:
		var n := Vector2(-s.dir.y, s.dir.x)
		for side in [1.0, -1.0]:
			var p: Vector2 = s.p + n * side * (s.w * 0.5 + 2.2)
			if turf.zone_at(p) != zone_id:
				continue
			if turf.places != null and (not turf.places.is_open(p) or turf.places.on_road(p, 0.5)):
				continue
			cands.append([p, n * side])
	if cands.is_empty():
		return [gather_point(zone_id), Vector2(0, 1)]
	cands.sort_custom(func(a, b): return a[0].distance_squared_to(c) < b[0].distance_squared_to(c))
	var rng := World.rng_for("protect_" + zone_id)
	return cands[rng.randi_range(0, mini(cands.size(), 4) - 1)]

## The protection point worth walking to (holding at least `at_least`), the fullest
## first; null if none is.
func fullest_point(at_least: int) -> Node3D:
	var best: Node3D = null
	for id in points:
		var pp = points[id]
		if is_instance_valid(pp) and pp.register >= at_least and (best == null or pp.register > best.register):
			best = pp
	return best

func _on_flipped(zone_id: String, new_owner: String) -> void:
	if not active.is_empty() and active.zone == zone_id and new_owner != PLAYER:
		_end(&"lost")
	refresh_points()

func _holder() -> Node:
	return city if city != null else get_parent()
