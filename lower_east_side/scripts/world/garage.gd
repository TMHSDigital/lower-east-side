extends Node3D
## Brisk Auto Body: a roll-up door on a building front, where Lenny's special order
## (catalog/jobs.gd steal_order) is dropped off. Just the look: the job runner's marker
## and the arrow show where to stop. Not an Interactable, so the shop signs, tag gates
## and street lamps, which keep clear of those, are placed as before it existed.

const DOOR_W := 3.4
const DOOR_H := 2.9
const FAR := 120.0  # metres: past this the door isn't drawn

func _ready() -> void:
	add_to_group("garages")
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.42, 0.44, 0.46)
	steel.roughness = 0.55
	steel.metallic = 0.3
	var door := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(DOOR_W, DOOR_H, 0.12)
	box.material = steel
	door.mesh = box
	door.position = Vector3(0, DOOR_H * 0.5, -0.42)  # against the wall, +Z faces the street
	door.visibility_range_end = FAR
	add_child(door)
	var sign := Label3D.new()
	sign.text = "BRISK AUTO BODY"
	sign.font_size = 64
	sign.pixel_size = 0.006
	sign.outline_size = 6
	sign.modulate = Color(0.95, 0.8, 0.25)
	sign.position = Vector3(0, DOOR_H - 0.45, -0.35)
	sign.visibility_range_end = 60.0
	add_child(sign)
