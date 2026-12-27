extends Node3D
## Someone walking the sidewalk of a drivable street, parallel to the curb. Turns
## back at the end of the street or where the sidewalk runs into a building or a shop
## front (business.gd's in_front(): its door, fruit stand and board), waits
## while the player stands in the way, and moves to a street near the player when
## left far behind. A break-in or a chase close by sends them running along the
## sidewalk, away from the trouble, for a few seconds; one who saw a break-in from
## close by is a witness and adds a little heat. Each carries a wallet the player
## can lift from behind (pickpocket.gd). In the rain (weather.gd) everyone walks a
## little faster, and about half of them put up an umbrella. No collisions with the
## player or traffic, but a thin body on the people layer so a shot can hit.
##
## They can be hurt (30 hp, group "fightable") and never hit back: a blow makes them run;
## a second one, or a hard one, drops them. A knocked-out walker lies still for KO_GET_UP
## seconds, then gets up and runs; one a gun killed fades out and is replaced by a new
## walker near the player. Hurting one as the player costs heat once per downing
## ("assault_civilian"), -1 rep, and a killing is the "kill" heat event as well.
## A car coming at them slowly enough is dodged: they jump aside and run
## (vehicles/drivable_car.gd); faster than DODGE_SPEED, there's no time.

const Ground := preload("res://scripts/world/ground.gd")
const Look := preload("res://scripts/look.gd")
const Crowd := preload("res://scripts/crowd.gd")
const Health := preload("res://scripts/combat/health.gd")
const Damage := preload("res://scripts/combat/damage.gd")
const Melee := preload("res://scripts/combat/melee.gd")
const Steps := preload("res://scripts/steps.gd")
const Thrown := preload("res://scripts/thrown.gd")
const Cars := preload("res://scripts/cars.gd")
const Boarding := preload("res://scripts/vehicles/boarding.gd")

const SPEED := 1.4  # m/s, a stroll
const CURB := 1.8  # metres outside the roadway edge
const RESPAWN_DIST := 110.0  # this far from the player, move to a street near them
const NEAR_MIN := 40.0
const NEAR_MAX := 90.0
const LOOK := 1.0  # metres ahead checked for a building or a shop front before each step
const BODY := 0.3  # metres: half a walker's width, kept clear of a shop front
const TURN_ROOM := 1.0  # metres: with less than this behind them, a walker the player blocks doesn't turn to run
const RUN_SPEED := 4.0  # m/s, running from trouble
const SCARE_DIST := 12.0  # a crime or chase this close sends a walker running
const FLEE_TIME := 4.0  # seconds a scared walker runs before strolling again
const WITNESS_DIST := 8.0  # a walker this close to a break-in saw it
const WITNESS_HEAT := 5.0  # extra heat for a break-in with witnesses, before heat_scale
const CHASE_CHECK := 0.5  # seconds between looks for a chase going past
const RESPAWN_RETRY := 0.5  # seconds between tries for a spot near the player
const RAIN_CHECK := 1.0  # seconds between looks at the weather
const RAIN_HURRY := 1.35  # walking speed times this in a full shower
const UMBRELLA_SHARE := 0.5  # share of walkers who carry an umbrella
const UMBRELLA_UP := 0.25  # rain strength at which they put it up...
const UMBRELLA_DOWN := 0.1  # ...and below which they fold it again
const UMBRELLA_COLORS := [Color(0.06, 0.06, 0.07), Color(0.1, 0.14, 0.3), Color(0.45, 0.08, 0.08), Color(0.12, 0.25, 0.16)]
const OVER_TIME := 0.6  # seconds to get over a barrier...
const OVER_HIGH := 0.8  # ...and how high they go, meters
const MAX_HP := 30.0
const STAGGER_TIME := 1.0  # seconds a walker stays open to a takedown after a blow
const KO_GET_UP := 6.0  # seconds a knocked-out walker lies there
const KILLED_FADE := 4.0  # seconds before a body fades
const FADE_TIME := 1.5
const FLINCH := 0.5  # seconds a blow stops a walker, before running
const GET_UP_TIME := 1.5  # standing up, before running off
const GET_UP_FLEE := 8.0  # seconds a walker who has got up runs for
const DODGE_STEP := 1.9  # metres a walker jumps aside from a car coming at them
const OFF_LINE := 1.2  # meters off their line from which somebody who got up goes back to it on foot
const DODGE_PACE := 6.0  # metres a second as they jump
const DODGE_STAY := 1.2  # seconds they stay there
const MEET := 4.5  # meters ahead at which one who comes the other way is seen...
const PASS := 0.33  # ...and how far each steps to their own right for the other
const PASS_PACE := 0.5  # meters a second to that side
const MEET_CHECK := 0.2  # seconds between looks
const DODGE_BACK := 1.0  # metres a second they drift back onto their line afterwards

var height := 0.0  # meters tall; 0 = as it comes
var path: PackedVector2Array  # street centreline
var half_width := 5.0
var side := 1.0  # 1 = right of the centreline going forwards, -1 = left
var player: Node3D
var who := ""  # one of Crowd.PEDESTRIANS; "" = any of them
var network: Array = []  # every drivable street: [{pts, w}], for respawning
var open_check := Callable()  # (Vector2) -> bool: no building there; empty = all open
var rng := RandomNumberGenerator.new()

