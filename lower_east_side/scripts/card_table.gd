extends Interactable
## Street card game: a timing check. Hit the green zone to win the mark's money.

const Crowd := preload("res://scripts/crowd.gd")
const Controls := preload("res://scripts/controls.gd")
const StreetRules := preload("res://scripts/street_rules.gd")
const Solid := preload("res://scripts/world/solid.gd")
const COOLDOWN := 3.0
const HEAT_WIN := 6.0
const HEAT_LOSE := 12.0

var _cooldown := 0.0
var _table: Node3D
var _dealer: Node3D
var _solid: Node3D

var hands := 0  # played so far (waypoint.gd)

func _ready() -> void:
	setup("FIND THE QUEEN\n(card game)", Color(0.15, 0.5, 0.25), Vector3(1.4, 0.9, 0.9))
	marker.visible = false
	_table = Art.card_table()
	add_child(_table)
	var dealer := Crowd.person(Crowd.STREET.dealer)
	if dealer:
		dealer.position = Vector3(0, 0, -0.5)
		add_child(dealer)
	var solid := Solid.new()
	solid.person(Vector3(0, 0, -0.5))
	solid.block(Vector3.ZERO, Vector3(0.92, 0.74, 0.57))
	solid.block(Vector3(-0.8, 0, -0.4), Vector3(0.36, 0.42, 0.36), 12.0)
	solid.block(Vector3(0.82, 0, -0.32), Vector3(0.42, 0.44, 0.42), -14.0)
	add_child(solid)
	_solid = solid
	_dealer = dealer

## What a car does here: world/knocks.gd.
func knock_parts() -> Dictionary:
	var c := _table.get_children()  # the table, three cards, the cash, the crate and the stool
	return {"person": _dealer, "solid": _solid, "things": [["table", c[0], 1, c.slice(1, 5)], ["crate", c[5], 2], ["stool", c[6], 3]]}

func prompt(_player) -> String:
	if _cooldown > 0.0:
		return "Waiting for a new mark..."
	if StreetRules.too_hot():
		return "Too hot to run a game with cops around"
	return "%s: Run the card game" % Controls.use_key()

func use(player) -> void:
	if _cooldown > 0.0 or StreetRules.too_hot():
		return
	var hud = get_tree().get_first_node_in_group("hud")
	if hud == null:
		return
	player.frozen = true
	hud.start_timing(func(hit: bool, perfect: bool):
		player.frozen = false
		var health = player.get("health")
		if health == null or not health.is_down():  # knocked out over the cards: nobody pays
			settle_hand(hit, perfect))

## Pays out a hand or counts it lost, with its heat (a hustle's: cut in a zone you hold).
func settle_hand(hit: bool, perfect: bool) -> void:
	hands += 1
	_cooldown = COOLDOWN
	if hit:
		GameState.hands_won += 1
		GameState.add_rep_for(&"hustle")
		var win := 90 if perfect else 55
		StreetRules.hustle_heat(get_tree(), global_position, HEAT_WIN)
		GameState.add_cash(win, "perfect hustle" if perfect else "mark paid up")
	elif not GameState.just_busted():  # a bust ended the game; it isn't a lost hand
		GameState.hands_lost += 1
		StreetRules.hustle_heat(get_tree(), global_position, HEAT_LOSE)
		GameState.toast.emit("The mark caught on and started yelling.")

func _process(delta: float) -> void:
	_cooldown = max(_cooldown - delta, 0.0)
