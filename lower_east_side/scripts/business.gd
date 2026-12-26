extends Interactable
## A front business. Buy it once, then it fills its register while you're out, less a
## daily bill (world/upkeep.gd).

const BusinessCatalog := preload("res://scripts/catalog/businesses.gd")
const Controls := preload("res://scripts/controls.gd")
const SafeSpot := preload("res://scripts/world/safe_spot.gd")
const StreetRules := preload("res://scripts/street_rules.gd")
const Upkeep := preload("res://scripts/world/upkeep.gd")
const Solid := preload("res://scripts/world/solid.gd")

var id := ""  # BusinessCatalog id; GameState.owned and the save key on it
@export var business_name := "BODEGA"
@export var price := 600
@export var income := 14        # per tick
@export var tick := 15.0        # seconds
@export var register_cap := 400
@export var front_title := "DELI  GROCERY"  # the storefront's sign board
@export var awning := Color(0.85, 0.65, 0.1)
@export var board := Color(0.45, 0.06, 0.06)
@export var stand := true  # fruit stand on the sidewalk
@export var sidewalk_sign := ""  # text for an A-frame board on the sidewalk, or "" for none

# Standing in a business you own is laying low: heat cools four times as fast,
# with no wait, as long as no cop is close enough to see you go in. Level 3 makes it
# six times (BusinessCatalog.LAY_LOW_FACTOR); lay_low_rate() gives the rate now.
const LAY_LOW_RATE := 4.8  # heat per second, 4x GameState.HEAT_DECAY_PER_SEC
## The storefront sign's colour on an upgraded business, by level (level 1 keeps its own).
const SIGN_TINTS := {2: Color(1.0, 0.82, 0.35), 3: Color(0.55, 1.0, 0.85)}

## What is to be seen through the door and in the windows beside it (signs.gd, KINDS).
const SELLS := {"bodega": GROCERIES, "laundromat": 5, "pizzeria": 4}
const GROCERIES := 17

# What the storefront covers on the ground, in metres from the business (z toward the street).
const FRONT_WIDTH := 3.2
const FRONT_WALL := -0.5  # the building line (places.gd's gap)
const STAND_REACH := 0.35  # the fruit stand's street side
const BOARD_REACH := 1.15  # the A-frame board's

## The player just paid for it.
signal bought

var owned := false
var register := 0
var level := 1  # upgrade level, 1 to BusinessCatalog.MAX_LEVEL; GameState.business_levels saves it
var base_income := 14  # the catalog's level-1 numbers; income and register_cap follow the level
var base_cap := 400
var level2_share: float = BusinessCatalog.UPGRADE_SHARE[2]  # of the price, for level 2
var _front_sign: Label3D  # the storefront's title, tinted when upgraded
var _t := 0.0
var _out_front: Array = []  # the fruit and the board on the sidewalk
var _solid: Node3D
var _full_told := false  # the "register is full" toast was shown for this fill
var _guest: Node3D  # the player, while they are in the use area

func _ready() -> void:
	if id == "":  # not from the catalog (a test's bare business): its own numbers are level 1's
		base_income = income
		base_cap = register_cap
	setup("%s\nFOR SALE $%d" % [business_name, price], Color(0.3, 0.55, 0.8), Vector3(2.0, 2.6, 0.6))
	marker.visible = false
	make_landmark(5.4, Color(1.0, 0.93, 0.6))
	add_to_group("businesses")
	_refresh.call_deferred()  # once every business is placed, pick the landmark
	body_entered.connect(func(b): if b.has_method("set_nearby"): _guest = b)
	body_exited.connect(func(b): if b == _guest: _guest = null)
	var front := Art.bodega_front(front_title, awning, board, stand, SELLS.get(id, GROCERIES))
	front.position.z = -0.4
	add_child(front)
	for c in front.get_children():
		if c is Label3D:
			_front_sign = c
	_show_level()
	var solid := Solid.new()
	if stand:
		solid.block(Vector3(0.8, 0, 0.02), Vector3(1.42, 1.0, 0.65))
	if sidewalk_sign != "":
		solid.block(Vector3(1.1, 0, 0.9), Vector3(0.58, 0.96, 0.44))
	add_child(solid)
	if sidewalk_sign != "":
		var sign := Art.sidewalk_board(sidewalk_sign)
		sign.position = Vector3(1.1, 0, 0.9)
		add_child(sign)
		_out_front.append(["board", sign, 1 if stand else 0])
	if stand:
		_out_front.append(["stand", front.get_node("FruitStand"), 0])
	_solid = solid