var _seg := 0
var _t := 0.0  # metres along the current segment, from path[_seg]
var _dir := 1  # 1 = forwards along path, -1 = backwards
var _model: Node3D
var _anim := -1.0  # the speed the current animation is for; -1 = standing
var _moves: AnimationPlayer
var _flee := 0.0  # seconds of running left
var _chase_t := 0.0
var _respawn_t := 0.0
var _parked := false  # recycled with no open spot near the player: hidden until one opens
var pickpocket: Area3D  # pickpocket.gd: lift this walker's wallet with E
var rain := 0.0  # the shower's strength as this walker last saw it, 0..1
var has_umbrella := false  # carries one, put up while it rains
var _rain_t := 0.0
var _height := 1.75
var _umbrella: Node3D  # built the first time it is put up
var health: Health  # made on entering the tree
var staggered := false  # just hit: the next blow takes it down
var _stagger_left := 0.0
var _down_t := -1.0  # seconds on the ground; -1 while up
var _hold_t := 0.0  # standing still (getting up, or flinching)
var _shove := Vector3.ZERO  # m/s from a blow, dying away
var _hit_from := Vector3.ZERO  # the way to whoever struck: they turn to face it, and fall away from it
var _assaulted := false  # the player has already paid for hurting this walker this time
var _fading := false
var _body: StaticBody3D
var leave_when_far := false  # a carjacked driver: gone once far behind the player, not moved near them
var _throw: Thrown  # hit by a car and not come to rest yet
var _face_down := false  # fell forward, struck from behind
var _boarding = null  # getting out of a car that was taken from them (vehicles/boarding.gd)
var _spot := Vector3.ZERO  # where they stand after it
var _over := 0.0  # seconds left of climbing over a barrier
var _back := false  # up again off their line, on the way back to it
var _leap := Vector2.ZERO  # where such a jump takes them...
var _bumped := 0.0  # seconds since a slow car pushed them are still less than this
var _leap_t := 0.0  # ...and the seconds left of it and of staying there
var _pass := 0.0  # meters to the right of the line as the path runs, for somebody they meet...
var _pass_to := 0.0  # ...and where that is going
var _hurry := 1.0  # and how much quicker they step for one who is close already
var _pace := 1.0  # the share of their speed they walk at, less behind or for somebody
var _pace_to := 1.0
var _waited := 0.0
var _meet_t := 0.0
var _lean := 0.0  # radians they are turned to that side meanwhile
var _dodge := Vector2.ZERO  # sideways offset from the walking line after jumping out of a car's way

# One set of umbrella meshes and materials for everyone: a cheap cone and a stick.
static var _canopy_mesh: Mesh
static var _stick_mesh: Mesh
static var _umbrella_mats := {}

## How a walker reacts to rain of strength r: {"speed": times SPEED, "umbrella": up
## or not for one who carries one}. was_up gives the fold/unfold some slack, so an
## umbrella doesn't flicker while a shower fades.
static func rain_reaction(r: float, was_up := false) -> Dictionary:
	r = clampf(r, 0.0, 1.0)
	return {"speed": lerpf(1.0, RAIN_HURRY, smoothstep(0.1, 0.6, r)),
		"umbrella": r >= (UMBRELLA_DOWN if was_up else UMBRELLA_UP)}

## The rain now, from the weather node (weather.gd), or 0 when there is none.
static func rain_in(tree: SceneTree) -> float:
	var w: Node = tree.get_first_node_in_group("weather") if tree else null
	return float(w.rain) if w and "rain" in w else 0.0

func umbrella_up() -> bool:
	return _umbrella != null and _umbrella.visible

## Sends every walker within scare_dist of at running, and returns how many were
## within WITNESS_DIST: those saw it. skip (a pickpocket's victim) is left out.
static func react_to_crime(tree: SceneTree, at: Vector3, scare_dist := SCARE_DIST, skip: Node = null) -> int:
	var seen := 0
	for w in tree.get_nodes_in_group("pedestrians"):
		if w == skip or w.is_down():  # out cold, they see nothing
			continue
		var d := Vector2(w.position.x - at.x, w.position.z - at.z).length()
		if d <= scare_dist:
			w.scare(at)
			if d <= WITNESS_DIST:
				seen += 1
	return seen

## A point on the sidewalk: t metres from a towards b, CURB metres outside the
## roadway edge on the given side.
static func sidewalk_point(a: Vector2, b: Vector2, t: float, half_w: float, s: float) -> Vector2:
	var fwd := (b - a).normalized()
	var right := Vector2(-fwd.y, fwd.x)
	return a + fwd * t + right * s * (half_w + CURB)

## A random sidewalk spot NEAR_MIN..NEAR_MAX (or min_d..max_d) from from, as
## {pts, w, seg, t, side}, or {} if no street is in range.
static func pick_spot(net: Array, from: Vector2, r: RandomNumberGenerator, min_d := NEAR_MIN, max_d := NEAR_MAX) -> Dictionary:
	var cands := []
	for street in net:
		var pts: PackedVector2Array = street.pts
		for i in pts.size() - 1:
			var seg_len := pts[i].distance_to(pts[i + 1])
			var t := 2.0
			while t < seg_len - 2.0:
				for s in [1.0, -1.0]:
					var d := sidewalk_point(pts[i], pts[i + 1], t, street.w * 0.5, s).distance_to(from)
					if d >= min_d and d <= max_d:
						cands.append({"pts": pts, "w": street.w, "seg": i, "t": t, "side": s})
				t += 10.0
	if cands.is_empty():
		return {}
	return cands[r.randi() % cands.size()]

