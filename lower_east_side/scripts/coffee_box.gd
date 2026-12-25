extends Interactable
## The coffee urn beside the bodega: a dollar in the tin, one cup at a time. Mrs. Baptiste
## takes hers black with two sugars (world/regulars.gd).

const Controls := preload("res://scripts/controls.gd")
const Stoop := preload("res://scripts/world/stoop.gd")
const PRICE := 1

func _ready() -> void:
	setup("COFFEE", Color.WHITE)
	marker.visible = false
	label.position.y = 1.7
	label.visibility_range_end = 20.0
	add_child(Stoop.urn())

func prompt(_player) -> String:
	if GameState.coffee:
		return "You have a coffee. Somebody on a stoop would like it."
	if GameState.cash < PRICE:
		return "Coffee: $%d. It's an honor box, and you have no honor on you." % PRICE
	return "%s: Take a coffee for $%d" % [Controls.use_key(), PRICE]

func use(_player) -> void:
	if GameState.coffee or not GameState.spend(PRICE):
		return
	GameState.coffee = true
	Art.sfx(get_tree(), "cash")
	GameState.toast.emit("One coffee, two sugars. Mrs. Baptiste on Allen takes hers like that.")
