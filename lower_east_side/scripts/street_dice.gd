extends Interactable
## Street dice on a stoop: pick a stake you can cover and roll two dice
## (rules in dice_rules.gd). Like the card game, a game draws heat whether you
## win or lose, the crowd needs a moment before the next one, and nobody plays
## with cops around.

const Controls := preload("res://scripts/controls.gd")
const StreetRules := preload("res://scripts/street_rules.gd")
const DiceRules := preload("res://scripts/dice_rules.gd")
const DicePanel := preload("res://scripts/dice_panel.gd")
const COOLDOWN := 3.0
const HEAT := 6.0

var panel: Node = null  # the open dice panel, if a game is on
var _cooldown := 0.0

func _ready() -> void:
	setup("STREET DICE\n(stoop game)", Color(0.6, 0.45, 0.2), Vector3(1.4, 0.9, 0.9))
	marker.visible = false
	add_child(Art.stoop_dice())
	var shooter := Art.person({"Azul": Color(0.15, 0.3, 0.55), "Blanco": Color(0.9, 0.88, 0.82), "Negro": Color(0.12, 0.1, 0.08)})
	if shooter:
		shooter.position = Vector3(0.7, 0, -0.6)
		add_child(shooter)
		Art.animate(shooter, false)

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

## Pays out or takes the stake. An empty result (walked away, or busted) changes nothing.
func _settle(player, result: Dictionary) -> void:
	panel = null
	if player != null:
		player.frozen = false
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
	_cooldown = max(_cooldown - delta, 0.0)