func _ready() -> void:
	add_to_group("pedestrians")
	if who == "":
		who = Crowd.PEDESTRIANS[rng.randi() % Crowd.PEDESTRIANS.size()]
	_height = rng.randf_range(1.58, 1.74) if who.contains("Female") else rng.randf_range(1.7, 1.88)
	if height > 0.0:
		_height = height
	_model = Crowd.person(who, _height)
	has_umbrella = rng.randf() < UMBRELLA_SHARE
	_rain_t = rng.randf() * RAIN_CHECK  # spread the weather checks over the frames
	if _model:
		add_child(_model)
	pickpocket = load("res://scripts/pickpocket.gd").new()
	pickpocket.victim = self
	add_child(pickpocket)
	add_to_group("fightable")
	health = Health.new()
	health.name = "Health"
	health.max_hp = MAX_HP
	add_child(health)
	health.hurt.connect(_on_hurt)
	health.downed.connect(_on_downed)
	# People layer only: shots hit it, the player and the traffic (world layer) don't.
	_body = StaticBody3D.new()
	_body.collision_layer = 2
	_body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.7
	cs.shape = cap
	cs.position.y = 0.9
	_body.add_child(cs)
	add_child(_body)

func start(pts: PackedVector2Array, hw: float, seg: int, s: float, dir: int, t := -1.0) -> void:
	path = pts
	half_width = hw
	side = s
	_seg = clampi(seg, 0, path.size() - 2)
	_dir = 1 if dir >= 0 else -1
	_t = t if t >= 0.0 else (0.0 if _dir == 1 else _seg_len())
	_flee = 0.0
	_dodge = Vector2.ZERO
	_pass = 0.0
	_leap_t = 0.0
	_place()

## Runs from at along the sidewalk for FLEE_TIME. A walker already running keeps
## its way, so one that has turned back at a wall doesn't run into it again.
func scare(at: Vector3) -> void:
	if path.size() < 2 or is_down():
		return
	if _flee <= 0.0:
		var fwd := path[_seg + 1] - path[_seg]
		var away := Vector2(position.x - at.x, position.z - at.z)
		_dir = 1 if away.dot(fwd) >= 0.0 else -1
		_place()
	_flee = FLEE_TIME

## Runs from `at` for `secs` seconds (a carjacked driver runs longer than a scared walker).
func flee_from(at: Vector3, secs: float) -> void:
	scare(at)
	_flee = maxf(_flee, secs)

## A car at `from`, travelling along `dir` at `spd` m/s, is coming at them: they run, and
## if it is slow enough to see coming (DODGE_SPEED) they jump DODGE_STEP aside, away
## from its line first. Returns true if they jumped.
func dodge(from: Vector3, dir: Vector3, spd: float) -> bool:
	if path.size() < 2 or is_down():
		return false
	scare(from)
	if spd > load("res://scripts/vehicles/drivable_car.gd").DODGE_SPEED:
		return false
	var d := Vector2(dir.x, dir.z).normalized()
	var across := Vector2(-d.y, d.x)
	var off := Vector2(position.x - from.x, position.z - from.z)
	var to := across * DODGE_STEP * (1.0 if off.dot(across) >= 0.0 else -1.0)
	if is_inside_tree() and _boxed(get_world_3d().direct_space_state, position + Vector3(0, 0.8, 0), Vector3(to.x, 0.0, to.y)):
		to = -to  # a wall there
	_leap = _dodge + to
	_leap_t = DODGE_STEP / DODGE_PACE + DODGE_STAY
	return true

## A slow car pushes them, `way` in m/s, for this tick: they stumble along with it, then run.
func nudged(car: Node3D, way: Vector3, delta: float) -> void:
	if is_down() or _boarding != null:
		return
	_leap_t = 0.0
	var by := way * delta
	if not is_inside_tree() or not _boxed(get_world_3d().direct_space_state, position + Vector3(0, 0.8, 0), by + way.normalized() * 0.4, [car.get_rid()]):
		_put(position + by)
	if _bumped <= 0.0:
		scare(car.global_position)
		_hit_from = (car.global_position - position) * Vector3(1, 0, 1)
		_hold_t = FLINCH
		if _model:
			Art.play(_model, &"hit_head", 1.0, 0.08)
			_anim = -2.0
	_bumped = FLINCH
	_hold_t = maxf(_hold_t, 0.1)  # not a step of their own while it pushes
	if _model:
		Steps.walk(_model, way.length())

## The way the walker's current stretch of sidewalk runs, as a unit vector (the poses and
## the autotest stand a car or the player relative to it).
func segment_dir() -> Vector2:
	return (path[_seg + 1] - path[_seg]).normalized()

func fleeing() -> bool:
	return _flee > 0.0

func _seg_len() -> float:
	return path[_seg].distance_to(path[_seg + 1])

func _open(seg: int) -> bool:
	if not open_check.is_valid():
		return true
	var a := path[seg]
	var b := path[seg + 1]
	return open_check.call(sidewalk_point(a, b, a.distance_to(b) * 0.5, half_width, side))

## Walks dist metres along the sidewalk, turning back at the end of the street,
## before a stretch whose sidewalk runs into a building, or LOOK metres short of
## a building or a shop front part way along. One who starts out at a front (a
## carjacked driver can) walks on out of it.
func advance(dist: float) -> void:
	var was := [_seg, _t, _dir]
	if not _step_clear(dist):
		_seg = was[0]
		_t = was[1]
		_dir = -was[2]
	_place()

## Takes a step and returns whether the way is clear there and LOOK metres on. The
## caller puts the walker back if it isn't.
func _step_clear(dist: float) -> bool:
	var started_in := _front_at(_t)
	_step(dist)
	var ahead := _t + _dir * LOOK
	return _open_at(_t) and _open_at(ahead) and (started_in or not (_front_at(_t) or _front_at(ahead)))

## Whether the walker could turn round and go TURN_ROOM metres before a building, a shop
## front or the end of the street.
func _room_behind() -> bool:
	var was := [_seg, _t, _dir]
	_dir = -_dir
	var clear: bool = _step_clear(TURN_ROOM) and _dir == -was[2]
	_seg = was[0]
	_t = was[1]
	_dir = was[2]
	return clear

