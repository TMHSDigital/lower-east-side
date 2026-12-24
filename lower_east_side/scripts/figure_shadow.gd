extends MeshInstance3D
## The soft shadow under a person made by look.gd. It stays under the body: between the feet
## while they stand or run, and stretched along them while they lie on the ground.

const BONES := [["pelvis", "head", "foot_l", "foot_r"], ["Bip01 Pelvis", "Bip01 Head", "Bip01 L Foot", "Bip01 R Foot"]]
const ROOM := 0.42  # metres it reaches past those bones, both sides together
const SMALLEST := 0.55
const FLAT := 0.7  # with the head lower than this the person is lying

var _sk: Skeleton3D
var _bones: Array[int] = []

func setup(sk: Skeleton3D) -> void:
	_sk = sk
	for names in BONES:
		if sk.find_bone(names[0]) >= 0:
			for n in names:
				_bones.append(sk.find_bone(n))
	(mesh as PlaneMesh).material.albedo_color.a = 0.8
	set_process(_bones.size() == 4 and not _bones.has(-1))

func _process(_delta: float) -> void:
	if not is_visible_in_tree() or not is_instance_valid(_sk):
		return
	var to_holder: Transform3D = (get_parent() as Node3D).global_transform.affine_inverse() * _sk.global_transform
	var at := _bones.map(func(b): return to_holder * _sk.get_bone_global_pose(b).origin)
	var points: Array = at if at[1].y < FLAT else [at[2], at[3]]
	var box := AABB(points[0], Vector3.ZERO)
	for p in points:
		box = box.expand(p)
	var mid := box.get_center()
	position = Vector3(mid.x, position.y, mid.z)
	var wide: float = (mesh as PlaneMesh).size.x
	scale = Vector3(maxf(box.size.x + ROOM, SMALLEST) / wide, 1.0, maxf(box.size.z + ROOM, SMALLEST) / wide)
