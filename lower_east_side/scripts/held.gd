extends RefCounted
## The weapon in somebody's hand: the handgun, the bat or the baton (assets/arms) on the bone of
## the right hand. Looks only; what a weapon does is in catalog/weapons.gd and combat/.

const DIR := "res://assets/arms/"
const SHOWN: Array[String] = ["handgun", "bat", "baton"]
const NAME := "InHand"
const MUZZLE := Vector3(0, 0.054, 0.15)  # the end of the handgun's barrel, in its own space
## How each skeleton's right hand holds things, in meters and in the hand bone's own space (`unit`: meters to
## one of its units): the middle
## of the fist, which way a gun points and which way is its top, and how a stick runs through it.
const GRIPS := {
	"hand_r": {"fist": Vector3(-0.022, 0.082, 0.004), "gun": Vector3(-0.182, 0.942, -0.282), "top": Vector3(0.67, 0.329, 0.666),
		"stick": Vector3(0.735, 0.34, 0.587), "unit": 1.0},
	"Bip01 R Hand": {"fist": Vector3(0.075, 0.022, -0.003), "gun": Vector3(0.97, -0.015, -0.243), "top": Vector3(0.24, -0.095, 0.966),
		"stick": Vector3(0.215, -0.215, 0.953), "unit": 0.01},
}
const GUN_IN_FIST := Vector3(0, 0.028, -0.03)  # from the middle of the fist to the handgun's own middle

static var _meshes := {}

## Puts `weapon` (an id; "" or fists for nothing) in the right hand of a figure.
static func show(holder: Node3D, weapon: String) -> void:
	if holder == null:
		return
	var want := weapon if weapon in SHOWN else ""
	var hand := _hand(holder)
	if hand == null:
		if want == "":
			return
		hand = _attach(holder)
		if hand == null:
			return
	if hand.get_meta("weapon", "") == want:
		return
	hand.set_meta("weapon", want)
	var mi: MeshInstance3D = hand.get_child(0)
	mi.mesh = mesh(want)
	mi.transform = _held(hand, want)
	mi.visible = want != ""

## Puts any small thing in the right hand, its own middle in the middle of the fist; drop it by
## freeing it.
static func carry(holder: Node3D, thing: Node3D) -> bool:
	var hand := _hand(holder)
	if hand == null and holder:
		hand = _attach(holder)
	if hand == null:
		return false
	var g: Dictionary = GRIPS[hand.bone_name]
	hand.add_child(thing)
	thing.position = g.fist / g.unit
	return true

## What is in the figure's hand: "" for nothing.
static func shown(holder: Node3D) -> String:
	var hand := _hand(holder)
	return hand.get_meta("weapon", "") if hand else ""

## Where the barrel ends in the world, or `other` with no gun in hand.
static func muzzle(holder: Node3D, other: Vector3) -> Vector3:
	if shown(holder) != "handgun" or not holder.is_inside_tree():
		return other
	# From the skeleton as it is posed now: the attachment itself follows a moment later.
	var hand := _hand(holder)
	var sk: Skeleton3D = hand.get_parent()
	return sk.global_transform * sk.get_bone_global_pose(sk.find_bone(hand.bone_name)) * (hand.get_child(0) as Node3D).transform * MUZZLE

static func mesh(weapon: String) -> Mesh:
	if weapon == "":
		return null
	if not _meshes.has(weapon):
		var path := DIR + weapon + ".glb"
		var m: Mesh = null
		if ResourceLoader.exists(path):
			var scene := (load(path) as PackedScene).instantiate()
			m = (scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
			scene.free()
			var paint := StandardMaterial3D.new()  # the colors are painted on the corners
			paint.vertex_color_use_as_albedo = true
			paint.roughness = 0.42 if weapon != "bat" else 0.6
			paint.metallic = 0.55 if weapon == "handgun" else 0.0
			m.surface_set_material(0, paint)
		_meshes[weapon] = m
	return _meshes[weapon]

static func _hand(holder: Node3D) -> BoneAttachment3D:
	return holder.find_child(NAME, true, false) as BoneAttachment3D if holder else null

static func _attach(holder: Node3D) -> BoneAttachment3D:
	for sk: Skeleton3D in holder.find_children("*", "Skeleton3D", true, false):
		for bone in GRIPS:
			if sk.find_bone(bone) < 0:
				continue
			var hand := BoneAttachment3D.new()
			hand.name = NAME
			sk.add_child(hand)
			hand.bone_name = bone
			var mi := MeshInstance3D.new()
			mi.visibility_range_end = 60.0
			hand.add_child(mi)
			return hand
	return null

## Where a weapon goes under the hand bone. The crowd's skeletons are made in centimeters.
static func _held(hand: BoneAttachment3D, weapon: String) -> Transform3D:
	var g: Dictionary = GRIPS[hand.bone_name]
	var gun := weapon == "handgun"
	var z: Vector3 = (g.gun if gun else g.stick).normalized()
	var x: Vector3 = (g.top as Vector3).cross(z) if gun else (g.gun as Vector3).cross(z)
	var b := Basis(x.normalized(), z.cross(x.normalized()), z)
	var at: Vector3 = g.fist + (b * GUN_IN_FIST if gun else Vector3.ZERO)
	return Transform3D(b.scaled(Vector3.ONE / g.unit), at / g.unit)