func _open_at(t: float) -> bool:
	return not open_check.is_valid() or open_check.call(_sidewalk_at(t))

func _front_at(t: float) -> bool:
	return is_inside_tree() and at_front(get_tree(), _sidewalk_at(t))

## The sidewalk t metres along the current stretch, kept within it.
func _sidewalk_at(t: float) -> Vector2:
	var a := path[_seg]
	var b := path[_seg + 1]
	return sidewalk_point(a, b, clampf(t, 0.0, a.distance_to(b)), half_width, side)

## Whether someone walking at p would be in a shop's front. Fronts have no collider, so
## open_check doesn't see them.
static func at_front(tree: SceneTree, p: Vector2) -> bool:
	return tree.get_nodes_in_group("businesses").any(func(b): return b.in_front(p, BODY))

func _step(dist: float) -> void:
	_t += dist * _dir
	if _dir == 1 and _t > _seg_len():
		if _seg + 1 < path.size() - 1 and _open(_seg + 1):
			_t -= _seg_len()
			_seg += 1
			_t = minf(_t, _seg_len())
		else:
			_t = _seg_len()
			_dir = -1
	elif _dir == -1 and _t < 0.0:
		if _seg > 0 and _open(_seg - 1):
			var over := -_t
			_seg -= 1
			_t = maxf(_seg_len() - over, 0.0)
		else:
			_t = 0.0
			_dir = 1

## The way the walker is facing, on the ground plane.
func heading3() -> Vector3:
	var f := (path[_seg + 1] - path[_seg]).normalized() * _dir
	return Vector3(f.x, 0, f.y)

## True if pos is right in front of the walker (within 1.2 m ahead, 0.6 m to the side).
func blocked_by(pos: Vector3) -> bool:
	var d := pos - position
	d.y = 0.0
	var f := heading3()
	var ahead := d.dot(f)
	var across := absf(d.dot(Vector3(-f.z, 0, f.x)))
	return ahead > 0.0 and ahead < 1.2 and across < 0.6

func _place() -> void:
	var p := sidewalk_point(path[_seg], path[_seg + 1], _t, half_width, side)
	p += round_groups(p) + _dodge + _right() * _pass
	position = Vector3(p.x, 0.0, p.y)
	var f := heading3()
	rotation.y = atan2(f.x, f.z)

func _right() -> Vector2:
	return -segment_dir().orthogonal()

## Whether they could walk this far to the side of their line, with a shoulder to spare.
func _has_room(aside: float) -> bool:
	var at := sidewalk_point(path[_seg], path[_seg + 1], _t, half_width, side)
	at += round_groups(at) + _right() * aside
	return (not open_check.is_valid() or open_check.call(at + _right() * signf(aside) * 0.2)) and not at_front(get_tree(), at)

## Steps aside for whoever comes the other way or stands there, and back once they are by: to the
## right, or away from one whose line is on the right already. Where there is no room they stay on
## their line. Behind somebody they keep a step's distance, and at a corner the one who would be
## there second lets the other by.
func _give_way(speed: float, delta: float) -> void:
	_meet_t -= delta
	if _meet_t <= 0.0 and is_inside_tree():
		_meet_t = MEET_CHECK
		var step := 0.0
		var near := MEET
		var f := heading3()
		_pace_to = 1.0
		for o in get_tree().get_nodes_in_group("pedestrians"):
			if o == self or not o.visible or o.path.size() < 2:
				continue
			var d: Vector3 = o.position - position
			var ahead := d.dot(f)
			var across := absf(d.dot(Vector3(-f.z, 0, f.x)))
			if absf(ahead) > MEET or across > MEET:
				continue
			var g: Vector3 = o.heading3()
			var going: float = maxf(o._anim, 0.0)
			if going > 0.2 and absf(g.dot(f)) < 0.7:
				_pace_to = minf(_pace_to, wait_for(d, f, g, get_instance_id() > o.get_instance_id()))
				continue
			var first: bool = ahead > 0.0 or ahead == 0.0 and get_instance_id() > o.get_instance_id()
			if first and ahead < 0.9 and across < 0.45 and g.dot(f) > 0.7:
				_pace_to = minf(_pace_to, 0.5)
			if ahead < -0.6 or ahead > near or across > 1.0:
				continue
			var their := going * g.dot(f)  # how fast they go my way
			if their < -0.5 or speed - their > 0.5:
				near = ahead
				var line: Vector2 = o._line() - _line()
				step = step_aside(line.dot(Vector2(-f.z, f.x)))
				if their < -0.5 and o._has_room(step * o._dir):
					step *= 0.5  # they do the other half
		_pass_to = step * _dir
		if _pass_to != 0.0 and not _has_room(_pass_to):
			_pass_to = 0.0
		_hurry = 2.5 if near < 1.8 else 1.0
		_waited = _waited + MEET_CHECK if _pace_to < 0.3 else maxf(0.0, _waited - MEET_CHECK)
		if _flee > 0.0 or _waited > 4.0:
			_pace_to = 1.0  # nobody waits forever
	_pace = move_toward(_pace, _pace_to, 3.0 * delta)
	_pass = move_toward(_pass, _pass_to, PASS_PACE * _hurry * minf(speed / SPEED, 2.0) * delta)

## How far to the right to step, to have two shoulders' room from somebody whose line is `line`
## meters to the right of yours: below 0 it is to the left.
static func step_aside(line: float) -> float:
	return minf(line - PASS * 2.0, 0.0) if line > 0.25 else maxf(line + PASS * 2.0, 0.0)

