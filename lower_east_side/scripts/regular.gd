extends "res://scripts/pedestrian.gd"
## One of the regulars (catalog/regulars.gd): sits on the steps, on a crate or stands about,
## talks, drinks, listens and looks at whoever speaks or comes by. What hurts a walker hurts
## them, under the same rules, but they walk nowhere and have no wallet to lift. Shots, a fight
## right beside them or a car coming at them make them get up and run down the sidewalk; when it
## has been quiet for a while they come back to their place.
##
## Someone who stands makes room for the player: nobody is ever in the way.

const Facing := preload("res://scripts/facing.gd")
const Stoop := preload("res://scripts/world/stoop.gd")
const MOVES := "res://assets/anims/actions_street_%s.res"

enum {IN_PLACE, OFF, RUN, WAIT, BACK}
const GET_OFF := 3.6  # m/s, up and away
const LANE := 1.0  # meters inside the curb they run and come back along
const QUIET := [18.0, 30.0]  # seconds without trouble before they come back
const ROOM := 0.95  # meters someone standing keeps from the player...
const ASIDE := 0.8  # ...by stepping aside this far at most
const TURN := 5.0

var spot := {}  # their entry in the group
var group := {}  # the group as world/regulars.gd keeps it
var state := IN_PLACE
var cup: Node3D
var _home := Vector3.ZERO  # in the group's own meters
var _home_turn := 0.0
var _at := Vector3.ZERO
var _way := 1.0
var _calm := 0.0
var _act := 0.0  # seconds left of a move done once
var _base := &""
var _ap: AnimationPlayer
var _facing: Facing
var _aside := Vector2.ZERO
var _near := true

func setup(g: Dictionary, who_is: Dictionary, tall: float) -> void:
	group = g
	spot = who_is
	who = spot.who
	height = tall

func _ready() -> void:
	super()
	remove_from_group("pedestrians")
	add_to_group("regulars")
	pickpocket.queue_free()
	pickpocket = null
	_ap = Art.anim_player(_model)
	var lib := load(MOVES % ("f" if who.contains("Female") else "m")) as AnimationLibrary
	if _ap and lib:
		_ap.stop()  # Godot 4.5 can crash if a library comes in while a move plays
		_ap.add_animation_library("street", lib)
	var sk: Skeleton3D = _model.find_children("*", "Skeleton3D", true, false)[0] if not _model.find_children("*", "Skeleton3D", true, false).is_empty() else null
	if sk:
		_facing = Facing.new()
		_facing.body = self
		sk.add_child(_facing)
		var hand := BoneAttachment3D.new()
		hand.bone_name = "Bip01 R Hand"
		sk.add_child(hand)
		cup = Stoop.wrench() if spot.get("holds", "") == "wrench" else Stoop.cup()
		# The hand is in centimeters, with a cup's axis along its z.
		cup.transform = Transform3D(Basis(Vector3.RIGHT, PI / 2).scaled(Vector3.ONE * 100.0), Vector3(10.4, 4.3, 0.4))
		hand.add_child(cup)
		cup.visible = false
	var k: int = spot.get("k", 0)
	_home = Stoop.seat(k, spot.x) if spot.seat == "step" else Vector3(spot.x, 0.0, spot.z)
	_home_turn = deg_to_rad(spot.get("turn", 0.0))
	_at = _home
	rng.seed = hash([who, "regular"])
	var shape: Node3D = _body.get_child(0)
	if seated():
		shape.position.y = 0.72
		(shape as CollisionShape3D).shape.height = 1.3
	settle(0.0)
	_apply(_home_turn)

func seated() -> bool:
	return spot.get("seat", "") != "stand"

func in_place() -> bool:
	return state == IN_PLACE and not is_down()

func fleeing() -> bool:
	return state == OFF or state == RUN

func heading3() -> Vector3:
	return global_basis.z if is_inside_tree() else basis.z

func segment_dir() -> Vector2:
	var x: Vector3 = group.basis.x
	return Vector2(x.x, x.z)

## The base's walking has no part in this one.
func _place() -> void:
	pass

func respawn_near(_pp: Vector2) -> bool:
	return false

func _apply(turn: float) -> void:
	var b: Basis = group.basis
	position = group.origin + b * _at
	basis = Basis(Vector3.UP, group.turn + turn)

