extends Interactable
## Street dice on a stoop: pick a stake you can cover and roll two dice
## (rules in dice_rules.gd). Like the card game, a game draws heat whether you
## win or lose, the crowd needs a moment before the next one, and nobody plays
## with cops around. The player goes down on a knee beside the dice, picks them up and throws
## them; the panel (dice_panel.gd) has the stake and the score.

const Crowd := preload("res://scripts/crowd.gd")
const Controls := preload("res://scripts/controls.gd")
const StreetRules := preload("res://scripts/street_rules.gd")
const DiceRules := preload("res://scripts/dice_rules.gd")
const DicePanel := preload("res://scripts/dice_panel.gd")
const Dice := preload("res://scripts/dice.gd")
const Errand := preload("res://scripts/errand.gd")
const Solid := preload("res://scripts/world/solid.gd")
const COOLDOWN := 3.0
const HEAT := 6.0

var panel: Node = null  # the open dice panel, if a game is on
var dice: Node3D  # the two on the sidewalk
var _cooldown := 0.0
var _stuff: Node3D  # the steps, the mat and the crate
var _guy: Node3D
var _solid: Node3D
var _shooter = null  # the player, if they have a body to kneel with
var _errand = null  # their way to the dice
var _down := -1.0  # seconds since they went down on their knee, or -1
var _throw := -1.0  # seconds into a throw, or -1

const KNEEL_AT := Vector3(-0.66, 0, 0.62)  # beside the dice, the throwing arm to the street
const DICE_AT := Vector3(0.0, 0, 0.52)
const SHOOTER_AT := Vector3(1.15, 0, 0.1)  # beside the steps, watching the dice
const CRATE_AT := Vector3(-1.15, 0, -0.35)
const WALK_UP := 2.4  # seconds; after that they kneel where they are

func _ready() -> void:
	setup("STREET DICE\n(stoop game)", Color(0.6, 0.45, 0.2), Vector3(1.4, 0.9, 0.9))
	marker.visible = false
	_stuff = Art.stoop_dice()
	add_child(_stuff)
	dice = Dice.new()
	add_child(dice)
	var shooter := Crowd.person(Crowd.STREET.dice)
	if shooter:
		shooter.position = SHOOTER_AT
		shooter.rotation.y = -1.2
		add_child(shooter)
	var solid := Solid.new()  # the steps have their own (world/stoop.gd)
	solid.person(SHOOTER_AT)
	solid.block(CRATE_AT, Vector3(0.36, 0.42, 0.36), 17.0)
	add_child(solid)
	_solid = solid
	_guy = shooter

## What a car does here: world/knocks.gd.
func knock_parts() -> Dictionary:
	return {"person": _guy, "solid": _solid, "things": [["crate", _stuff.get_node("Crate"), 1]]}

func prompt(_player) -> String:
	if _cooldown > 0.0:
		return "Waiting for a new crowd..."
	if StreetRules.too_hot():
		return "Too hot to shoot dice with cops around"
	if DiceRules.stakes_for(GameState.cash).is_empty():
		return "Street dice: you need $%d to play" % DiceRules.STAKES[0]
	return "%s: Shoot dice" % Controls.use_key()

func use(player) -> void:
	if panel != null or _cooldown > 0.0 or StreetRules.too_hot():
		return
	var stakes := DiceRules.stakes_for(GameState.cash)
	var hud = get_tree().get_first_node_in_group("hud")
	if stakes.is_empty() or hud == null:
		return
	player.frozen = true
	panel = DicePanel.new()
	hud.add_child(panel)
	panel.start(stakes, func(result: Dictionary): _settle(player, result))
	if player.has_method("send"):
		_shooter = player
		_down = -1.0
		_throw = -1.0
		_errand = player.send(func(): return to_global(way_in(to_local(player.global_position))), func(): return to_global(DICE_AT), 2.4)
		panel.hold = func(): return _down < 0.0 or _down < KNEEL_TIME
		panel.rolled.connect(_on_rolled)

## Where to go next from `at` to get to KNEEL_AT: round the shooter and the crate by the street.
static func way_in(at: Vector3) -> Vector3:
	return Errand.past(at, Errand.past(at, KNEEL_AT, SHOOTER_AT, 0.68, 1.0), CRATE_AT, 0.62, -1.0)

const KNEEL_TIME := 0.72

## Down on a knee, once they are there.
func _kneel(delta: float) -> void:
	if _errand != null:
		if _errand.there(_shooter.global_position) or _errand.secs > WALK_UP or _errand.over:
			_shooter.let_go()
			_errand = null
			_down = 0.0
			_shooter.lean_in = true
			_shooter.play_move(&"kneel")
		return
	if _down < 0.0:
		return
	var was := _down
	_down += delta
	if was < KNEEL_TIME and _down >= KNEEL_TIME:
		_shooter.play_move(&"kneel_idle")
	if _throw < 0.0:
		return
	was = _throw
	_throw += delta
	if was < Dice.TAKE and _throw >= Dice.TAKE:
		_shooter.let_go()
		_shooter.play_move(&"dice_throw")
	elif was < Dice.REST and _throw >= Dice.REST:
		_shooter.play_move(&"kneel_idle")
		_throw = -1.0

func _on_rolled(pair: Array) -> void:
	var arm = _shooter.reach(func(): return to_global((dice.dice[0].position + dice.dice[1].position) * 0.5 + Vector3(0, 0.03, 0)))
	if arm == null:
		return
	_throw = 0.0
	dice.throw(pair, arm.fist)

## On their feet again, unless something knocked them off.
func _rise() -> void:
	if _shooter == null or not is_instance_valid(_shooter):
		_shooter = null
		return
	_shooter.let_go()
	_shooter.lean_in = false
	if _down >= 0.0 and not _shooter.health.is_down():
		_shooter.play_move(&"kneel_up", 0.42)
	_shooter = null
	_errand = null
	_down = -1.0
	_throw = -1.0

## Pays out or takes the stake. An empty result (walked away, or busted) changes nothing.
func _settle(player, result: Dictionary) -> void:
	panel = null
	if player != null:
		player.frozen = false
	_rise()
	if result.is_empty():
		return
	_cooldown = COOLDOWN
	StreetRules.hustle_heat(get_tree(), global_position, HEAT)  # cut in a zone you hold
	if result.win:
		GameState.add_rep_for(&"hustle")
		GameState.add_cash(result.stake, "won at dice")
	else:
		GameState.add_cash(-result.stake, "lost at dice")

func _process(delta: float) -> void:
	if _shooter != null and is_instance_valid(_shooter):
		_kneel(delta)
	_cooldown = max(_cooldown - delta, 0.0)