## The share of their pace, 0 to 1, at which somebody walking along f goes on when another, d away,
## crosses their way along g: the second one there waits a step before it. `last` breaks a tie.
static func wait_for(d: Vector3, f: Vector3, g: Vector3, last: bool) -> float:
	var turn := f.x * g.z - f.z * g.x
	if absf(turn) < 0.1:
		return 1.0
	var mine := (d.x * g.z - d.z * g.x) / turn  # meters to where the ways cross
	var theirs := (d.x * f.z - d.z * f.x) / turn
	if mine < 0.2 or mine > MEET or theirs < -0.8 or absf(mine - theirs) > 1.1:
		return 1.0
	if mine < theirs - 0.05 or mine < theirs + 0.05 and not last:
		return 1.0
	return clampf((mine - 0.7) * 0.5, 0.0, 0.5)

## Where people sit out on the sidewalk (world/regulars.gd), and how far out a walker goes round them:
## [{"at": Vector2 on the walkers' line, "along": Vector2 the wall's way, "half": meters, "by": Vector2}].
static var groups: Array = []

## The same for what stands in their way for good, a sign or a lamp: 8 m cell -> [group].
static var posts := {}

## Finds the posts (`at`: [[Vector2, meters round it]]) that stand on the walkers' lines along
## `streets`, for them to go round. `is_open`: (Vector2) -> bool, no wall there.
static func note_posts(at: Array, streets: Array, is_open := Callable()) -> void:
	posts = {}
	var by := {}
	for p in at:
		by.get_or_add(Vector2i((p[0] / 8.0).floor()), []).append(p)
	for st in streets:
		for i in st.pts.size() - 1:
			for s in [-1.0, 1.0]:
				var a := sidewalk_point(st.pts[i], st.pts[i + 1], 0.0, st.w * 0.5, s)
				var b: Vector2 = a + st.pts[i + 1] - st.pts[i]
				for cell in _cells(Rect2(a, Vector2.ZERO).expand(b).grow(1.0)):
					for p in by.get(cell, []):
						var on := Geometry2D.get_closest_point_to_segment(p[0], a, b)
						var gap: float = p[1] + BODY + 0.1 - on.distance_to(p[0])
						if gap <= 0.0:
							continue
						var along := (b - a).normalized()
						var off := along.orthogonal() * (1.0 if (on - p[0]).dot(along.orthogonal()) >= 0.0 else -1.0)
						if is_open.is_valid() and not is_open.call(on + off * (gap + 0.2)):  # a wall there: by on the other side
							off = -off
							gap = p[1] + BODY + 0.1 + on.distance_to(p[0])
						var g := {"at": on, "along": along, "half": p[1] + BODY, "by": off * gap}
						for near in _cells(Rect2(on, Vector2.ZERO).grow(3.0)):
							posts.get_or_add(near, []).append(g)

static func _cells(box: Rect2) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for x in range(floori(box.position.x / 8.0), floori(box.end.x / 8.0) + 1):
		for y in range(floori(box.position.y / 8.0), floori(box.end.y / 8.0) + 1):
			out.append(Vector2i(x, y))
	return out

## How far off their line a walker at p is, to go round whoever sits there.
static func round_groups(p: Vector2) -> Vector2:
	var out := Vector2.ZERO
	for g in groups:
		var d: Vector2 = p - g.at
		if absf(d.x) > 9.0 or absf(d.y) > 9.0:
			continue
		var along: Vector2 = g.along
		if absf(d.dot(along.orthogonal())) < 1.2:
			out += g.by * (1.0 - smoothstep(g.half, g.half + 2.6, absf(d.dot(along))))
	for g in posts.get(Vector2i((p / 8.0).floor()), []):
		var d: Vector2 = p - g.at
		# Fading to the sides too: at a corner somebody comes by on the other street's line.
		out += g.by * (1.0 - smoothstep(g.half, g.half + 2.0, absf(d.dot(g.along)))) * (1.0 - smoothstep(0.3, 1.2, absf(d.dot(g.along.orthogonal()))))
	return out

## Anybody who isn't in the fight: a walker, or one of the regulars.
static func is_civilian(n: Node) -> bool:
	return n.is_in_group("pedestrians") or n.is_in_group("regulars")

## Moves to a sidewalk spot NEAR_MIN..NEAR_MAX from pp (a ground-plane point), if there is an
## open one, clear of shop fronts. False if not.
func respawn_near(pp: Vector2) -> bool:
	var spot := pick_spot(network, pp, rng)
	if spot.is_empty():
		return false
	var at := sidewalk_point(spot.pts[spot.seg], spot.pts[spot.seg + 1], spot.t, spot.w * 0.5, spot.side)
	if (open_check.is_valid() and not open_check.call(at)) or (is_inside_tree() and at_front(get_tree(), at)):
		return false
	if is_inside_tree() and get_tree().get_nodes_in_group("pedestrians").any(func(o): return o != self and o.visible and Vector2(o.position.x, o.position.z).distance_to(at) < 2.0):
		return false
	start(spot.pts, spot.w * 0.5, spot.seg, spot.side, 1 if rng.randf() < 0.5 else -1, spot.t)
	return true