# ---------------------------------------------------------------- their moves

## The move they come back to: sitting or standing in one of a few ways, with or without a cup.
func settle(blend := 0.5) -> void:
	var held := cup != null and cup.visible
	if seated():
		_base = &"sit_hold" if held else [&"sit", &"sit_ease", &"sit_wait"][rng.randi() % 3]
	elif spot.has("base"):
		_base = StringName(spot.base)
	else:
		_base = &"hold" if held else [&"stand", &"stand2"][rng.randi() % 2]
	_act = 0.0
	_play(_base, blend, true)

func hold_cup(on: bool) -> void:
	if cup and cup.visible != on:
		cup.visible = on
		if in_place():
			settle(0.6)

func _play(move: StringName, blend := 0.45, anywhere := false) -> void:
	var clip := "street/" + String(move)
	if _ap == null or not _ap.has_animation(clip):
		return
	_ap.speed_scale = 1.0
	if _ap.current_animation == clip:
		return
	_ap.play(clip, blend)
	if anywhere:  # so that two of them never breathe in step
		_ap.seek(rng.randf() * _ap.current_animation_length, true)

## Does one move for `secs` (0: to its end) and goes back to sitting or standing.
func act(move: StringName, secs := 0.0) -> void:
	if not in_place() or _ap == null:
		return
	var full := StringName(("sit_" if seated() else "") + String(move))
	if not _ap.has_animation("street/" + String(full)):
		return
	_play(full)
	_act = secs if secs > 0.0 else maxf(_ap.get_animation("street/" + String(full)).length - 0.45, 0.5)

func acting() -> bool:
	return _act > 0.0

func look(at: Node3D, lift := 1.55) -> void:
	if _facing:
		_facing.target = at
		_facing.lift = lift

## Far off or out of the picture they hold still.
func set_near(on: bool) -> void:
	if on == _near or _ap == null:
		return
	_near = on
	_ap.active = on
	if _facing:
		_facing.active = on

# ---------------------------------------------------------------- trouble

## Up and away from `at`, along the sidewalk.
func scare(at: Vector3) -> void:
	if is_down() or group.is_empty():
		return
	_calm = rng.randf_range(QUIET[0], QUIET[1])
	if state == OFF or state == RUN:
		_flee = maxf(_flee, FLEE_TIME * 0.5)
		return
	var from: Vector3 = (group.basis as Basis).inverse() * (at - group.origin)
	_way = 1.0 if _at.x >= from.x else -1.0
	if _room(_way) < 4.0 and _room(-_way) > 4.0 and absf(from.z) > 5.0:
		_way = -_way  # the short end, and what they run from is across the street
	_flee = FLEE_TIME + rng.randf() * 2.0
	state = OFF
	_act = 0.0
	if cup and cup.visible:
		cup.visible = false
	look(null)

func dodge(from: Vector3, _dir_of: Vector3, spd: float) -> bool:
	if is_down():
		return false
	scare(from)
	return spd <= load("res://scripts/vehicles/drivable_car.gd").DODGE_SPEED

func _room(way: float) -> float:
	return group.reach[1] - _at.x if way > 0.0 else _at.x + group.reach[0]

func _lane() -> float:
	return group.walk - LANE

func _physics_process(delta: float) -> void:
	if group.is_empty():
		return
	if is_down():
		if _throw:
			_fly(delta)
		else:
			_slide_off(delta)
			_face_blow(delta)
		tick_down(delta)
		return
	if _stagger_left > 0.0:
		_stagger_left -= delta
		staggered = _stagger_left > 0.0
	_bumped -= delta
	if _hold_t > 0.0:
		_hold_t -= delta
		return
	match state:
		IN_PLACE:
			_stay(delta)
		OFF:
			_flee -= delta
			var out := Vector3(clampf(_at.x, -group.reach[0], group.reach[1]), 0.0, _lane())
			_toward(out, GET_OFF, delta)
			if _at.distance_to(out) < 0.35:
				state = RUN
		RUN:
			_flee -= delta
			var end: float = group.reach[1] if _way > 0.0 else -group.reach[0]
			if _flee <= 0.0 or absf(end - _at.x) < 0.3:
				state = WAIT
				_play(&"stand2", 0.3)
			else:
				_at.y = move_toward(_at.y, 0.0, delta * 2.5)
				_toward(Vector3(end, _at.y, _lane()), RUN_SPEED, delta)
		WAIT:
			_calm -= delta
			if _calm <= 0.0:
				state = BACK
		BACK:
			_come_back(delta)