## What a car does here: world/knocks.gd.
func knock_parts() -> Dictionary:
	return {"solid": _solid, "things": _out_front}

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
	base_income = e.income
	base_cap = e.cap
	level2_share = e.level2
	front_title = e.front_title
	awning = e.awning
	board = e.board
	stand = e.stand
	sidewalk_sign = e.sidewalk_sign

## Whether p, on the ground plane, is within `margin` metres of what the storefront puts
## on the sidewalk: the front itself, the fruit stand and the A-frame board (the boxes of
## Art.bodega_front and Art.sidewalk_board, from the wall out). The awning is overhead and
## doesn't count. pedestrian.gd keeps walkers out of it.
func in_front(p: Vector2, margin := 0.0) -> bool:
	var at := to_local(Vector3(p.x, global_position.y, p.y))
	var reach := FRONT_WALL + 0.2
	if stand:
		reach = STAND_REACH
	if sidewalk_sign != "":
		reach = BOARD_REACH
	return Rect2(-FRONT_WIDTH * 0.5, FRONT_WALL, FRONT_WIDTH, reach - FRONT_WALL).grow(margin).has_point(Vector2(at.x, at.z))

## False until configure() is given a catalog id.
func is_valid() -> bool:
	return id != ""

func prompt(player) -> String:
	if not owned:
		if GameState.cash < price:
			return "%s for sale: $%d (you have $%d)" % [business_name, price, GameState.cash] + income_line()
		return "%s: Buy the %s for $%d" % [Controls.use_key(), business_name.to_lower(), price] + income_line()
	# Three short lines: the register, the next level, the stash.
	var text := "Register is empty" if register <= 0 else "%s: Collect $%d" % [Controls.use_key(), register]
	if GameState.heat > 0.0:
		var near := StreetRules.cop_within(player.global_position, StreetRules.LAY_LOW_COP_DIST, get_tree().get_nodes_in_group("cops"))
		text += ". Cops too close to lay low" if near else ". Laying low, heat cooling"
	elif upkeep_owed() > 0:
		text += ". $%d upkeep owed" % upkeep_owed()
	else:
		text += ". Makes $%d a minute after upkeep" % income_per_minute()
	return text + upgrade_line() + SafeSpot.stash_lines()

## What it would make once its upkeep is paid, for the prompt before you buy.
func income_line() -> String:
	return "\nMakes $%d a minute after upkeep" % income_per_minute()

## The upgrade line of the prompt: the next level, its price and what it does, or
## that the business is at the top. Cash on you and the stash both count here.
func upgrade_line() -> String:
	if level >= BusinessCatalog.MAX_LEVEL:
		return "\nLevel %d, fully upgraded" % level
	var cost := upgrade_cost()
	var what := BusinessCatalog.upgrade_blurb(level + 1)
	if GameState.cash_total() < cost:
		return "\nLevel %d: $%d (%s). You have $%d" % [level + 1, cost, what, GameState.cash_total()]
	return "\nHold %s: Level %d for $%d (%s)" % [Controls.use_key(), level + 1, cost, what]

## What the next level costs, or -1 at the top.
func upgrade_cost() -> int:
	return BusinessCatalog.upgrade_price(price, level + 1, level2_share)

## Whether holding the use key here does something: buys the next level of a business
## you own (player.gd asks before the tap's use, and times the hold).
func can_hold_use() -> bool:
	return owned and level < BusinessCatalog.MAX_LEVEL

func hold_use(_player) -> void:
	upgrade()

## Buys the next level, paid from the cash on you and then the stash. Returns false,
## with nothing taken, when the business isn't yours, is at the top, or you can't pay.
func upgrade() -> bool:
	if not owned or id == "" or level >= BusinessCatalog.MAX_LEVEL:
		return false
	var cost := upgrade_cost()
	if not GameState.spend_anywhere(cost, true):
		GameState.toast.emit("The %s upgrade costs $%d. You have $%d." % [business_name.to_lower(), cost, GameState.cash_total()])
		return false
	set_level(level + 1)
	GameState.business_levels[id] = level
	GameState.add_rep_for(&"business")  # a business milestone
	GameState.toast.emit("The %s is now level %d: %s." % [business_name.to_lower(), level, BusinessCatalog.upgrade_blurb(level)])
	return true