func _physics_process(delta: float) -> void:
	if path.size() < 2:
		return
	if _parked:
		_retry_respawn(delta)
		return
	if _boarding != null:
		_step_out(delta)
		return
	if is_down():
		if _throw:
			_fly(delta)
		else:
			_face_blow(delta)
		tick_down(delta)
		return
	if _stagger_left > 0.0:
		_stagger_left -= delta
		staggered = _stagger_left > 0.0
	_bumped -= delta
	if _hold_t > 0.0:
		_hold_t -= delta
		_face_blow(delta)
		if _shove.length() > 0.1:
			_stumble(delta)
		return
	if _back:
		_flee = maxf(0.0, _flee - delta)
		_go_back(delta)
		return
	if _leap_t > 0.0:
		_leap_t -= delta
		_dodge = _dodge.move_toward(_leap, DODGE_PACE * delta)
		_place()
	elif _dodge != Vector2.ZERO:
		_dodge = _dodge.move_toward(Vector2.ZERO, DODGE_BACK * delta)
		_place()
	if player and not network.is_empty():
		var pp := Vector2(player.global_position.x, player.global_position.z)
		if Vector2(position.x, position.z).distance_to(pp) > RESPAWN_DIST:
			if leave_when_far:
				queue_free()
				return
			# Scanning every street is slow, so a walker with no open spot waits before trying again.
			_respawn_t -= delta
			if _respawn_t > 0.0:
				return
			_respawn_t = RESPAWN_RETRY
			respawn_near(pp)
			return
	_chase_t -= delta
	if player and _chase_t <= 0.0:
		_chase_t = CHASE_CHECK
		if chased_near(player.global_position):
			scare(player.global_position)
	_rain_t -= delta
	if _rain_t <= 0.0:
		_rain_t = RAIN_CHECK
		set_rain(rain_in(get_tree()) if is_inside_tree() else 0.0)
	var stroll: float = SPEED * rain_reaction(rain).speed
	var speed: float = stroll
	if _flee > 0.0:
		_flee -= delta
		speed = RUN_SPEED
		if player and blocked_by(player.global_position):
			if _room_behind():
				_dir = -_dir  # the other way, not through the player
			else:
				speed = 0.0  # caught, with nowhere to run
	elif player and blocked_by(player.global_position):
		speed = 0.0
	if speed > 0.0:
		var yaw := rotation.y
		var was := _pass
		_give_way(speed, delta)
		speed *= _pace
		advance(speed * delta)
		_lean = lerpf(_lean, atan2((was - _pass) * _dir, maxf(speed, 0.7) * delta), 1.0 - exp(-8.0 * delta))
		rotation.y += _lean
		if _hit_from != Vector3.ZERO:  # round again to run, not in one frame
			var ahead := rotation.y
			rotation.y = lerp_angle(yaw, ahead, 1.0 - exp(-14.0 * delta))
			if absf(angle_difference(rotation.y, ahead)) < 0.1:
				_hit_from = Vector3.ZERO
	var pace := maxf(snappedf(speed, 0.1), 0.1) if speed > 0.05 else -1.0
	if _model and (pace != _anim or _moves == null or not _moves.is_playing()):
		_moves = Art.anim_player(_model)
		Look.move(_model, maxf(pace, 0.0))
	_anim = pace
	if _model:
		Ground.follow(_model, position, delta)

## Takes in the rain strength r: the walking pace follows it in _physics_process,
## and one who carries an umbrella puts it up or folds it.
func set_rain(r: float) -> void:
	rain = clampf(r, 0.0, 1.0)
	if not has_umbrella:
		return
	var up: bool = rain_reaction(rain, umbrella_up()).umbrella
	if up and _umbrella == null:
		_umbrella = _make_umbrella()
		add_child(_umbrella)
	if _umbrella:
		_umbrella.visible = up

## A dark canopy on a stick, held a little to the right above the head.
func _make_umbrella() -> Node3D:
	if _canopy_mesh == null:
		var c := CylinderMesh.new()
		c.top_radius = 0.04
		c.bottom_radius = 0.55
		c.height = 0.22
		c.radial_segments = 8
		c.rings = 1
		c.cap_bottom = false
		_canopy_mesh = c
		var s := CylinderMesh.new()
		s.top_radius = 0.012
		s.bottom_radius = 0.012
		s.height = 0.8
		s.radial_segments = 4
		s.rings = 1
		_stick_mesh = s
	var col: Color = UMBRELLA_COLORS[rng.randi() % UMBRELLA_COLORS.size()]
	if not _umbrella_mats.has(col):
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = 0.35  # wet fabric has a sheen
		m.cull_mode = BaseMaterial3D.CULL_DISABLED  # seen from below as well
		_umbrella_mats[col] = m
	var u := Node3D.new()
	u.name = "Umbrella"
	u.position = Vector3(-0.12, _height - 0.6, 0.05)  # hand at the shoulder, canopy just over the head
	var stick := MeshInstance3D.new()
	stick.mesh = _stick_mesh
	stick.material_override = _umbrella_mats[col]
	stick.position.y = 0.4
	stick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	u.add_child(stick)
	var canopy := MeshInstance3D.new()
	canopy.mesh = _canopy_mesh
	canopy.material_override = _umbrella_mats[col]
	canopy.position.y = 0.8 + 0.11 - 0.05
	u.add_child(canopy)
	return u

## True if cops are chasing the player and the player is within SCARE_DIST. "Chasing" is
## the street rules' "too hot" (StreetRules is loaded lazily: it preloads this script).
func chased_near(pos: Vector3) -> bool:
	if not load("res://scripts/street_rules.gd").too_hot() or not is_inside_tree() or get_tree().get_nodes_in_group("cops").is_empty():
		return false
	return Vector2(position.x - pos.x, position.z - pos.z).length() <= SCARE_DIST

## True while knocked out or killed.
func is_down() -> bool:
	return health != null and health.is_down()

## Open to a takedown for `seconds` (Melee.strike calls this on a third hit or a knockdown weapon).
func stagger(seconds: float) -> void:
	if is_down():
		return
	staggered = true
	_stagger_left = seconds

## A blow sends the walker back a step or two, `way` in m/s. They find their line again as after a dodge.
func shove(way: Vector3) -> void:
	if not is_down():
		_shove = Vector3(way.x, 0.0, way.z)