func _toward(goal: Vector3, speed: float, delta: float) -> void:
	var to := goal - _at
	if to.length() < 0.01:
		return
	_at = _at.move_toward(goal, speed * delta)
	var turn := atan2(to.x, to.z)
	_apply(lerp_angle(rotation.y - group.turn, turn, clampf(delta * 10.0, 0.0, 1.0)))
	if _model:
		Look.move(_model, speed)

## Down the sidewalk to their place, and the last bit into it, up the steps if that is where it is.
func _come_back(delta: float) -> void:
	var before := Vector3(_home.x, 0.0, _lane())
	if absf(_at.x - _home.x) > 0.15 and _at.z > _lane() - 0.2:
		_toward(before, SPEED, delta)
		return
	if _at.distance_to(_home) > 0.06:
		var turn := rotation.y
		_toward(_home, SPEED * 0.75, delta)
		if seated() and _at.distance_to(_home) < 0.7:  # turning round to sit
			basis = Basis(Vector3.UP, lerp_angle(turn, group.turn + _home_turn, clampf(delta * 7.0, 0.0, 1.0)))
		return
	_at = _home
	state = IN_PLACE
	if spot.has("holds") and cup:
		cup.visible = true
	settle(0.55)

func _stay(delta: float) -> void:
	if _act > 0.0:
		_act -= delta
		if _act <= 0.0:
			settle()
	_rain_t -= delta
	if _rain_t <= 0.0:
		_rain_t = RAIN_CHECK
		set_rain(rain_in(get_tree()))
		if _umbrella and seated():
			_umbrella.position.y = _height * 0.82 - 0.6
	var goal := Vector2.ZERO
	if not seated() and player != null:
		var d := Vector2(_home.x, _home.z) - _of_group(player.global_position)
		if d.length() < ROOM + ASIDE:
			var away := d.normalized() if d.length() > 0.05 else Vector2(signf(_home.x), 0.0)
			away.y = minf(away.y, 0.0)  # never out into the way: along the wall, or back to it
			if absf(away.x) < 0.3:
				away.x = signf(_home.x) * 0.6
			goal = away.normalized() * clampf(ROOM + 0.25 - d.length(), 0.0, ASIDE)
			goal.y = maxf(goal.y, 0.35 - _home.z)
	_aside = _aside.move_toward(goal, delta * 1.8)
	_at = _home + Vector3(_aside.x, 0.0, _aside.y)
	_apply(lerp_angle(rotation.y - group.turn, _home_turn, clampf(delta * TURN, 0.0, 1.0)))

func _of_group(p: Vector3) -> Vector2:
	var q: Vector3 = (group.basis as Basis).inverse() * (p - group.origin)
	return Vector2(q.x, q.z)

func _put(at: Vector3) -> void:
	_at = (group.basis as Basis).inverse() * (Vector3(at.x, group.origin.y + _at.y, at.z) - group.origin)
	_at.y = move_toward(_at.y, 0.0, 0.05)
	position = group.origin + (group.basis as Basis) * _at

## Someone knocked out on the steps ends up at the foot of them, not in the air.
func _slide_off(delta: float) -> void:
	if state != IN_PLACE and _at.y <= 0.0:
		return
	var foot := Vector3(_at.x, 0.0, maxf(_at.z, group.front + 0.35))
	_at = _at.move_toward(foot, delta * 2.6)
	position = group.origin + (group.basis as Basis) * _at

func _on_downed(kind: int, source: Node) -> void:
	if cup:
		cup.visible = false
	look(null)
	if _umbrella:
		_umbrella.visible = false
	super(kind, source)

func _get_up() -> void:
	var from := player.global_position if player else position - heading3()
	_revive()
	_hold_t = GET_UP_TIME
	if _model:
		Art.play(_model, &"get_up_front" if _face_down else &"get_up", 1.0, 0.1)
	state = WAIT
	scare(from)

func _recycle() -> void:
	queue_free()
