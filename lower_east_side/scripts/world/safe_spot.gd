extends Interactable
## The one fixed place to bank cash: a steel door with a small sign. Standing at it
## (or at a business you own) you can stash the cash on you, where busts, knockouts
## and deaths can't take it. Appended last in places.gd so no other place moves.

const Controls := preload("res://scripts/controls.gd")

func _ready() -> void:
	setup("LOCKUP\nstash", Color(0.6, 0.75, 0.9), Vector3(1.0, 2.1, 0.3))
	marker.visible = false
	make_landmark(5.4, Color(0.75, 0.9, 1.0))  # over the signs of the shops beside it
	add_to_group("safe_spots")
	_build_door()

func _build_door() -> void:
	var steel := _mat(Color(0.32, 0.36, 0.4), 0.45)
	var frame := _mat(Color(0.12, 0.12, 0.14), 0.8)
	var parts := [
		[Vector3(1.3, 2.35, 0.14), Vector3(0, 1.175, -0.4), frame],  # frame, a little wider than the door
		[Vector3(1.0, 2.15, 0.1), Vector3(0, 1.1, -0.33), steel],  # the door
		[Vector3(0.08, 0.08, 0.1), Vector3(0.34, 1.05, -0.25), _mat(Color(0.85, 0.7, 0.2), 0.3)],  # handle
		[Vector3(0.5, 0.3, 0.05), Vector3(0, 2.6, -0.34), _mat(Color(0.85, 0.7, 0.2), 0.5)],  # sign plate
	]
	for p in parts:
		var m := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = p[0]
		box.material = p[2]
		m.mesh = box
		m.position = p[1]
		add_child(m)
	var plate := Label3D.new()
	plate.text = "LOCKUP"
	plate.font_size = 48
	plate.pixel_size = 0.0045
	plate.modulate = Color(0.1, 0.08, 0.04)
	plate.position = Vector3(0, 2.6, -0.3)
	plate.visibility_range_end = 40.0
	add_child(plate)

static func _mat(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

## The stash line for any place you can stash at (this door and the businesses you
## own): what pressing the key does now, and the hold to withdraw. "" when there is
## nothing to move either way.
static func stash_lines() -> String:
	var out: Array[String] = []
	if GameState.cash > 0:
		out.append("%s: Stash $%d" % [Controls.stash_key(), GameState.cash])
	if GameState.stash > 0:
		out.append("Hold %s: Take out $%d" % [Controls.stash_key(), GameState.stash])
	return "\n" + "    ".join(out) if not out.is_empty() else ""

## You can always stash here.
func can_stash() -> bool:
	return true

func prompt(_player) -> String:
	var lines := stash_lines()
	if lines == "":
		return "The lockup. Stashed cash is safe from busts and knockouts."
	return lines.trim_prefix("\n")