func _face_blow(delta: float) -> void:
	if _hit_from != Vector3.ZERO and _down_t < 0.4:
		rotation.y = lerp_angle(rotation.y, atan2(_hit_from.x, _hit_from.z), 1.0 - exp(-16.0 * delta))

## A car hit them (thrown.gd): from here on that says where they are, until they lie still.
func thrown(t: Thrown) -> void:
	if not is_down():
		return
	_throw = t
	_fall(t.face_down)

## A car rolls over the spot where they lie.
func roll_aside(car: Node3D, half: Vector2) -> void:
	if is_down() and _throw == null:
		_throw = Thrown.roll_aside(self, car, half, _face_down)

func _fly(delta: float) -> void:
	_put(_throw.step(self, delta))
	rotation.y = lerp_angle(rotation.y, _throw.yaw, 1.0 - exp(-16.0 * delta))
	if _model:
		Ground.follow(_model, position, delta)
		_model.position.y = maxf(_model.position.y, Ground.height_at(Vector2(position.x, position.z)) + _throw.height)
	if not _throw.moving():
		_throw = null

func _put(at: Vector3) -> void:
	_dodge += Vector2(at.x - position.x, at.z - position.z)
	position = Vector3(at.x, 0.0, at.z)

## Down on the back, or forward on the face when it came from behind.
func _fall(forward: bool) -> void:
	_face_down = forward
	if _model:
		Art.play(_model, &"fall_dead" if health.outcome() == &"killed" else &"fall_front" if forward else &"fall_ko", 1.0, 0.1)

## Out of `car`, their own until now, by the door on `door_side`, to stand at `spot`; from there
## they run to their line.
func leave_car(car: Node3D, door_side: float, spot: Vector3) -> void:
	if _model == null:
		return
	_boarding = Boarding.out_of(car, _model, door_side)
	_spot = Vector3(spot.x, 0.0, spot.z)
	_model.position.y = 0.0
	add_to_group("lying")  # traffic waits for them
	Look.sit(_model, car.seat().y, Cars.about(car.model))
	_model.position.y = 0.0
	_step_out(0.0)

## Seconds until they are out of the car.
func leaving() -> float:
	return _boarding.total() - _boarding.t if _boarding else 0.0

func _step_out(delta: float) -> void:
	var car = _boarding.car  # untyped: it may be gone
	if is_instance_valid(car) and not car.is_queued_for_deletion() and not is_down():
		_boarding.step(delta)
	else:
		_boarding.t = INF
	if _boarding.done():
		if is_instance_valid(car):
			car.body.open_door(_boarding.side, false)
		_boarding = null
		Look.stand(_model)
		rotation = Vector3(0.0, rotation.y, 0.0)
		_put(_spot)
		_model.position.y = Ground.height_at(Vector2(_spot.x, _spot.z))
		_find_line()
		_back = true
		_anim = -2.0
		return
	var there := Transform3D(Basis(Vector3.UP, car.global_rotation.y + _boarding.side * PI * 0.5), _spot + Vector3(0, Ground.height_at(Vector2(_spot.x, _spot.z)), 0))
	global_transform = (car.seen_transform() * car.body.lean() * _boarding.pose()).interpolate_with(there, _boarding.landed())

## The stretch of sidewalk nearest to where they are now is their line from here on, and they go to it.
func _find_line() -> void:
	_pass = 0.0
	var here := Vector2(position.x, position.z)
	var best := INF
	for i in path.size() - 1:
		for s in [side, -side]:
			var a := sidewalk_point(path[i], path[i + 1], 0.0, half_width, s)
			var b := a + path[i + 1] - path[i]
			var at := Geometry2D.get_closest_point_to_segment(here, a, b)
			var far := at.distance_to(here) + (0.0 if s == side else 0.5)
			if far < best and (not open_check.is_valid() or open_check.call(at)):
				best = far
				_seg = i
				side = s
				_t = a.distance_to(at)
	_dodge = here - _line()
	_back = _dodge.length() > OFF_LINE

func _line() -> Vector2:
	var p := sidewalk_point(path[_seg], path[_seg + 1], _t, half_width, side)
	return p + round_groups(p)

## Off the road and back to their line on foot, round what stands in the way.
func _go_back(delta: float) -> void:
	var way := -_dodge.normalized()
	var from := position + Vector3(0, 0.6, 0)
	if is_inside_tree():
		var on := Vector3(way.x, 0.0, way.y)
		var side_step := on.cross(Vector3.UP) * 0.35
		var space := get_world_3d().direct_space_state
		for s in [side_step, -side_step]:
			if _over <= 0.0 and _boxed(space, from + s, on * 1.1) and not _boxed(space, from + Vector3(0, OVER_HIGH, 0), on * 2.5):
				_over = OVER_TIME  # a barrier no higher than their chest: over it
			if _over <= 0.0 and space.intersect_ray(PhysicsRayQueryParameters3D.create(from + s, from + s + on * 1.1, Thrown.HARD)):
				way = Vector2(heading3().x, heading3().z)
				_t = clampf(_t + _dir * RUN_SPEED * delta, 0.0, _seg_len())
				if _t <= 0.0 or _t >= _seg_len():
					_dir = -_dir
				break
	var at := Vector2(position.x, position.z) + way * minf(RUN_SPEED * delta, _dodge.length())
	position = Vector3(at.x, 0.0, at.y)
	_dodge = at - _line()
	rotation.y = lerp_angle(rotation.y, atan2(way.x, way.y), 1.0 - exp(-10.0 * delta))
	if _model:
		Look.move(_model, RUN_SPEED)
		Ground.follow(_model, position, delta)
		if _over > 0.0:
			_over = maxf(0.0, _over - delta)
			_model.position.y = OVER_HIGH * sin(PI * (1.0 - _over / OVER_TIME))
	_anim = RUN_SPEED
	if _dodge.length() < 0.15:
		_back = false
		_hit_from = Vector3(way.x, 0.0, way.y)  # turned into their way gently, not in one frame
		remove_from_group("lying")

