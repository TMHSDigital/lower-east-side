extends Interactable
## Someone on the street who will talk when talked to: Mrs. Baptiste on her steps, Curtis Boone
## by his hydrant. The reach is in front of them, where the player stands (world/regulars.gd puts
## it there).

const Controls := preload("res://scripts/controls.gd")

const CURTIS_REACH := 3.0  # to the far side of his hydrant
const ADELE := "Female_Party_02"

var street: Node  # world/regulars.gd
var who: Node3D  # the regular

func _ready() -> void:
	setup("", Color.WHITE)
	marker.visible = false
	label.visible = false
	if who != null and who.who != ADELE:
		for c in get_children():
			if c is CollisionShape3D:
				(c.shape as SphereShape3D).radius = CURTIS_REACH

func prompt(_player) -> String:
	if who == null or not is_instance_valid(who) or not who.in_place():
		return ""
	if who.who != ADELE:  # while he speaks as well, or the next press would go to his hydrant
		return Controls.talk_prompt("Curtis Boone")
	if street.speaker == who:
		return ""
	return "%s: Give Mrs. Baptiste the coffee" % Controls.use_key() if GameState.coffee else Controls.talk_prompt("Mrs. Baptiste")

func use(player) -> void:
	if prompt(player) != "":
		if who.who == ADELE:
			street.greet(who)
		elif street.speaker != who or comes_first():  # he isn't cut short for nothing
			get_tree().call_group("hydrants", "greet", who)

## With something to hand over he goes before the hydrant he stands by.
func comes_first() -> bool:
	if who == null or not is_instance_valid(who) or who.who == ADELE or not who.in_place():
		return false
	return get_tree().get_nodes_in_group("hydrants").any(func(h): return h.gift() != "")
