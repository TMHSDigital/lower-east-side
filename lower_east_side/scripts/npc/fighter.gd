extends CharacterBody3D
## One fighter brain, shared by rival crew members and cops: it sees in a cone, hears
## gunshots, threatens, fights with a melee weapon or a handgun, flees when badly hurt,
## calls friends of the same crew, and goes down like the player does (knocked out by
## fists and melee, killed by a gun). Spawners (cops, crews) set `crew`, `loadout`,
## `figure`, `hostile_to_player` and `home` before adding it to the tree.
##
## States: IDLE (stands at home), ALERT (heard something; goes to look), THREATEN (a
## hostile fighter that sees you squares up for a moment), FIGHT, FLEE (badly hurt, or
## walking off after getting up from a knockout), DOWN.
## A fighter that is not hostile never attacks; provoke() (or hurting it) makes it so.
## Cheap by design: it looks and decides about five times a second with at most one
## sight ray, and only casts steering feelers when the way ahead isn't already clear.

signal downed(outcome: StringName)
## Heard a gunshot it could reach (a cop spawner may want to send it).
signal heard_gunfire(pos: Vector3)
## About to leave the world: faded out after being killed, or fled out of sight.
signal gone

const Ground := preload("res://scripts/world/ground.gd")
const Crowd := preload("res://scripts/crowd.gd")
const Look := preload("res://scripts/look.gd")
const Health := preload("res://scripts/combat/health.gd")
const Melee := preload("res://scripts/combat/melee.gd")
const Sway := preload("res://scripts/sway.gd")
const Held := preload("res://scripts/held.gd")
const Steps := preload("res://scripts/steps.gd")
const Thrown := preload("res://scripts/thrown.gd")
const Gun := preload("res://scripts/combat/gun.gd")
const Targeting := preload("res://scripts/combat/targeting.gd")
const WeaponCatalog := preload("res://scripts/catalog/weapons.gd")
const Perception := preload("res://scripts/npc/perception.gd")
const StreetRules := preload("res://scripts/street_rules.gd")
const Waterfront := preload("res://scripts/world/waterfront.gd")

## What stops them: walls, decks, and the cars and fences along the curb.
const PARKED := 32 | 4  # world/dressing.gd's and car_target.gd's
enum State { IDLE, ALERT, THREATEN, FIGHT, FLEE, DOWN }

const MAX_HP := 60.0
const WALK_SPEED := 1.7
const RUN_SPEED := 5.2  # a little under a cop (6) and the player's sprint: you can get away
const THINK_EVERY := 0.2  # seconds between looks and decisions
const SIGHT_FOV := 110.0
const SIGHT_RANGE := 25.0
const THREATEN_TIME := 1.5  # how long a hostile fighter squares up before it comes at you
const THREATEN_CLOSE := 4.0  # come any closer while it squares up and it fights at once
const GIVE_UP_THREATEN := 3.0  # seconds out of sight before a threat is dropped
const LOSE_SIGHT_TIME := 6.0  # seconds out of sight in a fight before going to look
const ALERT_TIME := 8.0  # seconds spent looking before going home
const FLEE_FRAC := 0.25  # under this share of health a fighter runs, unless cornered
const CORNER_DIST := 3.0  # a fighter with no way out and you this close is cornered
const FLEE_SAFE_DIST := 35.0  # a fleeing fighter this far off and out of your sight is gone
const FLEE_GONE_DIST := 60.0  # ... and this far off, gone whatever
const KO_GET_UP := 15.0  # seconds a knocked-out fighter lies there
const KNOCKED_OVER := 1.3  # seconds one who is hit by a car, but not out, lies there
const KILLED_FADE := 20.0  # seconds a killed fighter lies there before fading
const FADE_TIME := 1.0
const GET_UP_TIME := 1.5  # seconds the get-up animation holds them still
const CALL_FRIENDS_RADIUS := 20.0
const SWING_WIND_UP := 0.25  # seconds from the start of a swing to the fist arriving, so it can be blocked
const STEP_UP := 2.0  # m/s a swing steps up to its target at most
const SWING_REST := 0.6  # added to the weapon's rate: fighters swing slower than you
const AIM_WIND_UP := 0.4  # seconds a gun is raised before each shot, so you can react
const GUN_NEAR := 6.0  # a gunman backs off inside this
const GUN_FAR := 12.0  # ... and closes in beyond it
const SHOT_REST := 0.5  # added to the gun's rate between shots
const SPREAD_BASE := 1.5  # degrees of aim error at point blank
const SPREAD_PER_M := 0.3  # ... and more per metre: worse at a distance
const EYE := Vector3(0, 1.6, 0)
const CHEST := Vector3(0, 1.3, 0)