static func _boxed(space: PhysicsDirectSpaceState3D, from: Vector3, by: Vector3, but: Array[RID] = []) -> bool:
	return not space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + by, Thrown.HARD, but)).is_empty()

func _struck(source: Node) -> void:
	if source is Node3D and source.is_inside_tree() and is_inside_tree():
		_hit_from = (source.global_position - global_position) * Vector3(1, 0, 1)

func _stumble(delta: float) -> void:
	_shove *= exp(-Melee.PUSH_FADE * delta)
	var by := Vector2(_shove.x, _shove.z) * delta
	if not open_check.is_valid() or open_check.call(Vector2(position.x, position.z) + by):
		_dodge += by
		position += Vector3(by.x, 0.0, by.y)
		if _model:
			Steps.walk(_model, _shove.length())

func _on_hurt(_amount: float, kind: int, source: Node) -> void:
	var by_player := source != null and is_instance_valid(source) and source.is_in_group("player")
	# Heat and rep once per downing, however many blows it takes.
	if by_player and not _assaulted:
		_assaulted = true
		GameState.add_heat_event(&"assault_civilian")
		GameState.add_rep_for(&"civilian")
	if health.is_down():
		return
	if kind == Damage.MELEE:
		_struck(source)
		stagger(STAGGER_TIME)  # a flinch: one more blow drops them
		if _model:
			Art.play(_model, &"hit", 1.0, 0.08)
			_hold_t = maxf(_hold_t, FLINCH)
	if source is Node3D and source.is_inside_tree():
		scare(source.global_position)

func _on_downed(_kind: int, source: Node) -> void:
	_down_t = 0.0
	_flee = 0.0
	_shove = Vector3.ZERO
	_struck(source)
	var forward := _hit_from != Vector3.ZERO and Thrown.from_behind(self, _hit_from)
	if forward:
		_hit_from = -_hit_from  # not round toward whoever did it
	_throw = null
	_back = false
	staggered = false
	_stagger_left = 0.0
	_anim = -2.0
	if _body:
		_body.collision_layer = 0  # shots pass over a body on the ground
	remove_from_group("fightable")
	add_to_group("lying")
	_fall(forward)
	if health.outcome() == &"killed" and source != null and is_instance_valid(source) and source.is_in_group("player"):
		GameState.add_heat_event(&"kill")

## Time on the ground: a knocked-out walker gets up after KO_GET_UP; a killed one fades.
## Public so tests step it without a scene.
func tick_down(delta: float) -> void:
	if _down_t < 0.0:
		return
	_down_t += delta
	if health.outcome() == &"killed":
		if _down_t >= KILLED_FADE and not _fading:
			_fade_out()
	elif _down_t >= KO_GET_UP and _throw == null:
		_get_up()

func _revive() -> void:
	_throw = null
	_back = false
	remove_from_group("lying")
	health.revive(1.0)
	_down_t = -1.0
	_assaulted = false
	_fading = false
	if _body:
		_body.collision_layer = 2
	add_to_group("fightable")

## Back on their feet at full health, and running away from the player.
func _get_up() -> void:
	_revive()
	_hold_t = GET_UP_TIME
	_shove = Vector3.ZERO
	_anim = -2.0
	if _model:
		Art.play(_model, &"get_up_front" if _face_down else &"get_up", 1.0, 0.1)
	if path.size() > 1:
		_find_line()
	if _back:
		add_to_group("lying")  # the cars wait until they are off the road
	var turned := rotation.y
	var from := player.global_position if player else position - heading3()
	scare(from)
	rotation.y = turned  # they turn when they run
	_hit_from = Vector3(sin(turned), 0.0, cos(turned))
	_flee = GET_UP_FLEE

func _fade_out() -> void:
	_fading = true
	if not is_inside_tree():
		_recycle()
		return
	var tw := create_tween().set_parallel(true)
	for mi in find_children("*", "GeometryInstance3D", true, false):
		tw.tween_property(mi, "transparency", 1.0, FADE_TIME)
	tw.chain().tween_callback(_recycle)

## A faded body is replaced by a walker on a sidewalk near the player. With no open spot
## to be had it waits out of sight and tries again (see park()), so gun kills don't thin
## the streets for good.
func _recycle() -> void:
	if not player or network.is_empty():
		queue_free()
		return
	for mi in find_children("*", "GeometryInstance3D", true, false):
		mi.transparency = 0.0
	_revive()
	if _model:
		Look.move(_model, 0.0)
	if not respawn_near(Vector2(player.global_position.x, player.global_position.z)):
		park()

## Hides the walker and takes it out of the street (fights, shots, witnesses, the
## pickpocket) until a spot near the player opens up; it tries every RESPAWN_RETRY
## seconds. Public for tests.
func park() -> void:
	_parked = true
	visible = false
	if _body:
		_body.collision_layer = 0
	remove_from_group("fightable")
	remove_from_group("pedestrians")
	_respawn_t = RESPAWN_RETRY

func is_parked() -> bool:
	return _parked

func _retry_respawn(delta: float) -> void:
	_respawn_t -= delta
	if _respawn_t > 0.0:
		return
	_respawn_t = RESPAWN_RETRY
	if player == null or not is_instance_valid(player):
		return
	if respawn_near(Vector2(player.global_position.x, player.global_position.z)):
		_parked = false
		visible = true
		if _body:
			_body.collision_layer = 2
		add_to_group("fightable")
		add_to_group("pedestrians")
