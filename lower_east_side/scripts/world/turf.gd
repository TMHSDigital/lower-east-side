extends Node
## Who holds each turf zone (zones.gd), and the rival crew's corner guys in its zones.
## A zone's owner is "" (nobody), "player", or a crew id (crews.gd); its control is how
## far the player has taken it, 0 to 100. Downing the crew's corner guys in the zone,
## jobs done there and owning a business there add control; at 100 the zone flips to
## the player. The state lives in GameState.turf and GameState.crews, so it saves.
##
## Corner guys (npc/crew_member.gd) stand on a crew zone's sidewalks while the player
## is within SPAWN_DIST of it, and go once the player is past DESPAWN_DIST; downed or
## driven off, the corner fills again after REFILL_SECS. Whether they come for the
## player is decided here on a timer, never every frame: the crew is hostile
## (crews.gd) and the player is in their zone, or the crew has been provoked.

## A zone changed hands: to "player" when taken, or back to a crew id when a push
## (world/pushes.gd) runs its control down to 0.
signal flipped(zone_id: String, new_owner: String)

const Zones := preload("res://scripts/world/zones.gd")
const CrewCatalog := preload("res://scripts/catalog/crews.gd")
const CrewMember := preload("res://scripts/npc/crew_member.gd")
const World := preload("res://scripts/world/world.gd")

const PLAYER := "player"
const FLIP_AT := 100.0
## Control for each way of taking a zone a crew holds: a corner guy down, a job done
## there, a business owned there (counted once per business).
const GAINS := {&"corner_down": 15.0, &"job": 25.0, &"business": 40.0}
## A zone nobody holds has no corner guys: it is taken by owning a business there and
## doing work there (a business and a job), or by two jobs. Businesses alone, however
## many, are half (_credit_business caps them). A package run delivered there counts too, but
## less than a job: the blocks get to know you one package at a time.
const NEUTRAL_GAINS := {&"job": 50.0, &"business": 50.0, &"package": 25.0}
const SPAWN_DIST := 120.0
const DESPAWN_DIST := 160.0
const MIN_GUYS := 2
const MAX_GUYS_PER_ZONE := 4
const MAX_GUYS := 10  # across the map, so a walk along the turf's edge stays cheap
const REFILL_SECS := 45.0  # after a corner is cleared, before fresh guys stand on it
const SHADOW_DIST := 40.0  # guys further off cast no shadow
const SPAWN_EVERY := 1.0
const HOSTILE_EVERY := 0.5
const ZONE_EVERY := 0.25
const SLACK := 8.0  # meters past a border before the player is told they have left
const PAUSE := 6.0  # seconds before they hear again of a crew they have just heard of

var zones: Zones
var player: Node3D
var city: Node  # where the corner guys are added (main.gd's City); the parent if unset
var places  # placement.gd: open ground for the corner spots
var street_samples: Array = []

## Corner guys by zone id, as spawned (freed ones are pruned each tick).
var guys := {}
## The crew zone the player stood in at the last look ("" outside crew turf).
var in_crew_zone := ""

var _refill_at := {}  # zone id -> seconds (of _clock) before the corner fills again
var _spots := {}  # zone id -> [[Vector2 stand, Vector2 to_street], ...], worked out once
var _clock := 0.0
var _spawn_t := 0.0
var _hostile_t := 0.0
var _zone_t := 0.0
var _player_zone := ""
var _told := ""  # the crew whose turf the player has been told they are in
var _told_at := {}  # crew id -> _clock when they last heard of it

func _ready() -> void:
	add_to_group("turf")
	set_process(player != null)

