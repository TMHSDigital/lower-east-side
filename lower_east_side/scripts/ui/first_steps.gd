extends Node
## The first minutes of a new run, taught one short line at a time under the arrow (hud.gd,
## show_step): walk, look, follow the arrow to a car, sell what was in it, and what the money is
## for. Each line goes when the player has done it. A continued run never sees it, and the pause
## menu lists every key at any time. main.gd adds it when play starts.

const Controls := preload("res://scripts/controls.gd")
const KeyBindings := preload("res://scripts/key_bindings.gd")
const WALKED := 5.0  # meters
const LOOKED := 0.7  # radians
const LAST_SECS := 9.0  # how long the last line stays
const AFTER := 0.8  # a breath between one line and the next

var player: Node3D
var hud: CanvasLayer
var step := 0
var _from := Vector3.INF
var _yaw := 0.0
var _turned := 0.0
var _t := 0.0
var _wait := 1.5

func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	if _from == Vector3.INF:
		_from = player.global_position
		_yaw = player.look_yaw()
	_turned += absf(angle_difference(_yaw, player.look_yaw()))
	_yaw = player.look_yaw()
	if _wait > 0.0:
		_wait -= delta
		return
	_t += delta
	if done(step):
		step += 1
		_t = 0.0
		_wait = AFTER
		hud.show_step("")
		if line(step) == "":
			queue_free()
		return
	hud.show_step(line(step))

func done(n: int) -> bool:
	match n:
		0: return player.global_position.distance_to(_from) > WALKED or player.vehicle != null
		1: return _turned > LOOKED
		2: return player.carrying != "" or not GameState.owned.is_empty()
		3: return player.carrying == ""
	return _t > LAST_SECS or not GameState.owned.is_empty()

## The words of a step for the keys or the pad in use, "" past the last one.
static func line(n: int) -> String:
	var pad := Controls.using_pad
	match n:
		0:
			if pad:
				return "Left stick to walk, click it to run"
			var keys := ["move_forward", "move_left", "move_back", "move_right"].map(func(a): return KeyBindings.key_name(a))
			var move: String = "".join(keys) if keys.all(func(k): return k.length() == 1) else "/".join(keys)
			return "%s to walk, %s to run" % [move, KeyBindings.key_name("sprint")]
		1: return "Right stick to look around" if pad else "Move the mouse to look around"
		2: return "You need money. Follow the arrow to a parked car and break in"
		3: return "Take it to Goldfinch Pawn & Gold before the police take an interest"
		4: return "Save up for Tres Lunas Grocery. %s pauses and lists the controls" % ("Start" if pad else "Esc")
	return ""
