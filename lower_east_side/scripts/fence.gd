extends Interactable
## Buys stolen goods. No questions asked.

const Crowd := preload("res://scripts/crowd.gd")
const Controls := preload("res://scripts/controls.gd")
const Solid := preload("res://scripts/world/solid.gd")
const TITLE := "Goldfinch Pawn & Gold"  # his shop; "the fence" is the man
const PRICES := {"car stereo": 140, "camcorder": 220, "cassette player": 90, "sunglasses case": 60, "pager": 160}
# What three of them were called in older saves; each kept its price.
const ONCE := {"laptop bag": "camcorder", "GPS unit": "cassette player", "phone": "pager"}
# Every few minutes of play the fence asks for one item and pays double for it.
const SELLS := 7  # pawn goods, in the windows (signs.gd, KINDS)
const WANTED_EVERY := 180.0  # seconds of play per wanted item

var _guy: Node3D  # the fence himself
var _solid: Node3D
var _slot := -1  # the time slot whose wanted item was last announced

## What the fence buys an item from a save as: older saves have older names. "" if he doesn't.
static func known(item) -> String:
	if typeof(item) != TYPE_STRING:
		return ""
	var now: String = ONCE.get(item, item)
	return now if PRICES.has(now) else ""

## The item wanted in a time slot, from the run seed alone. Play time and the seed
## are both saved, so a continued run asks for the same thing. Each slot steps one
## to four places along the list from the last, so the same item never comes twice
## in a row.
static func wanted_for(seed: int, slot: int) -> String:
	var items := PRICES.keys()
	var i: int = abs(hash([seed, "fence"])) % items.size()
	for k in range(1, slot + 1):
		i = (i + 1 + abs(hash([seed, "fence", k])) % (items.size() - 1)) % items.size()
	return items[i]

## What the fence wants right now.
func wanted() -> String:
	return wanted_for(GameState.run_seed, _slot_now())

func _slot_now() -> int:
	return int(GameState.elapsed / WANTED_EVERY)

func _ready() -> void:
	setup(TITLE.to_upper() + "\nbuys stolen goods", Color(0.85, 0.7, 0.15), Vector3(1.2, 2.2, 1.2))
	marker.visible = false
	# Keep the floating title well clear of the shop's own sign board.
	make_landmark(5.4, Color(1.0, 0.85, 0.4))
	var front := Art.bodega_front(TITLE.to_upper(), Color(0.1, 0.1, 0.12), Color(0.08, 0.08, 0.1), false, SELLS)
	front.position.z = -0.4
	add_child(front)
	var guy := Crowd.person(Crowd.STREET.fence)
	if guy:
		guy.position = Vector3(0.9, 0, 0.3)
		add_child(guy)
		_guy = guy
	var solid := Solid.new()
	solid.person(Vector3(0.9, 0, 0.3))
	add_child(solid)
	_solid = solid

## What a car does here: world/knocks.gd.
func knock_parts() -> Dictionary:
	return {"person": _guy, "solid": _solid, "things": []}

func prompt(player) -> String:
	if player.carrying == "":
		return "The fence wants a %s: double money. Hit some cars." % wanted()
	var hot := ", wanted!" if player.carrying == wanted() else ""
	return "%s: Sell %s ($%d%s)" % [Controls.use_key(), player.carrying, _price(player.carrying), hot]

func use(player) -> void:
	if player.carrying == "":
		return
	var item: String = player.carrying
	player.carry("", _guy)
	GameState.goods_sold += 1
	GameState.add_rep_for(&"hustle")
	GameState.add_cash(_price(item), "sold " + item)

func _price(item: String) -> int:
	var base: int = PRICES.get(item, 80)
	return base * 2 if item == wanted() else base

func _process(_delta: float) -> void:
	var slot := _slot_now()
	if slot == _slot:
		return
	if _slot >= 0:  # the first item is in the prompt; only announce changes
		GameState.toast.emit("The fence is asking for a %s now: double money." % wanted())
	_slot = slot
