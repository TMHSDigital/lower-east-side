extends "res://scripts/npc/fighter.gd"
## Beat cop: a fighter (npc/fighter.gd) on the police side. While you're Wanted or
## worse it comes for you, swinging a baton; in a Manhunt (heat level 4, reached by
## hitting, shooting or downing a cop) it draws a handgun instead. Stay within reach
## of one too long while Wanted and you're busted (GameState.bust). Below Wanted it
## stands about and does nothing to you, unless you hit it, which is a Manhunt at once.
## Knocked out, it gets up after a while and, if the heat is still on, comes again.

const SPEED := 6.0  # runs a touch faster than a rival, as fast as the player jogs
const CATCH_DIST := 1.8
const CATCH_TIME := 1.2
const UNSEEN_DIST := 8.0  # metres: no nearer than this does a cop go missing, even behind a corner
const HOSTILE_LEVEL := 2  # Wanted: the level from which cops come for you
const ARMED_LEVEL := 4  # Manhunt: the level at which cops draw handguns
const POLICE := "police"
# Five of them with handguns put down someone who stands in the open in about 7 seconds (5 with
# all of them close, 9 at 12 m) and a runner in 10 or more: time to reach cover or a car
# (test_police_fire.gd). They shoot one after another, not in volleys.
const TURN := 0.45  # seconds between two cops' shots at you, and up to TURN_MORE on top
const TURN_MORE := 0.15
const POLICE_REST := 0.4  # seconds between a cop's own shots, on top of the gun's rate
const POLICE_SPREAD := 4.2  # degrees their shots stray by...
const UNSURE := 1.4  # ...times this for the first one at you...
const SURE_AFTER := 2.5  # ...until it has had you in sight this many seconds
const RUNNER := 0.35  # degrees more for each m/s you move across their line

var _catch := 0.0
var _on_you := 0.0  # seconds it has had you in sight, lost again as fast
## Not needed any more (cop_director.gd): walks off, and makes no arrest.
var dismissed := false
var _stuck_t := 0.0
var _stuck_from := Vector3.ZERO

## A cop's weapons at a heat level: a baton always, and a handgun only in a Manhunt.
static func loadout_for(level: int) -> Dictionary:
	return {"melee": "baton", "gun": "handgun" if level >= ARMED_LEVEL else ""}

## Who comes at a heat level: the beat in uniform for someone Wanted, detectives in vests for
## someone Hunted, and the heavy squad in a Manhunt. Of those the least seen `near`.
static func figure_for(level: int, near: Array) -> String:
	var them := Crowd.BEAT if level <= HOSTILE_LEVEL else (Crowd.CHASE if level < ARMED_LEVEL else Crowd.MANHUNT)
	return Crowd.least_seen(them, near, near.size())

## How far this cop is through an arrest, 0 to 1; the HUD shows it (#62).
func catch_progress() -> float:
	return clampf(_catch / CATCH_TIME, 0.0, 1.0)

## Sets how far through an arrest this cop is, 0 to 1: for the cop_alert pose and tests,
## which need the warning on screen without waiting for a real chase.
func set_catch_fraction(f: float) -> void:
	_catch = clampf(f, 0.0, 1.0) * CATCH_TIME

func _ready() -> void:
	crew = POLICE
	run_speed = SPEED
	var level := GameState.heat_level()
	loadout = loadout_for(level)
	hostile_to_player = level >= HOSTILE_LEVEL
	add_to_group("cops")
	figure = figure_for(level, figures_near("cops", INF))
	super._ready()
	if hostile_to_player:
		_enter(State.FIGHT)

## The police want fewer cops here: this one walks off, and is gone once the player can't see it.
func dismiss() -> void:
	dismissed = true
	if state == State.DOWN:
		return
	if state != State.FLEE:
		_leaving = true
		_enter(State.FLEE)
	var t := _target()
	if t == null or (_flat_dist(t) > UNSEEN_DIST and not _in_view_of(t)):
		_despawn()

## Wanted here after all: think() puts it back on the chase.
func recall() -> void:
	dismissed = false

