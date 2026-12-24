extends Interactable
## The door of one of the city's shops (catalog/shops.gd) that sell a new look: stands in front
## of the shop's sign. main.gd opens the shop itself (visit).

const Controls := preload("res://scripts/controls.gd")
const StreetRules := preload("res://scripts/street_rules.gd")
const Strings := preload("res://scripts/ui/strings.gd")
const COP_DIST := 15.0  # a cop this close and nobody lets you in
const STEP := 1.3  # meters from the sign to where you stand to go in

var kind := ""
var front := {}  # the sign: {xz, n, text}, from signs.gd
var visit := Callable()  # called with this door

func _ready() -> void:
	setup(Strings.t("shop_" + kind), Color.WHITE)
	marker.visible = false
	# The sign over the door has the name; this says which of the many signs are open.
	label.position.y = 3.9
	label.modulate = Color(1.0, 0.92, 0.7)

## Why the player can't go in now, or "".
static func refusal(carrying: String, at: Vector3, cops: Array) -> String:
	if StreetRules.too_hot():
		return Strings.t("shop_wanted")
	if StreetRules.cop_within(at, COP_DIST, cops):
		return Strings.t("shop_cop")
	if carrying != "" or GameState.job.get("package", false):
		return Strings.t("shop_goods")
	if float(GameState.job.get("left", -1.0)) >= 0.0:
		return Strings.t("shop_job")
	return ""

func _refusal(player) -> String:
	return refusal(player.carrying, player.global_position, get_tree().get_nodes_in_group("cops"))

func prompt(player) -> String:
	if kind == "pharmacy":
		return Strings.t("shop_nothing")
	var why := _refusal(player)
	if why != "":
		return why
	return Strings.t("shop_free" if kind == "barber" and not GameState.look_offered else "shop_go") % [Controls.use_key(), Strings.t("make_title_" + kind)]

func use(player) -> void:
	if kind != "pharmacy" and _refusal(player) == "" and visit.is_valid():
		visit.call(self)