## Takes the zones of the built map and fills in any zone the save doesn't know: the
## crews' zones (crews.gd: from each crew's home zone outward, never the start's) and
## nobody's for the rest. `start_xz` is the start anchor in map metres.
## `saved_rev` is the save's GameState.turf_rev. A crew newer than that (its `rev` in
## crews.gd) wasn't in the game when the run was last played, so it gets its starting
## zones now, except any the player holds; what the player had done in them stays.
func setup(built: Zones, start_xz: Vector2, saved_rev := 0) -> void:
	zones = built
	var crew_of := crew_zones(built, start_xz)
	for z in built.zones:
		if not GameState.turf.has(z.id):
			GameState.turf[z.id] = {"owner": crew_of.get(z.id, ""), "control": 0.0, "biz": []}
		elif crew_of.has(z.id) and int(CrewCatalog.by_id(crew_of[z.id]).rev) > saved_rev and owner_of(z.id) != PLAYER:
			GameState.turf[z.id].owner = crew_of[z.id]
	GameState.turf_rev = maxi(saved_rev, CrewCatalog.TURF_REV)
	print("TURF zones=%d crew=%s" % [built.zones.size(), ",".join(PackedStringArray(crew_of.keys()))])

## Which zones each crew starts with: its home zone (or, if the map has no zone by that
## id, the zone farthest from the start), then the zones next to those, nearest the
## home first, until it holds its count. The start's own zone is never a crew's, nor is one
## past the crew's last_zone.
## Returns zone id -> crew id.
static func crew_zones(built: Zones, start_xz: Vector2) -> Dictionary:
	var out := {}
	var start_zone := built.zone_at(start_xz)
	for c in CrewCatalog.ALL:
		var home: Dictionary = built.by_id(String(c.home_zone))
		if home.is_empty() or home.id == start_zone:
			for z in built.zones:
				if not CrewCatalog.may_start_on(c, z.id):
					continue
				if home.is_empty() or z.center.distance_to(start_xz) > home.center.distance_to(start_xz):
					home = z
		if home.is_empty() or out.has(home.id):
			continue
		var held: Array[String] = [home.id]
		while held.size() < int(c.zones):
			var pick := ""
			var pick_d := INF
			for id in held:
				for n in built.by_id(id).neighbors:
					if held.has(n) or out.has(n) or n == start_zone or not CrewCatalog.may_start_on(c, n):
						continue
					var d: float = built.by_id(n).center.distance_to(home.center)
					if d < pick_d:
						pick = n
						pick_d = d
			if pick == "":
				break
			held.append(pick)
		for id in held:
			out[id] = String(c.id)
	return out

## Starts the corner guys and the player's zone checks once the player and the places
## are in, and counts businesses already owned toward their zones (once each).
func start(who: Node3D, placement, samples: Array) -> void:
	player = who
	places = placement
	street_samples = samples
	for b in get_tree().get_nodes_in_group("businesses"):
		if GameState.owned.has(b.id):
			_credit_business(b)
	if not GameState.business_added.is_connected(_on_business_added):
		GameState.business_added.connect(_on_business_added)
	set_process(true)

## The zone's owner: "" for nobody, "player", or a crew id. "" for an unknown zone.
func owner_of(zone_id: String) -> String:
	var st = GameState.turf.get(zone_id)
	return String(st.owner) if typeof(st) == TYPE_DICTIONARY else ""

## How far the player has taken the zone, 0 to 100 (100 once it is theirs).
func control(zone_id: String) -> float:
	var st = GameState.turf.get(zone_id)
	return float(st.control) if typeof(st) == TYPE_DICTIONARY else 0.0

## The zone id at a ground point ("" off the map).
func zone_at(xz: Vector2) -> String:
	return zones.zone_at(xz) if zones != null else ""

## True if a crew holds the zone.
func crew_held(zone_id: String) -> bool:
	var o := owner_of(zone_id)
	return o != "" and o != PLAYER

## The control one act is worth in a zone: GAINS where a crew holds it, NEUTRAL_GAINS
## where nobody does, nothing in the player's own.
func gain_for(zone_id: String, why: StringName) -> float:
	if crew_held(zone_id):
		return float(GAINS.get(why, 0.0))
	if owner_of(zone_id) == "":
		return float(NEUTRAL_GAINS.get(why, 0.0))
	return 0.0

## Adds what an act is worth in its zone (gain_for): jobs call credit(zone, &"job").
func credit(zone_id: String, why: StringName) -> void:
	if zone_id == "":
		return  # ground that is in no zone
	var amount := gain_for(zone_id, why)
	if amount != 0.0:
		add_control(zone_id, amount, why)

