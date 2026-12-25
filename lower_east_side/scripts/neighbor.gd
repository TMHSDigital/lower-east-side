extends Interactable
## Someone on the street who will talk when talked to: Mrs. Baptiste on her steps. The reach is
## in front of them, where the player stands (world/regulars.gd puts it there).

const Controls := preload("res://scripts/controls.gd")

var street: Node  # world/regulars.gd
var who: Node3D  # the regular

func _ready() -> void:
	setup("", Color.WHITE)
	marker.visible = false
	label.visible = false

func prompt(_player) -> String:
	if who == null or not is_instance_valid(who) or not who.in_place() or street.speaker == who:
		return ""
	return "%s: Give Mrs. Baptiste the coffee" % Controls.use_key() if GameState.coffee else Controls.talk_prompt("Mrs. Baptiste")

func use(player) -> void:
	if prompt(player) != "":
		street.greet(who)
