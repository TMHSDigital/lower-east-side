extends SkeletonModifier3D
## The player's right arm going out to something, on top of whatever move they are in: into a
## pocket, along a gate with a spray can. The hand follows its goal; further than the arm is long
## it only points there.

const ARM := ["upperarm_r", "lowerarm_r", "hand_r"]
const FINGERS := ["thumb", "index", "middle", "ring", "pinky"]
const FIST := 0.085  # meters from the wrist to the middle of the hand
const OUT := 5.0  # how fast the arm goes out, a second...
const BACK := 3.2  # ...and comes back
const FOLLOW := 14.0

var goal := Callable()  # the place in the world the hand goes to, or none
var grip := false  # the fingers close
var _on := 0.0
var _closed := 0.0
var _at := Vector3.ZERO
var _hand := Vector3.ZERO
var _bones: Array[int] = []
var _fist := {}  # bone: how it is turned in a fist
var _frame := -1

## The arm of this figure, or null for one without it.
static func of(holder: Node3D, make := true) -> SkeletonModifier3D:
	if holder == null:
		return null
	if holder.has_meta("reach"):
		return holder.get_meta("reach")
	var found := holder.find_children("*", "Skeleton3D", true, false)
	if not make or found.is_empty() or (found[0] as Skeleton3D).find_bone(ARM[0]) < 0:
		return null
	var r: SkeletonModifier3D = load("res://scripts/reach.gd").new()
	r.name = "Reach"
	for b: String in ARM:
		r._bones.append(found[0].find_bone(b))
	r._learn_fist(holder, found[0])
	r.active = false
	found[0].add_child(r)
	holder.set_meta("reach", r)
	return r

func to(where: Callable, closed := false) -> void:
	if not active:
		_on = 0.0
		_hand = fist()
		_at = where.call()
	goal = where
	grip = closed
	active = true

func back() -> void:
	goal = Callable()

## Where the middle of the hand is, in the world, whatever move it is in. While the arm is out it
## is noted as it is posed: anybody else who asks the skeleton gets the pose from before that.
func fist() -> Vector3:
	if active:
		return _hand
	var sk := get_skeleton()
	var hand := sk.get_bone_global_pose(_bones[2]).origin
	var way := (hand - sk.get_bone_global_pose(_bones[1]).origin).normalized()
	return sk.global_transform * (hand + way * FIST / sk.global_basis.y.length())

func _learn_fist(holder: Node3D, sk: Skeleton3D) -> void:
	var ap := Art.anim_player(holder)
	if ap == null or not ap.has_animation(&"punch_1"):
		return
	var a := ap.get_animation(&"punch_1")
	for i in a.get_track_count():
		var b := String(a.track_get_path(i).get_concatenated_subnames())
		if a.track_get_type(i) == Animation.TYPE_ROTATION_3D and b.ends_with("_r") and FINGERS.any(func(f): return b.begins_with(f)):
			_fist[sk.find_bone(b)] = a.rotation_track_interpolate(i, 0.0)

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or _bones.size() != 3 or _bones.has(-1):
		return
	var dt := get_process_delta_time() if _frame != Engine.get_process_frames() and can_process() else 0.0
	_frame = Engine.get_process_frames()
	var out := goal.is_valid()
	_on = move_toward(_on, 1.0 if out else 0.0, dt * (OUT if out else BACK))
	_closed = move_toward(_closed, 1.0 if out and grip else 0.0, dt * 8.0)
	if out:
		_at = _at.lerp(goal.call(), 1.0 - exp(-FOLLOW * dt))
	elif _on <= 0.0:
		active = false
		return
	var into := sk.global_transform.affine_inverse()
	var size := sk.global_basis.y.length()
	var pose: Array[Transform3D] = []
	for b in _bones:
		pose.append(sk.get_bone_global_pose(b))
	var shoulder := pose[0].origin
	var up := (into.basis * Vector3.UP).normalized()
	var a := shoulder.distance_to(pose[1].origin)
	var b := pose[1].origin.distance_to(pose[2].origin)
	var far := into * _at - shoulder
	far = far.normalized() * maxf(far.length() - FIST / size, 0.0)
	# Halfway out the hand goes round in front of the body, not straight through it.
	var way := (pose[2].origin - shoulder).lerp(far, smoothstep(0.0, 1.0, _on))
	var d := clampf(way.length(), absf(a - b) + 0.02 / size, (a + b) * 0.985)
	var n := way.normalized()
	# The elbow hangs down and a little to the outside.
	var ahead := up.cross((pose[0].origin - sk.get_bone_global_pose(sk.find_bone("upperarm_l")).origin).normalized())
	var right := ahead.cross(up).normalized()
	if right.dot(shoulder - sk.get_bone_global_pose(sk.find_bone("upperarm_l")).origin) < 0.0:
		right = -right
	var old := pose[1].origin - shoulder
	old -= n * old.dot(n)
	var hang := -up * 0.9 + right * 0.45
	hang -= n * hang.dot(n)
	var bend := old.normalized().lerp(hang.normalized(), _on)
	bend = (bend - n * bend.dot(n)).normalized()
	var along := (a * a + d * d - b * b) / (2.0 * d)
	var elbow := shoulder + n * along + bend * sqrt(maxf(a * a - along * along, 0.0))
	var wrist := shoulder + n * d
	var upper := Quaternion((pose[1].origin - shoulder).normalized(), (elbow - shoulder).normalized())
	var lower := Quaternion((pose[2].origin - pose[1].origin).normalized(), (wrist - elbow).normalized())
	sk.set_bone_global_pose(_bones[0], Transform3D(Basis(upper) * pose[0].basis, shoulder))
	sk.set_bone_global_pose(_bones[1], Transform3D(Basis(lower) * pose[1].basis, elbow))
	sk.set_bone_global_pose(_bones[2], Transform3D(Basis(lower) * pose[2].basis, wrist))
	_hand = sk.global_transform * (wrist + (wrist - elbow).normalized() * FIST / size)
	if _closed > 0.0:
		for f in _fist:
			sk.set_bone_pose_rotation(f, sk.get_bone_pose_rotation(f).slerp(_fist[f], _closed * 0.8))