## Moves the zone's control by `amount` (a push passes a negative one each second). At
## FLIP_AT a zone that isn't the player's flips to them: rep, a banner, and `flipped`.
## `loud` false skips the log line, for the push's steady drain.
func add_control(zone_id: String, amount: float, why: StringName, loud := true) -> void:
	var st = GameState.turf.get(zone_id)
	if typeof(st) != TYPE_DICTIONARY:
		push_warning("no turf zone %s" % zone_id)
		return
	st.control = clampf(float(st.control) + amount, 0.0, FLIP_AT)
	if loud:
		print("TURF %s %+.0f (%s) -> %.0f" % [zone_id, amount, why, st.control])
	if st.control >= FLIP_AT and st.owner != PLAYER:
		_flip(zone_id, PLAYER)

## A push won by the crew: the player's zone goes back to `crew_id` with no control.
## Does nothing to a zone the player doesn't hold.
func lose_zone(zone_id: String, crew_id: String) -> void:
	if owner_of(zone_id) == PLAYER and crew_id != "" and crew_id != PLAYER:
		_flip(zone_id, crew_id)

## The crew holding a zone next to `zone_id`, or "" if none does: who pushes on it.
func crew_next_to(zone_id: String) -> String:
	if zones == null:
		return ""
	var z := zones.by_id(zone_id)
	for n in z.get("neighbors", []):
		if crew_held(n):
			return owner_of(n)
	return ""

## The player's zones that border a crew's: the ones a crew can push on.
func border_zone_ids() -> Array[String]:
	var out: Array[String] = []
	if zones == null:
		return out
	for z in zones.zones:
		if owner_of(z.id) == PLAYER and crew_next_to(z.id) != "":
			out.append(z.id)
	return out

## Called by a corner guy the player put down in his zone: a turf fight won.
func corner_down(zone_id: String) -> void:
	if crew_held(zone_id):
		credit(zone_id, &"corner_down")

func _flip(zone_id: String, new_owner: String) -> void:
	var st: Dictionary = GameState.turf[zone_id]
	var was := String(st.owner)
	st.owner = new_owner
	st.control = FLIP_AT if new_owner == PLAYER else 0.0
	print("TURF_FLIP %s %s -> %s" % [zone_id, was if was != "" else "nobody", new_owner])
	for g in guys.get(zone_id, []):
		if is_instance_valid(g):
			g.walk_off()
	if new_owner == PLAYER:
		GameState.add_rep_for(&"zone_taken")
		GameState.toast.emit("These blocks are yours now." if was == "" else "%s lost these blocks to you." % CrewCatalog.name_of(was))
		if is_inside_tree():
			var hud = get_tree().get_first_node_in_group("hud")
			if hud != null and hud.has_method("banner"):
				Art.sfx(get_tree(), "goal")
				hud.banner("TURF TAKEN", 2.5)
	elif was == PLAYER:
		GameState.toast.emit("The %s took back these blocks." % CrewCatalog.name_of(new_owner))
		if is_inside_tree():
			var hud = get_tree().get_first_node_in_group("hud")
			if hud != null and hud.has_method("banner"):
				hud.banner("TURF LOST", 2.5)
	flipped.emit(zone_id, new_owner)

func _on_business_added(id: String) -> void:
	if not is_inside_tree():
		return
	for b in get_tree().get_nodes_in_group("businesses"):
		if b.id == id:
			_credit_business(b)

## A business counts toward its zone once, ever: the zone remembers it in "biz". In a
## zone nobody holds, businesses together count NEUTRAL_GAINS.business at most: taking
## it still needs work there, however many businesses you own in it.
func _credit_business(b: Node3D) -> void:
	var zone := zone_at(Vector2(b.global_position.x, b.global_position.z))
	var st = GameState.turf.get(zone)
	if typeof(st) != TYPE_DICTIONARY:
		return
	if not st.has("biz"):
		st.biz = []
	if st.biz.has(b.id):
		return
	var had_one: bool = not st.biz.is_empty()
	st.biz.append(b.id)
	if had_one and owner_of(zone) == "":
		return
	credit(zone, &"business")