## Fighters with the same crew id come to each other's aid ("" = alone).
var crew := ""
var hostile_to_player := false
## Weapon ids from WeaponCatalog: a melee weapon ("" = fists) and a gun ("" = none).
var loadout := {"melee": "", "gun": ""}
var health: Node  # Health
## True for a moment after a knockdown blow or a third combo hit: open to a takedown.
var staggered := false
var state: int = State.IDLE
## Who it fights: the player, unless a test or spawner sets someone else.
var target: Node3D
## Where it stands when idle; set to where it spawned if left at zero.
var home := Vector3.ZERO
## Shots fired so far (tests read it).
var shots_fired := 0
## Running speed in a fight or a flight; cops run a little faster than rivals.
var run_speed := RUN_SPEED

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _rng := RandomNumberGenerator.new()
var figure := "Male_Adult_07"  # who in crowd.gd they look like
var _model: Node3D
var _think_t := 0.0
var _state_t := 0.0
var _sees := false
var _unseen_t := 0.0
var _last_seen := Vector3.ZERO
var _investigate := Vector3.ZERO
var _move := Vector3.ZERO  # the heading chosen at the last think
var _side := 1.0
var _swing_t := -1.0  # counting down to the blow while a swing winds up
var _aim_t := -1.0  # counting down to the shot while a gun is raised
var _reload_t := 0.0
var _cool := 0.0  # until the next swing or shot may start
var _combo := -1
var _swing := &""  # the last one
var _since_swing := 99.0
var _rounds := 0
var _stagger_left := 0.0
var _hold_t := 0.0  # stands still (getting up)
var _down_t := 0.0
var _fading := false
var _throw: Thrown  # hit by a car and not come to rest yet
var _face_down := false  # fell forward, struck from behind
var _down_yaw := 0.0  # which way they turn as they fall
static var _feeler: SphereShape3D
var _shove := Vector3.ZERO  # pushed back by a blow, dying away
var _leaving := false  # got up from a knockout: walking off, not fighting

func _ready() -> void:
	add_to_group("fighters")
	add_to_group("fightable")
	add_to_group("hears_gunfire")
	collision_layer = 2  # people, like cops: not the world layer that blocks sight and swings
	collision_mask = 1 | Waterfront.OVERHEAD | PARKED
	_rng.randomize()
	_think_t = _rng.randf() * THINK_EVERY  # so a group of fighters don't all think in one frame
	if home == Vector3.ZERO:
		home = global_position
	health = Health.new()
	health.name = "Health"
	health.max_hp = MAX_HP
	health.regen_per_sec = 1.0
	add_child(health)
	health.hurt.connect(_on_hurt)
	health.downed.connect(_on_downed)
	var gun := WeaponCatalog.by_id(String(loadout.get("gun", "")))
	_rounds = int(gun.get("mag", 0))
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	add_child(cs)
	_model = Crowd.person(figure, 1.8)
	add_child(_model)

func _physics_process(delta: float) -> void:
	step(delta)

