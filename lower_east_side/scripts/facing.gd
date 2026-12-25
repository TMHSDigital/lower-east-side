extends SkeletonModifier3D
## Turns a person's head, and the neck with it, toward something, on top of whatever move they are
## in. Never further than a neck goes, and with the unhurried start and stop of someone looking up.

const YAW := 1.2  # radians to either side
const UP := 0.45
const DOWN := 0.6
const SPEED := 4.5  # how fast it closes in, a second
const NECK := 0.4  # the neck's share of the turn

var body: Node3D  # what faces the way the person sits or stands (+z)
var target: Node3D  # who they look at, or null
var lift := 1.55  # meters above the target's feet that is looked at
var _yaw := 0.0
var _pitch := 0.0
var _rate := Vector2.ZERO
var _on := 0.0
var _neck := -1
var _head := -1
var _nose := Vector3.ZERO  # the way the face points, in the head bone's own axes
var _last := 0

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or body == null:
		return
	var into := sk.global_transform.affine_inverse()
	var ahead := (into.basis * body.global_basis.z).normalized()
	var up := (into.basis * Vector3.UP).normalized()
	if _head < 0:
		_neck = sk.find_bone("Bip01 Neck")
		_head = sk.find_bone("Bip01 Head")
		if _head < 0 or _neck < 0:
			active = false
			return
		_nose = (sk.get_bone_global_rest(_head).basis.orthonormalized().inverse() * ahead).normalized()
	var now := Time.get_ticks_usec()
	var dt := clampf((now - _last) / 1000000.0, 0.0, 0.05)
	_last = now
	if get_tree().paused and not can_process():
		dt = 0.0
	var pose := sk.get_bone_global_pose(_head)
	var side := up.cross(ahead)
	var want := Vector2(_yaw, _pitch)
	var sees := false
	if target != null and is_instance_valid(target) and target.is_inside_tree():
		var to := (into * (target.global_position + Vector3(0, lift, 0)) - pose.origin).normalized()
		var yaw := atan2(to.dot(side), to.dot(ahead))
		if absf(yaw) < YAW + 0.5:  # further round they don't bother
			sees = true
			want = Vector2(clampf(yaw, -YAW, YAW), clampf(asin(clampf(to.dot(up), -1.0, 1.0)), -DOWN, UP))
	# A spring without a bounce: no snap at the start, none at the end.
	var pull := (want - Vector2(_yaw, _pitch)) * SPEED * SPEED - _rate * 2.0 * SPEED
	_rate += pull * dt
	_yaw += _rate.x * dt
	_pitch += _rate.y * dt
	_on = move_toward(_on, 1.0 if sees else 0.0, dt * 1.4)
	if _on <= 0.0:
		_rate = Vector2.ZERO
		_yaw = 0.0
		_pitch = 0.0
		return
	var goal := (ahead * cos(_yaw) + side * sin(_yaw)) * cos(_pitch) + up * sin(_pitch)
	var nose := (pose.basis.orthonormalized() * _nose).normalized()
	var turn := Quaternion(nose, goal.normalized())
	var share := smoothstep(0.0, 1.0, _on) * 0.9  # a little of the move's own nodding stays
	_turn(sk, _neck, Quaternion.IDENTITY.slerp(turn, share * NECK))
	_turn(sk, _head, Quaternion.IDENTITY.slerp(turn, share * (1.0 - NECK)))

func _turn(sk: Skeleton3D, bone: int, by: Quaternion) -> void:
	var at := sk.get_bone_global_pose(bone)
	sk.set_bone_global_pose(bone, Transform3D(Basis(by) * at.basis, at.origin))