# ---------------------------------------------------------------- the street

func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player) or zones == null:
		return
	_clock += delta
	_zone_t -= delta
	if _zone_t <= 0.0:
		_zone_t = ZONE_EVERY
		_check_player_zone()
	_hostile_t -= delta
	if _hostile_t <= 0.0:
		_hostile_t = HOSTILE_EVERY
		update_hostility()
	_spawn_t -= delta
	if _spawn_t <= 0.0:
		_spawn_t = SPAWN_EVERY
		keep_corners()

func _player_xz() -> Vector2:
	return Vector2(player.global_position.x, player.global_position.z)

## Notes whose turf the player is in, and tells them when that changes.
func _check_player_zone() -> void:
	var at := _player_xz()
	_player_zone = zone_at(at)
	in_crew_zone = _player_zone if crew_held(_player_zone) else ""
	_tell(owner_of(in_crew_zone) if in_crew_zone != "" else "", at)

## Says so when the player comes into a crew's turf, at once, or leaves it. Someone who weaves along
## a border hears it once: they have left only SLACK meters outside, and a crew that was just
## spoken of has to wait PAUSE seconds.
func _tell(crew_now: String, at: Vector2) -> void:
	if crew_now == _told or (_told != "" and _near_turf_of(_told, at)):
		return
	if crew_now == "" and not zones.zones.any(func(z): return owner_of(z.id) == _told):
		_told = ""  # it wasn't left: the player has just taken the last of it
		return
	var about := crew_now if crew_now != "" else _told
	if _clock < float(_told_at.get(about, -INF)) + PAUSE:
		return
	GameState.toast.emit(("Entering %s turf" if crew_now != "" else "Leaving %s turf") % CrewCatalog.name_of(about))
	_told_at[about] = _clock
	_told = crew_now

func _near_turf_of(crew: String, at: Vector2) -> bool:
	for i in 9:
		if owner_of(zone_at(at + (Vector2.RIGHT.rotated(TAU * i / 8.0) * SLACK if i < 8 else Vector2.ZERO))) == crew:
			return true
	return false

## Sets every corner guy's hostility by the rule, and his shadow by his distance.
func update_hostility() -> void:
	if player == null:
		return
	_player_zone = zone_at(_player_xz())
	for zone_id in guys:
		for g in guys[zone_id]:
			if not is_instance_valid(g) or not g.holding():
				continue
			g.hostile_to_player = hostile_rule(g.crew, g.zone_id, _player_zone)
			g.set_shadows(g.global_position.distance_to(player.global_position) < SHADOW_DIST)

## Whether a crew's guy standing in `guy_zone` comes for a player standing in
## `player_zone`: his crew is hostile (crews.gd) and the player is on his corner, or
## the crew has been provoked, which makes it hostile everywhere.
static func hostile_rule(crew_id: String, guy_zone: String, player_zone: String) -> bool:
	if not CrewCatalog.is_hostile(crew_id):
		return false
	return CrewCatalog.provoked(crew_id) or player_zone == guy_zone

## How many corner guys a zone has when full: 2 to 4, fixed per zone.
static func guys_for(zone_id: String) -> int:
	var n := int(zone_id.trim_prefix("z")) if zone_id.trim_prefix("z").is_valid_int() else zone_id.length()
	return MIN_GUYS + posmod(n, MAX_GUYS_PER_ZONE - MIN_GUYS + 1)

## Corner guys out near the player, gone far from them, refilled after a while.
func keep_corners() -> void:
	var pp := _player_xz()
	var total := 0
	for zone_id in guys.keys():
		var live: Array = guys[zone_id].filter(func(g): return is_instance_valid(g) and not g.is_queued_for_deletion())
		guys[zone_id] = live
		total += live.size()
	for z in zones.zones:
		var id: String = z.id
		var live: Array = guys.get(id, [])
		if not crew_held(id):
			continue
		var d := zones.distance_to(id, pp)
		if d > DESPAWN_DIST:
			for g in live:
				g.queue_free()
			total -= live.size()
			guys[id] = []
			_refill_at.erase(id)  # walk away and back: the corner is manned again
			continue
		if not live.is_empty():
			if live.all(func(g): return not g.holding()) and not _refill_at.has(id):
				_refill_at[id] = _clock + REFILL_SECS  # cleared: fresh guys after a while
			continue
		if d > SPAWN_DIST or _clock < float(_refill_at.get(id, 0.0)):
			continue
		total += spawn_corner(id, MAX_GUYS - total)