## The fighter's tick, then the arrest: within CATCH_DIST of a standing player for
## CATCH_TIME while Wanted is a bust. Also gives up a chase it is wedged out of.
func step(delta: float) -> void:
	_on_you = clampf(_on_you + (delta if _sees else -delta), 0.0, SURE_AFTER)
	super.step(delta)
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var t := _target()
	if state == State.DOWN or t == null:
		_catch = 0.0
		return
	var dist := _flat_dist(t)
	# Only a cop on an active chase can make an arrest; after a bust heat is 0.
	if dist < CATCH_DIST and GameState.heat_level() >= HOSTILE_LEVEL and not dismissed and not staggered and not _is_down(t):
		_catch += delta
		if _catch >= CATCH_TIME:
			_catch = 0.0
			GameState.bust()
	else:
		_catch = maxf(_catch - delta, 0.0)
	# Give up if wedged somewhere far off; the director sends a fresh cop.
	if state != State.FIGHT:
		_stuck_t = 0.0
		_stuck_from = global_position
		return
	_stuck_t += delta
	if _stuck_t > 5.0:
		if global_position.distance_to(_stuck_from) < 2.0 and dist > 12.0 and not _in_view_of(t):
			queue_free()
			return
		_stuck_t = 0.0
		_stuck_from = global_position

## Before each look: cops follow the heat. Wanted or worse, they are hostile and on the
## chase (the radio tells them where you are, so they don't lose you behind a corner);
## below it they stand down. A Manhunt puts a handgun in their hands; when it ends
## they holster it.
func think() -> void:
	var level := GameState.heat_level()
	var hot := level >= HOSTILE_LEVEL and not dismissed
	hostile_to_player = hot
	_arm(level)
	if hot:
		_unseen_t = 0.0
		if state in [State.IDLE, State.ALERT, State.THREATEN] or (state == State.FLEE and _leaving):
			_leaving = false
			_enter(State.FIGHT)
	super.think()

## One at a time: while this one takes aim, the others after `t` hold their fire a moment.
func _gun_up(t: Node3D) -> void:
	for c in get_tree().get_nodes_in_group("cops"):
		if c != self and c.target == t:
			c.hold_fire(TURN + _rng.randf() * TURN_MORE)

func hold_fire(seconds: float) -> void:
	_cool = maxf(_cool, seconds)

func _shot_rest() -> float:
	return POLICE_REST

## Wild at first, better the longer you stay in sight, and worse at a runner.
func _spread(t: Node3D, _dist: float) -> float:
	var spread := POLICE_SPREAD * lerpf(UNSURE, 1.0, _on_you / SURE_AFTER)
	if t is CharacterBody3D:
		var line := _flat(t.global_position - global_position)
		spread += RUNNER * absf((t as CharacterBody3D).velocity.dot(line.cross(Vector3.UP)))
	return spread

func _arm(level: int) -> void:
	var want: String = loadout_for(level).gun
	if String(loadout.get("gun", "")) == want:
		return
	loadout = {"melee": loadout.get("melee", "baton"), "gun": want}
	_aim_t = -1.0
	_reload_t = 0.0
	_rounds = int(WeaponCatalog.by_id(want).get("mag", 0))

## Hit by the player (fist, baton-swing, bat or bullet): assaulting an officer, a
## Manhunt at once. Then the fighter's own reaction.
func _on_hurt(amount: float, kind: int, source: Node) -> void:
	if source != null and is_instance_valid(source) and source.is_in_group("player"):
		dismissed = false
		GameState.add_heat_event(&"assault_cop")
	super._on_hurt(amount, kind, source)

## Downed by the player: a knockout is assaulting an officer, a killing is the worst
## heat there is.
func _downed_by_player(outcome: StringName) -> void:
	GameState.add_heat_event(&"kill_cop" if outcome == &"killed" else &"assault_cop")

## Comes round from a knockout and, if the heat is still on, back into the chase.
func _get_up() -> void:
	super._get_up()
	_catch = 0.0
	if GameState.heat_level() >= HOSTILE_LEVEL and not dismissed:
		_leaving = false
		hostile_to_player = true
		_enter(State.FIGHT)