## Sets the level and what follows from it: the register cap and the income per tick.
func set_level(lvl: int) -> void:
	level = clampi(lvl, 1, BusinessCatalog.MAX_LEVEL)
	income = BusinessCatalog.income_at(base_income, level)
	register_cap = BusinessCatalog.cap_at(base_cap, level)
	if register < register_cap:
		_full_told = false  # a bigger register has room again
	_show_level()
	if label != null:
		_refresh()

## Heat cooled a second while laying low here, at this level.
func lay_low_rate() -> float:
	return GameState.HEAT_DECAY_PER_SEC * BusinessCatalog.lay_low_factor(level)

## Dollars a minute the business makes at its level, after upkeep.
func income_per_minute() -> int:
	return roundi(Upkeep.net_per_minute(income, tick))

## Upkeep not paid yet: the next income goes to it first.
func upkeep_owed() -> int:
	return int(GameState.bills.get(id, {}).get("owed", 0))

## Whether this business is yours and has a bill to pay for `today`.
func upkeep_due(today: int) -> bool:
	return owned and GameState.bills.has(id) and int(GameState.bills[id].day) < today

## Pays the day's bill from the register and settles up to `today`, however many days
## that is. Returns the dollars taken.
func pay_upkeep(today: int) -> int:
	var before := register
	var after := Upkeep.settle(register, upkeep_owed(), Upkeep.bill(income, tick))
	register = after.register
	GameState.bills[id] = {"owed": after.owed, "day": today}
	if register < register_cap:
		_full_told = false
	_refresh()
	return before - register

## A tick's income: what is owed for upkeep comes off first, the rest fills the register.
func _earn() -> void:
	var kept := income
	if upkeep_owed() > 0:
		var after := Upkeep.pay_from_income(upkeep_owed(), income)
		GameState.bills[id].owed = after.owed
		kept = after.kept
	register = mini(register + kept, register_cap)

## An upgraded storefront's sign takes the level's colour; no new meshes or lights.
func _show_level() -> void:
	if _front_sign != null:
		_front_sign.modulate = SIGN_TINTS.get(level, Color(1, 0.95, 0.8))

## Cash can be stashed at a business you own.
func can_stash() -> bool:
	return owned

## Cools heat for delta seconds if this business is yours and no cop is within
## StreetRules.LAY_LOW_COP_DIST of the player. Returns true if it did.
func lay_low(delta: float, player_pos: Vector3, cops: Array) -> bool:
	if not owned or StreetRules.cop_within(player_pos, StreetRules.LAY_LOW_COP_DIST, cops):
		return false
	GameState.cool(lay_low_rate() * delta)
	return true

func use(_player) -> void:
	if not owned:
		if GameState.spend(price):
			owned = true
			if id != "":
				# The rest of today is free, so the first bill comes after a full day.
				GameState.bills[id] = {"owed": 0, "day": Upkeep.day(GameState.elapsed) + 1}
			GameState.toast.emit("You own the %s. It earns while you're out." % business_name.to_lower())
			GameState.add_business(id)
			marker.mesh.material.albedo_color = Color(0.25, 0.75, 0.4)
			for b in get_tree().get_nodes_in_group("businesses"):
				b._refresh()  # the next one for sale becomes the landmark
			bought.emit()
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
	set_level(int(GameState.business_levels.get(id, 1)) if is_owned else 1)
	register = clampi(saved_register, 0, register_cap) if is_owned else 0
	_restore_bill()
	if owned:
		marker.mesh.material.albedo_color = Color(0.25, 0.75, 0.4)
	_refresh()

## Puts the saved bill right: a business with none that makes sense (a converted save, one
## from before upkeep) is settled up to today, so loading never bills for time not played.
func _restore_bill() -> void:
	if id == "":
		return
	if not owned:
		GameState.bills.erase(id)
		return
	var today := Upkeep.day(GameState.elapsed)
	if not GameState.bills.has(id) or int(GameState.bills[id].day) > today + 1:
		GameState.bills[id] = {"owed": 0, "day": today}
	GameState.bills[id].owed = mini(upkeep_owed(), Upkeep.bill(income, tick))

func _process(delta: float) -> void:
	if not owned:
		return
	if _guest and is_instance_valid(_guest) and GameState.heat > 0.0:
		lay_low(delta, _guest.global_position, get_tree().get_nodes_in_group("cops"))
	_t += delta
	if _t >= tick:
		while _t >= tick and tick > 0.0:
			_t -= tick  # what is over counts toward the next one
			_earn()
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
	var lv := "  LV %d" % level if level > 1 else ""
	label.text = "%s%s (yours)\nregister: $%d" % [business_name, lv, register] if owned else "%s\nFOR SALE $%d" % [business_name, price]