## One tick of the brain and body. The physics loop calls it; tests call it directly
## (with physics processing off) to run time forward.
func step(delta: float) -> void:
	if state == State.DOWN:
		_step_down(delta)
		return
	_state_t += delta
	_unseen_t += delta
	_since_swing += delta
	_cool = maxf(0.0, _cool - delta)
	_hold_t = maxf(0.0, _hold_t - delta)
	if staggered:
		_stagger_left -= delta
		if _stagger_left <= 0.0:
			staggered = false
	_think_t -= delta
	if _think_t <= 0.0:
		_think_t = maxf(_think_t + THINK_EVERY, 0.0)
		think()
		if state == State.DOWN or not is_inside_tree():
			return
	_act(delta)

## Looks (one sight ray at most), then decides the state and the heading.
func think() -> void:
	var t := _target()
	var dist := _flat_dist(t)
	if state == State.FLEE:
		_think_flee(t, dist)
		return
	# Only a hostile fighter acts on what it sees, so only it pays for the sight ray:
	# idle cops at low heat and crews standing in their turf look for nothing.
	_sees = hostile_to_player and t != null and not _is_down(t) and _can_see(t)
	if _sees:
		_unseen_t = 0.0
		_last_seen = t.global_position
	match state:
		State.IDLE:
			if hostile_to_player and _sees:
				_enter(State.THREATEN)
		State.ALERT:
			if hostile_to_player and _sees:
				_enter(State.FIGHT)
				call_friends()
			elif _state_t >= ALERT_TIME:
				_enter(State.IDLE)
		State.THREATEN:
			if not hostile_to_player or t == null or _is_down(t) or _unseen_t >= GIVE_UP_THREATEN:
				_enter(State.IDLE)
			elif _state_t >= THREATEN_TIME or (_sees and dist < THREATEN_CLOSE):
				_enter(State.FIGHT)
				call_friends()
		State.FIGHT:
			if not hostile_to_player or t == null or _is_down(t):
				_enter(State.IDLE)  # the fight is over
			elif _low_hp() and not _cornered(t):
				_enter(State.FLEE)
			elif _unseen_t >= LOSE_SIGHT_TIME:
				_investigate = _last_seen
				_enter(State.ALERT)
	_move = _heading(t, dist)

func _think_flee(t: Node3D, dist: float) -> void:
	if t == null:
		_despawn()
		return
	# Gone once far enough off and out of the player's sight (the one ray this look).
	if dist >= FLEE_GONE_DIST or (dist >= FLEE_SAFE_DIST and not _in_view_of(t)):
		_despawn()
		return
	var away := _flat(global_position - t.global_position)
	if away == Vector3.ZERO:
		away = -_facing()
	_move = _steer(away)
	if _move == Vector3.ZERO and dist < CORNER_DIST and not _leaving and hostile_to_player:
		_enter(State.FIGHT)  # cornered: nowhere to run, so fight

## Where to go this think, as a unit ground-plane heading (or zero to stand).
func _heading(t: Node3D, dist: float) -> Vector3:
	match state:
		State.IDLE:
			return _toward(home, 1.0, false)
		State.ALERT:
			return _toward(_investigate, 1.5, false)
		State.FIGHT:
			if t == null:
				return Vector3.ZERO
			var want := _flat(t.global_position - global_position)
			if _has_gun():
				if dist < GUN_NEAR:
					return _steer(-want)
				if dist <= GUN_FAR and _sees:
					return Vector3.ZERO
			elif dist <= float(_melee_weapon().range) * 0.8:
				return Vector3.ZERO
			var goal := Waterfront.way_to(global_position, t.global_position)
			if goal != t.global_position:  # up on a footbridge, or down from one
				return _steer(_flat(goal - global_position)) if goal.y < 1.0 and global_position.y < 1.0 else _flat(goal - global_position)
			return _steer(want, clampf(dist - 0.5, 0.3, 2.5))
	return Vector3.ZERO

func _toward(at: Vector3, close: float, clear_known: bool) -> Vector3:
	var want := at - global_position
	want.y = 0.0
	if want.length() <= close:
		return Vector3.ZERO
	return want.normalized() if clear_known else _steer(want.normalized())