## Puts the zone's corner guys on its sidewalks (at most `room`). Returns how many.
func spawn_corner(zone_id: String, room := MAX_GUYS) -> int:
	var crew := owner_of(zone_id)
	if crew == "" or crew == PLAYER or room <= 0:
		return 0
	var spots := corner_spots(zone_id)
	if spots.is_empty():
		return 0
	_refill_at.erase(zone_id)
	var rng := World.rng_for("turf_" + zone_id)  # the same guys with the same weapons each time
	var made: Array = guys.get(zone_id, [])
	var n := mini(guys_for(zone_id), room)
	for k in n:
		var spot: Array = spots[k % spots.size()]
		var to_street: Vector2 = spot[1]
		var along := Vector2(-to_street.y, to_street.x)
		# The second guy on a corner stands a step along and back from the first, so
		# the two face each other across the sidewalk rather than queue.
		var at: Vector2 = spot[0]
		if k >= spots.size():
			at = spot[0] + along * 0.9 - to_street * 1.1
			if places != null and not places.is_open(at, true):  # a crew member stands here
				at = spot[0] + along * 1.3
		var g := CrewMember.new()
		g.setup(crew, zone_id, CrewCatalog.loadout_for(crew, rng.randf(), rng.randf()))
		g.turf = self
		g.target = player
		g.position = Vector3(at.x, 0.1, at.y)
		# The first on a corner watches the street; the second faces him.
		var face: Vector2 = to_street.rotated(-0.5) if k < spots.size() else (spot[0] - at)
		g.rotation.y = atan2(face.x, face.y)
		var holder: Node = city if city != null else get_parent()
		holder.add_child(g)
		g.hostile_to_player = hostile_rule(crew, zone_id, _player_zone)
		made.append(g)
	guys[zone_id] = made
	print("TURF corner %s guys=%d guns=%d" % [zone_id, n, made.filter(func(g): return g.loadout.gun != "").size()])
	return n

## Up to two corners of the zone, worked out once: open sidewalk beside the wide
## streets inside the zone, the first as far from its middle as any (blocks are
## manned at their corners), the second as far from the first.
func corner_spots(zone_id: String) -> Array:
	if _spots.has(zone_id):
		return _spots[zone_id]
	var z := zones.by_id(zone_id)
	var cands := []
	for s in street_samples:
		var n := Vector2(-s.dir.y, s.dir.x)
		for side in [1.0, -1.0]:
			var p: Vector2 = s.p + n * side * (s.w * 0.5 + 1.8)
			if zones.zone_at(p) != zone_id:
				continue
			if places != null and (not places.is_open(p) or places.on_road(p, 0.3)):
				continue
			cands.append([p, -n * side])
	var out := []
	if not cands.is_empty():
		var first = cands[0]
		for c in cands:
			if c[0].distance_to(z.center) > first[0].distance_to(z.center):
				first = c
		out.append(first)
		var second = null
		for c in cands:
			var d: float = c[0].distance_to(first[0])
			if d >= 25.0 and (second == null or d > second[0].distance_to(first[0])):
				second = c
		if second != null:
			out.append(second)
	_spots[zone_id] = out
	return out

## Clears a zone's corner and fills it at once, wherever the player is: for the
## autotest's turf fight and the turf pose only.
func debug_refill(zone_id: String) -> int:
	for g in guys.get(zone_id, []):
		if is_instance_valid(g):
			g.queue_free()
	guys[zone_id] = []
	_refill_at.erase(zone_id)
	return spawn_corner(zone_id)

## Every crew-held zone id, in zone order.
func crew_zone_ids() -> Array[String]:
	var out: Array[String] = []
	if zones == null:
		return out
	for z in zones.zones:
		if crew_held(z.id):
			out.append(z.id)
	return out
