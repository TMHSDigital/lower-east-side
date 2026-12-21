extends Interactable
## A front business. Buy it once, then it fills its register while you're out.

const BusinessCatalog := preload("res://scripts/catalog/businesses.gd")
const Controls := preload("res://scripts/controls.gd")
const SafeSpot := preload("res://scripts/world/safe_spot.gd")
const StreetRules := preload("res://scripts/street_rules.gd")

var id := ""  # BusinessCatalog id; GameState.owned and the save key on it
@export var business_name := "BODEGA"
@export var price := 600
@export var income := 25        # per tick
@export var tick := 5.0         # seconds
@export var register_cap := 400
@export var front_title := "DELI  GROCERY"  # the storefront's sign board
@export var awning := Color(0.85, 0.65, 0.1)
@export var board := Color(0.45, 0.06, 0.06)
@export var stand := true  # fruit stand on the sidewalk
@export var sidewalk_sign := ""  # text for an A-frame board on the sidewalk, or "" for none

# Standing in a business you own is laying low: heat cools four times as fast,
# with no wait, as long as no cop is close enough to see you go in.
const LAY_LOW_RATE := 4.8  # heat per second, 4x GameState.HEAT_DECAY_PER_SEC

var owned := false
var register := 0
var _t := 0.0
var _full_told := false  # the "register is full" toast was shown for this fill
var _guest: Node3D  # the player, while they are in the use area

func _ready() -> void:
	setup("%s\nFOR SALE $%d" % [business_name, price], Color(0.3, 0.55, 0.8), Vector3(2.0, 2.6, 0.6))
	marker.visible = false
	make_landmark(5.4, Color(1.0, 0.93, 0.6))
	add_to_group("businesses")
	_refresh.call_deferred()  # once every business is placed, pick the landmark
	body_entered.connect(func(b): if b.has_method("set_nearby"): _guest = b)
	body_exited.connect(func(b): if b == _guest: _guest = null)
	var front := Art.bodega_front(front_title, awning, board, stand)
	front.position.z = -0.4
	add_child(front)
	if sidewalk_sign != "":
		var sign := Art.sidewalk_board(sidewalk_sign)
		sign.position = Vector3(1.1, 0, 0.9)
		add_child(sign)

## Takes every field from the catalog entry for business_id, so the catalog stays
## the one place the numbers live. Call before adding the node to the tree. An
## unknown id is a bug: it is reported and the node is left invalid (see is_valid),
## with an empty id, so buying it records nothing.
func configure(business_id: String) -> void:
	var e := BusinessCatalog.by_id(business_id)
	if e.is_empty():
		push_error("Unknown business id: %s" % business_id)
		id = ""
		business_name = "UNKNOWN"
		return
	id = business_id
	business_name = e.name
	price = e.price
	income = e.income
	tick = e.tick
	register_cap = e.cap
	front_title = e.front_title
	awning = e.awning
	board = e.board
	stand = e.stand
	sidewalk_sign = e.sidewalk_sign

## False until configure() is given a catalog id.
func is_valid() -> bool:
	return id != ""

func prompt(player) -> String:
	if not owned:
		if GameState.cash < price:
			return "%s for sale: $%d (you have $%d)" % [business_name, price, GameState.cash]
		return "%s: Buy the %s for $%d" % [Controls.use_key(), business_name.to_lower(), price]
	var text := "Register is empty. Come back later." if register <= 0 else "%s: Collect $%d from the register" % [Controls.use_key(), register]
	if GameState.heat > 0.0:
		var near := StreetRules.cop_within(player.global_position, StreetRules.LAY_LOW_COP_DIST, get_tree().get_nodes_in_group("cops"))
		text += "\nCops too close to lay low" if near else "\nLaying low, heat cooling"
	return text + SafeSpot.stash_lines()

## Cash can be stashed at a business you own.
func can_stash() -> bool:
	return owned

## Cools heat for delta seconds if this business is yours and no cop is within
## StreetRules.LAY_LOW_COP_DIST of the player. Returns true if it did.
func lay_low(delta: float, player_pos: Vector3, cops: Array) -> bool:
	if not owned or StreetRules.cop_within(player_pos, StreetRules.LAY_LOW_COP_DIST, cops):
		return false
	GameState.cool(LAY_LOW_RATE * delta)
	return true

func use(_player) -> void:
	if not owned:
		if GameState.spend(price):
			owned = true
			GameState.toast.emit("You own the %s. It earns while you're out." % business_name.to_lower())
			GameState.add_business(id)
			marker.mesh.material.albedo_color = Color(0.25, 0.75, 0.4)
			for b in get_tree().get_nodes_in_group("businesses"):
				b._refresh()  # the next one for sale becomes the landmark
		return
	if register > 0:
		var amt := register
		register = 0
		_full_told = false
		GameState.add_cash(amt, business_name.to_lower() + " takings")
		_refresh()

## Puts back a saved state (from a continued run) without charging for it.
func restore(is_owned: bool, saved_register: int) -> void:
	owned = is_owned
	register = clampi(saved_register, 0, register_cap) if is_owned else 0
	if owned:
		marker.mesh.material.albedo_color = Color(0.25, 0.75, 0.4)
	_refresh()

func _process(delta: float) -> void:
	if not owned:
		return
	if _guest and is_instance_valid(_guest) and GameState.heat > 0.0:
		lay_low(delta, _guest.global_position, get_tree().get_nodes_in_group("cops"))
	_t += delta
	if _t >= tick:
		_t = 0.0
		register = min(register + income, register_cap)
		_refresh()
		# Income stops at the cap, so say so once; collecting rearms the warning.
		if register >= register_cap and not _full_told:
			_full_told = true
			GameState.toast.emit("The %s register is full ($%d). Go collect." % [business_name.to_lower(), register_cap])

## The business a player should look for next: the cheapest one not yet owned. Only
## it and the ones you own get the big landmark title, so three FOR SALE signs don't
## shout at once.
static func next_for_sale(all: Array) -> Node:
	var best: Node = null
	for b in all:
		if not b.owned and (best == null or b.price < best.price):
			best = b
	return best

func _refresh() -> void:
	if is_inside_tree():
		set_landmark(owned or next_for_sale(get_tree().get_nodes_in_group("businesses")) == self)
	label.text = "%s (yours)\nregister: $%d" % [business_name, register] if owned else "%s\nFOR SALE $%d" % [business_name, price]