func _act(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta
	else:
		velocity.y = 0.0
	var t := _target()
	var still := staggered or _hold_t > 0.0 or _swing_t >= 0.0 or _aim_t >= 0.0
	var speed := 0.0
	if not still:
		speed = run_speed if state in [State.FIGHT, State.FLEE] and not _leaving else WALK_SPEED
	velocity.x = _move.x * speed
	velocity.z = _move.z * speed
	if _swing_t >= 0.0 and t != null and not staggered:
		var gap := _flat_dist(t) - float(_melee_weapon().range) * 0.55
		var up := _flat(t.global_position - global_position) * clampf(gap / maxf(_swing_t, delta), 0.0, STEP_UP)
		velocity.x = up.x
		velocity.z = up.z
	var sway := Sway.of(_model)
	if sway and sway.holding():
		velocity.x = 0.0
		velocity.z = 0.0
	_shove *= exp(-Melee.PUSH_FADE * delta)
	var going := Vector2(velocity.x, velocity.z).length()  # on their own feet
	if _shove.length() > 0.1:
		velocity.x += _shove.x
		velocity.z += _shove.z
	move_and_slide()
	if _model:
		Ground.follow(_model, global_position, delta)
		if is_on_floor():
			Steps.walk(_model, Vector2(velocity.x, velocity.z).length())
	var face := Vector3.ZERO
	if t != null and state in [State.FIGHT, State.THREATEN]:
		face = _flat(t.global_position - global_position)
	elif _move != Vector3.ZERO and speed > 0.0:
		face = _move
	if face != Vector3.ZERO:
		rotation.y = lerp_angle(rotation.y, atan2(face.x, face.z), 0.25)
	if state == State.FIGHT and t != null and hostile_to_player and not staggered and _hold_t <= 0.0:
		if _has_gun():
			_gun_fight(delta, t)
		else:
			_melee_fight(delta, t)
	if _model and _swing_t < 0.0 and _aim_t < 0.0 and not staggered and _hold_t <= 0.0:
		var hs := minf(Vector2(velocity.x, velocity.z).length(), going)
		Look.move(_model, hs, state in [State.FIGHT, State.THREATEN], &"pistol_idle" if _has_gun() else Melee.stance(String(loadout.get("melee", ""))))
	_show_weapon()

## Whoever squares up or fights has their weapon out; the rest of the time it is put away.
func _show_weapon() -> void:
	if _model == null:
		return
	var out: bool = state in [State.FIGHT, State.THREATEN] or (state == State.FLEE and _has_gun())
	Held.show(_model, String(loadout.get("gun")) if out and _has_gun() else (String(loadout.get("melee", "")) if out else ""))

## A blow pushes them back, `way` in m/s; it dies away in a step or two.
func shove(way: Vector3) -> void:
	_shove = Vector3(way.x, 0.0, way.z)

## Closes to reach and swings on a timer; the blow lands SWING_WIND_UP after the swing
## starts, if the target is still in reach and in front.
func _melee_fight(delta: float, t: Node3D) -> void:
	var w := _melee_weapon()
	if _swing_t >= 0.0:
		_swing_t -= delta
		if _swing_t <= 0.001:
			_swing_t = -1.0
			Melee.follow_through(_model, _swing)
			_land_swing(t, w)
		return
	if _cool > 0.0 or _is_down(t) or _flat_dist(t) > float(w.range) * 0.95:
		return
	_combo = 0 if _since_swing > 2.5 else (_combo + 1) % Melee.COMBO_STEPS
	_since_swing = 0.0
	_swing_t = SWING_WIND_UP
	_cool = float(w.rate) + SWING_REST + _rng.randf() * 0.3
	_swing = Melee.swing_anim(String(w.id), _combo, _swing)
	if _model:
		Melee.swing(_model, _swing, SWING_WIND_UP)
	Melee.play_sound(self, "whoosh", -12.0)

func _land_swing(t: Node3D, w: Dictionary) -> void:
	var hits := Melee.hit_targets(global_position, _facing(), float(w.range) + 0.2, 120.0, [t],
		get_world_3d().direct_space_state, [get_rid()])
	if hits.is_empty():
		return
	var r := Melee.strike(t, w, _combo, self)
	if r == &"":
		return
	if r != &"car":
		Melee.impact(self, t, _swing, r == &"takedown" or _combo == Melee.COMBO_STEPS - 1 or w.get("knockdown", false))
	Melee.play_sound(self, "hit", -5.0)

## Keeps GUN_NEAR..GUN_FAR off; raises the gun for AIM_WIND_UP, then fires from the
## chest with spread that grows with distance. Reloads after a magazine.
func _gun_fight(delta: float, t: Node3D) -> void:
	var w := WeaponCatalog.by_id(String(loadout.gun))
	if _reload_t > 0.0:
		_reload_t -= delta
		return
	var dist := _flat_dist(t)
	if not _sees or dist > float(w.range) or _is_down(t):
		_aim_t = -1.0
		return
	if _aim_t < 0.0:
		if _cool > 0.0:
			return
		_aim_t = AIM_WIND_UP
		_gun_up(t)
		if _model:
			Art.play(_model, &"pistol_aim", 1.0, 0.1)
		return
	_aim_t -= delta
	if _aim_t > 0.0:
		return
	_aim_t = -1.0
	_fire(t, w, dist)
	_cool = float(w.rate) + _shot_rest() + _rng.randf() * 0.4
	_rounds -= 1
	if _rounds <= 0:
		_rounds = int(w.mag)
		_reload_t = Gun.RELOAD_TIME
		if _model:
			Art.play(_model, &"pistol_reload", 1.66 / Gun.RELOAD_TIME, 0.1)

## The gun is coming up for a shot at `t`.
func _gun_up(_t: Node3D) -> void:
	pass

## Seconds of rest after a shot, on top of the gun's rate.
func _shot_rest() -> float:
	return SHOT_REST

## Degrees a shot at `t`, `dist` metres off, strays by.
func _spread(_t: Node3D, dist: float) -> float:
	return SPREAD_BASE + SPREAD_PER_M * dist

func _fire(t: Node3D, w: Dictionary, dist: float) -> void:
	var from := global_position + CHEST + _facing() * 0.4
	var dir := (Targeting.aim_point(t) - from).normalized()
	var spread := deg_to_rad(_spread(t, dist))
	dir = dir.rotated(Vector3.UP, _rng.randfn(0.0, spread))
	var side := dir.cross(Vector3.UP)
	if side.length() > 0.01:
		dir = dir.rotated(side.normalized(), _rng.randfn(0.0, spread * 0.5))
	var res := Gun.fire(from, dir, get_world_3d().direct_space_state, [get_rid()], w, self)
	shots_fired += 1
	if _model:
		Art.play(_model, &"pistol_fire", 1.0, 0.0)
	if get_parent() != null:
		Gun.effects(get_parent(), Held.muzzle(_model, from), res.point)
	Gun.play_shot(self)
	StreetRules.npc_gunfire(get_tree(), global_position)

## Makes this fighter hostile and in the fight now, and brings its crew within
## CALL_FRIENDS_RADIUS. Hurting it does this too.
func provoke() -> void:
	if state == State.DOWN:
		return
	hostile_to_player = true
	_leaving = false
	if not _low_hp() or state != State.FLEE:
		_enter(State.FIGHT)
	call_friends()

## Brings every fighter of the same crew within `radius` metres into the fight (not
## those already down). Returns how many came. A fighter with no crew calls nobody.
func call_friends(radius := CALL_FRIENDS_RADIUS) -> int:
	if crew == "" or not is_inside_tree():
		return 0
	var n := 0
	for f in get_tree().get_nodes_in_group("fighters"):
		if f == self or f.crew != crew or f.state == State.DOWN:
			continue
		if f.global_position.distance_to(global_position) <= radius:
			f.join_fight()
			n += 1
	return n

## Called by a friend's call_friends: hostile, and fighting unless already fighting,
## fleeing or down. Doesn't call further friends, so a call can't echo round a crew.
func join_fight() -> void:
	if state in [State.DOWN, State.FLEE]:
		return
	hostile_to_player = true
	if state != State.FIGHT:
		_enter(State.FIGHT)

## From StreetRules.gunfire / npc_gunfire via the "hears_gunfire" group: a shot it can
## hear (Perception.hears) sends an idle fighter to look, and starts a squaring-up
## fighter's fight.
func on_gunfire(pos: Vector3, radius: float) -> void:
	if state == State.DOWN or not Perception.hears(global_position, pos, radius):
		return
	heard_gunfire.emit(pos)
	match state:
		State.IDLE, State.ALERT:
			_investigate = pos
			_enter(State.ALERT)
		State.THREATEN:
			_enter(State.FIGHT)

## Opens the fighter to a takedown for `seconds` and interrupts its swing or aim.
func stagger(seconds: float) -> void:
	if state == State.DOWN:
		return
	staggered = true
	_stagger_left = seconds
	_swing_t = -1.0
	_aim_t = -1.0
	if _model:
		Art.play(_model, &"hit_head", 0.8, 0.08)

func _on_hurt(_amount: float, kind: int, source: Node) -> void:
	if kind == Health.DamageKinds.GUN and source is Node3D:
		var sway := Sway.of(_model)
		var way := _flat(global_position - (source as Node3D).global_position)
		if sway:
			sway.hit(way, 1.2)
		shove(way * 1.2)
	if health.is_down():
		return
	if source != null and source.is_in_group("player") and (not hostile_to_player or _leaving
			or state in [State.IDLE, State.ALERT, State.THREATEN]):
		provoke()
	if _model and not staggered and _swing_t < 0.0 and _aim_t < 0.0:
		Art.play(_model, &"hit" if _rng.randf() < 0.6 else &"hit_head", 1.2, 0.05)
	if state == State.FIGHT and _low_hp() and not _cornered(_target()):
		_enter(State.FLEE)

## A car hit them (thrown.gd): from here on that says where they are, until they lie still. One
## who has health left is knocked over all the same, and gets up again.
func thrown(t: Thrown) -> void:
	_lie_down()
	_throw = t
	_down_yaw = t.yaw
	_fall(t.face_down)

## A car rolls over the spot where they lie.
func roll_aside(car: Node3D, half: Vector2) -> void:
	if state == State.DOWN and _throw == null:
		_throw = Thrown.roll_aside(self, car, half, _face_down)

func _lie_down() -> void:
	_enter(State.DOWN)
	staggered = false
	_swing_t = -1.0
	_aim_t = -1.0
	_down_t = 0.0
	_shove = Vector3.ZERO
	velocity = Vector3.ZERO
	collision_layer = 0  # shots and people pass over a body on the ground
	remove_from_group("fightable")
	remove_from_group("hears_gunfire")
	add_to_group("lying")
	if _model and _has_gun():
		Held.show(_model, "")

## Down on the back, or forward on the face when it came from behind.
func _fall(forward: bool) -> void:
	_face_down = forward
	if _model:
		Art.play(_model, &"fall_dead" if health.outcome() == &"killed" else &"fall_front" if forward else &"fall_ko", 1.0, 0.1)

func _on_downed(_kind: int, source: Node) -> void:
	var outcome: StringName = health.outcome()
	if source != null and is_instance_valid(source) and source.is_in_group("player"):
		_downed_by_player(outcome)
	_lie_down()
	var forward := false
	_down_yaw = rotation.y
	if source is Node3D and source.is_inside_tree():
		var from := _flat((source as Node3D).global_position - global_position)
		if from != Vector3.ZERO:
			forward = Thrown.from_behind(self, from)
			_down_yaw = atan2(from.x, from.z) + (PI if forward else 0.0)
	_fall(forward)
	if drops_gun():
		_drop_gun()
	downed.emit(outcome)

## Whether this fighter leaves its gun on the ground when it goes down: any armed rival
## (crew members, job enemies), never a cop.
func drops_gun() -> bool:
	return _has_gun() and not is_in_group("cops")

## Puts a gun pickup (combat/gun_pickup.gd) where the fighter fell. It gets up, if it
## does, without the gun.
func _drop_gun() -> void:
	var gun := String(loadout.get("gun", ""))
	loadout["gun"] = ""
	if not is_inside_tree() or get_parent() == null:
		return
	var pick: Node3D = load("res://scripts/combat/gun_pickup.gd").new()
	pick.gun = gun
	get_parent().add_child(pick)
	pick.global_position = global_position + global_basis.x * 0.6

## The heat for being put down by the player: a killing is the "kill" event; a
## knockout of a rival costs nothing here. Cops override it.
func _downed_by_player(outcome: StringName) -> void:
	if outcome == &"killed":
		GameState.add_heat_event(&"kill")

func _step_down(delta: float) -> void:
	_down_t += delta
	if _throw:
		var at := _throw.step(self, delta)
		global_position = Vector3(at.x, global_position.y, at.z)
		if _model:
			Ground.follow(_model, global_position, delta)
			_model.position.y = maxf(_model.position.y, Ground.height_at(Vector2(at.x, at.z)) + _throw.height)
		if _throw.moving():
			_down_t = minf(_down_t, KO_GET_UP - 1.0)
		else:
			_throw = null
			if not health.is_down():
				_down_t = 0.0
	if _down_t < 0.5 or _throw:
		rotation.y = lerp_angle(rotation.y, _down_yaw, 1.0 - exp(-16.0 * delta))
	if not health.is_down():
		if _throw == null and _down_t >= KNOCKED_OVER:
			_get_up()
	elif health.outcome() == &"killed":
		if _down_t >= KILLED_FADE and not _fading:
			_fade_out()
	elif _down_t >= KO_GET_UP:
		_get_up()

## A knocked-out fighter comes round: back on its feet at half health, and walking off. One who was
## only knocked over goes on where it was.
func _get_up() -> void:
	var out: bool = health.is_down()
	if out:
		health.revive(0.5)
	_throw = null
	remove_from_group("lying")
	collision_layer = 2
	add_to_group("fightable")
	add_to_group("hears_gunfire")
	_leaving = _leaving or out
	_hold_t = GET_UP_TIME
	_enter(State.FLEE if out or _leaving else State.FIGHT if hostile_to_player else State.IDLE)
	if _model:
		Art.play(_model, &"get_up_front" if _face_down else &"get_up", 1.0, 0.1)

## Who the others of a group look like that are close by (crowd.gd, least_seen).
func figures_near(group: StringName, reach := 60.0) -> Array:
	return get_tree().get_nodes_in_group(group).filter(func(o): return o != self and not o.is_queued_for_deletion() \
		and o.global_position.distance_to(global_position) < reach).map(func(o): return o.figure)

func _fade_out() -> void:
	_fading = true
	if not is_inside_tree():
		return
	var tw := create_tween().set_parallel(true)
	for mi in find_children("*", "GeometryInstance3D", true, false):
		tw.tween_property(mi, "transparency", 1.0, FADE_TIME)
	tw.chain().tween_callback(_despawn)

func _despawn() -> void:
	gone.emit()
	queue_free()

func _enter(s: int) -> void:
	if s == state:
		return
	state = s
	_state_t = 0.0
	_move = Vector3.ZERO
	if s != State.FIGHT:
		_swing_t = -1.0
		_aim_t = -1.0

## The name of the current state, for logs and tests.
func state_name() -> String:
	return State.keys()[state]

func _target() -> Node3D:
	if target != null and is_instance_valid(target):
		return target
	if is_inside_tree():
		target = get_tree().get_first_node_in_group("player") as Node3D
	return target

func _can_see(t: Node3D) -> bool:
	var ex: Array[RID] = [get_rid()]
	if t is CollisionObject3D:
		ex.append((t as CollisionObject3D).get_rid())
	return Perception.sees(global_position + EYE, _facing(), t.global_position + Vector3(0, 1.4, 0), SIGHT_FOV,
		SIGHT_RANGE, get_world_3d().direct_space_state, ex)

## True if `t` (the player) has a clear line to this fighter: used to vanish only
## out of their sight.
func _in_view_of(t: Node3D) -> bool:
	var ex: Array[RID] = [get_rid()]
	if t is CollisionObject3D:
		ex.append((t as CollisionObject3D).get_rid())
	return Perception.sees(t.global_position + EYE, global_position - t.global_position,
		global_position + CHEST, 360.0, FLEE_GONE_DIST, get_world_3d().direct_space_state, ex)

## True if there is no clear way away from `t` and it is close: then a hurt fighter
## fights on instead of fleeing.
func _cornered(t: Node3D) -> bool:
	if t == null or _flat_dist(t) >= CORNER_DIST:
		return false
	var away := _flat(global_position - t.global_position)
	if away == Vector3.ZERO:
		return false
	return _steer(away) == Vector3.ZERO

func _low_hp() -> bool:
	return health != null and health.hp < health.max_hp * FLEE_FRAC

func _has_gun() -> bool:
	return String(loadout.get("gun", "")) != ""

func _melee_weapon() -> Dictionary:
	var w := WeaponCatalog.by_id(String(loadout.get("melee", "")))
	return w if not w.is_empty() and w.kind == "melee" else WeaponCatalog.by_id("fists")

func _is_down(t: Object) -> bool:
	var h = t.get("health") if t != null else null
	return h != null and h.is_out()

func _facing() -> Vector3:
	return Vector3(sin(rotation.y), 0.0, cos(rotation.y))

func _flat(v: Vector3) -> Vector3:
	v.y = 0.0
	return v.normalized() if v.length() > 0.01 else Vector3.ZERO

func _flat_dist(t: Node3D) -> float:
	if t == null:
		return INF
	var d := t.global_position - global_position
	if absf(d.y) > 2.5:
		return d.length()  # up on a footbridge, or under it: out of reach
	return Vector2(d.x, d.z).length()

## True if a body fits along `d` for `reach` metres. A ball rather than a ray: a ray slips past
## the corner of a parked car that a shoulder catches on.
func _clear(d: Vector3, reach: float) -> bool:
	if _feeler == null:
		_feeler = SphereShape3D.new()
		_feeler.radius = 0.3
	var ex: Array[RID] = [get_rid()]
	var t := _target()
	if t is CollisionObject3D:
		ex.append((t as CollisionObject3D).get_rid())
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _feeler
	q.transform.origin = global_position + Vector3(0, 1.0, 0)
	q.motion = d * reach
	q.collision_mask = 1 | PARKED
	q.exclude = ex
	return get_world_3d().direct_space_state.cast_motion(q)[1] >= 1.0

## Feeler steering, as the cops do it: the clear heading closest to `want`, keeping to
## the side already chosen so a fighter works round a building instead of dithering.
## One look when the way is clear; zero when every heading is blocked.
func _steer(want: Vector3, reach := 2.5) -> Vector3:
	if want == Vector3.ZERO:
		return want
	if _clear(want, reach):
		return want
	for deg in [30, 60, 90, 120, 150]:
		for sgn in [_side, -_side]:
			var d := want.rotated(Vector3.UP, deg_to_rad(deg) * sgn)
			if _clear(d, 2.5):
				_side = sgn
				return d
	return Vector3.ZERO
