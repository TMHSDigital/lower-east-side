extends Interactable
## The hydrant the player stands by (world/hydrants.gd moves this to it): opened and shut with a
## wrench, and made legal with a spray cap. Shutting takes a held key, so that a press too many
## while talking to Curtis Boone never does it.

const Controls := preload("res://scripts/controls.gd")

var house: Node  # world/hydrants.gd
var spot := {}

func _ready() -> void:
	setup("", Color.WHITE)
	marker.visible = false
	label.visible = false

## What E does here: "open", "cap", "shut" or "" for nothing.
func does() -> String:
	if spot.is_empty():
		return ""
	if house.is_at(spot.p):
		if GameState.spray_cap and not house.capped():
			return "cap"
		return "shut" if GameState.wrench else ""
	return "open" if GameState.wrench and house.hot and not house.running() else ""

func prompt(_player) -> String:
	match does():
		"open":
			return "%s: Open the hydrant" % Controls.use_key()
		"cap":
			return "%s: Fit the spray cap" % Controls.use_key()
		"shut":
			return "Hold %s: Shut the hydrant" % Controls.use_key()
	if spot.is_empty() or house.is_at(spot.p) or not house.hot:
		return ""
	if not GameState.wrench:
		return "You'd need a wrench for that. Curtis Boone has one."
	return "Just a dribble. There's pressure for one at a time, and %s has it." % (house.at.name if house.at.get("name", "") != "" else "another block")

func use(_player) -> void:
	match does():
		"open":
			house.open(spot, true)
		"cap":
			house.fit_cap()

func can_hold_use() -> bool:
	return does() == "shut"

func hold_use(_player) -> void:
	if does() == "shut":
		house.shut("You shut the hydrant. The whole block says aw.")

## A cap in hand goes on, whoever stands nearer.
func comes_first() -> bool:
	return does() == "cap"
