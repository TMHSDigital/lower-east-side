extends SkeletonModifier3D
## Feet that go with the body. Aiming, a raised guard, a blow given or taken are moves for somebody
## who stands still; when the body travels meanwhile, this keeps each foot where it was put on the
## ground until it has fallen behind, and then takes a real step with it: forward, back, sideways,
## or stumbling after a shove. walk() switches it on; it goes back to sleep when the body is still
## and both feet are where the move wants them. Looks only: it never moves the person.

const NAMES := {"pelvis": ["thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r"],
	"Bip01 Pelvis": ["Bip01 L Thigh", "Bip01 L Calf", "Bip01 L Foot", "Bip01 R Thigh", "Bip01 R Calf", "Bip01 R Foot"]}
## The moves it helps: those for somebody standing. Walking, running, jumps and falls have feet of their own.
const PLANTED := ["idle", "idle_fight", "idle_bat", "pistol_idle", "pistol_aim", "pistol_fire", "pistol_reload", "block",
	"hit", "hit_head", "punch_1", "punch_2", "punch_3", "swing_1", "swing_2", "baton_1", "baton_2"]
const GOING := 0.2  # m/s: slower than this the body stands
const FAR := 45.0  # meters from the camera past which nobody sees the feet
const STEP_SLOW := 0.27  # seconds a step takes at a stroll...
const STEP_FAST := 0.19  # ...and at 3 m/s and more
const LIFT := 0.11  # how high a foot is lifted on a full step
const OFF := 0.09  # meters a foot may be out of place before it steps, when the body stands
const APART := 0.1  # going sideways, one foot passes this far in front of the middle, the other behind
const DEEPEST := 0.2  # the hips give this much, at most, to let a foot reach

var _bones: Array[int] = []
var _pelvis := -1
var _moves: AnimationPlayer
var _on := 0.0  # how much of it shows
var _at: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]  # where each foot is, in the world, at floor height
var _from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _t: Array[float] = [-1.0, -1.0]  # how far through its step a foot is, 0..1, or -1 on the ground
var _last := 0  # the foot that stepped last
var _was := Vector3.ZERO  # where the body was
var _speed := Vector3.ZERO  # smoothed, along the ground
var _drop := 0.0
var _frame := -1
var _still := 0.0  # seconds without anything to do

## The body goes at `speed` m/s this tick: wakes the feet if the move it is in has none for it.
static func walk(holder: Node3D, speed: float) -> void:
	if holder == null or speed < GOING or holder.get_child_count() == 0:
		return
	var s: Node = holder.get_meta("steps") if holder.has_meta("steps") else null
	if s == null:
		var ap := Art.anim_player(holder)
		var found := holder.find_children("*", "Skeleton3D", true, false)
		if ap == null or found.is_empty():
			return
		s = load("res://scripts/steps.gd").new()
		s.name = "Steps"
		s._moves = ap
		s.active = false
		found[0].add_child(s)
		holder.set_meta("steps", s)
	if not s.active and String(s._moves.assigned_animation) in PLANTED and s._seen(holder):
		s._wake()

func _seen(holder: Node3D) -> bool:
	var cam := holder.get_viewport().get_camera_3d() if holder.is_inside_tree() else null
	return cam == null or cam.global_position.distance_to(holder.global_position) < FAR

func _find() -> bool:
	var sk := get_skeleton()
	for p in NAMES:
		if sk.find_bone(p) >= 0:
			_pelvis = sk.find_bone(p)
			for n in NAMES[p]:
				_bones.append(sk.find_bone(n))
	return _bones.size() == 6 and not _bones.has(-1)

func _wake() -> void:
	if _bones.is_empty() and not _find():
		return
	_on = 0.0
	_drop = 0.0
	_speed = Vector3.ZERO
	_t = [-1.0, -1.0]
	_frame = -1
	_still = 0.0
	active = true

## Where the feet are on the ground, and whether each is, for tests.
func feet() -> Array:
	return [[_at[0], _t[0] < 0.0], [_at[1], _t[1] < 0.0]]

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or _bones.size() != 6:
		return
	var body := (_moves.get_node(_moves.root_node) as Node3D).get_parent() as Node3D  # the holder: on the floor, facing +z
	var to_world := sk.global_transform
	var rest: Array[Vector3] = []  # where the move itself has each foot, on the floor
	var ankle: Array[float] = []  # and how high its ankle is over that
	for f in 2:
		var p := to_world * sk.get_bone_global_pose(_bones[f * 3 + 2]).origin
		ankle.append(p.y - body.global_position.y)
		rest.append(Vector3(p.x, body.global_position.y, p.z))
	if _frame < 0:
		_at = rest.duplicate()
		_was = body.global_position
	if _frame != Engine.get_process_frames():
		_frame = Engine.get_process_frames()
		step(body.global_transform, rest, get_process_delta_time())
	if not active:
		return
	_pose(sk, to_world, body, ankle)

## Moves the feet on by `dt`: `body` is where the person stands, `rest` where the move has the feet.
func step(body: Transform3D, rest: Array[Vector3], dt: float) -> void:
	if dt <= 0.0:
		return
	var went := (body.origin - _was) * Vector3(1, 0, 1)
	_was = body.origin
	if went.length() > 1.0:  # put somewhere else
		_at = rest.duplicate()
		_t = [-1.0, -1.0]
		went = Vector3.ZERO
	_speed = _speed.lerp(went / dt, 1.0 - exp(-18.0 * dt))
	var pace := _speed.length()
	var fits := String(_moves.assigned_animation) in PLANTED if _moves else true
	var secs := lerpf(STEP_SLOW, STEP_FAST, clampf(pace / 3.0, 0.0, 1.0))
	# Sideways the feet would run into each other: one passes in front, the other behind.
	var side := body.basis.z.normalized() * APART * clampf(absf(_speed.dot(body.basis.x.normalized())) / 1.0, 0.0, 1.0)
	var front := 0 if (rest[0] - rest[1]).dot(body.basis.z) >= 0.0 else 1
	var home: Array[Vector3] = []
	var way := _speed.normalized() if pace > 0.01 else Vector3.ZERO
	var spread := (rest[0] - rest[1]).dot(way) * 0.5 * clampf(pace / 1.2, 0.0, 1.0) * 0.9
	for f in 2:
		# On the move the feet come in from a wide stance: a step ahead starts from under the body.
		home.append(rest[f] + (side if f == front else -side) - way * (spread if f == 0 else -spread))
		_at[f].y = body.origin.y
		_from[f].y = body.origin.y
	for f in 2:
		if _t[f] < 0.0:
			continue
		_t[f] = minf(_t[f] + dt / secs, 1.0)
		# Down as far ahead of its place as it will be behind it when it is lifted again.
		var goal := home[f] + _speed * secs * (1.0 - _t[f] + 0.5)
		_at[f] = _from[f].lerp(goal, smoothstep(0.0, 1.0, _t[f]))
		if _t[f] >= 1.0:
			_t[f] = -1.0
	if _t[0] < 0.0 and _t[1] < 0.0:
		var off := [home[0].distance_to(_at[0]), home[1].distance_to(_at[1])]
		var next := 1 - _last if pace > GOING else (0 if off[0] > off[1] else 1)
		if pace > GOING:  # the first step is for the foot that is furthest behind
			var behind := [(home[0] - _at[0]).dot(_speed), (home[1] - _at[1]).dot(_speed)]
			if _on < 0.5 or behind[1 - next] > behind[next] + 0.25 * pace:
				next = 0 if behind[0] > behind[1] else 1
		if off[next] > (OFF if pace <= GOING else minf(OFF, pace * secs * 0.35)):
			_t[next] = 0.0
			_from[next] = _at[next]
			_last = next
	var busy := pace > GOING or _t[0] >= 0.0 or _t[1] >= 0.0
	_on = move_toward(_on, 1.0 if fits and busy else 0.0, dt * (12.0 if busy else 6.0))
	_still = 0.0 if busy and fits else _still + dt
	if _on <= 0.0 and _still > 0.15:  # not at once: the first frame has seen no movement yet
		active = false

func _pose(sk: Skeleton3D, to_world: Transform3D, body: Node3D, ankle: Array[float]) -> void:
	var into := to_world.affine_inverse()
	var size := to_world.basis.y.length()
	var up := (into.basis * Vector3.UP).normalized()
	var ahead := (into.basis * body.global_basis.z).normalized()
	var k := smoothstep(0.0, 1.0, _on)
	var goal: Array[Vector3] = []
	var poses: Array[Transform3D] = []
	for b in _bones:
		poses.append(sk.get_bone_global_pose(b))
	var need := 0.0  # how far the hips must come down for the legs to reach
	for f in 2:
		var u := _t[f]
		var lift := LIFT * sin(PI * u) * clampf(_from[f].distance_to(_at[f]) * 2.0 + _speed.length() * 0.4, 0.3, 1.0) if u >= 0.0 else 0.0
		var g := into * (_at[f] + Vector3(0, minf(ankle[f], 0.16) + lift, 0))
		goal.append(poses[f * 3 + 2].origin.lerp(g, k))
		var long := poses[f * 3].origin.distance_to(poses[f * 3 + 1].origin) + poses[f * 3 + 1].origin.distance_to(poses[f * 3 + 2].origin)
		var way := poses[f * 3].origin - goal[f]
		var tall := way.dot(up)
		var flat := (way - up * tall).length()
		var most := long * 0.985
		need = maxf(need, tall - sqrt(maxf(most * most - flat * flat, 0.0)))
	need = minf(need * size, DEEPEST)
	_drop = lerpf(_drop, need, 1.0 - exp(-(30.0 if need > _drop else 10.0) * get_process_delta_time()))
	var down := up * (-_drop / size)
	var hips := sk.get_bone_global_pose(_pelvis)
	sk.set_bone_global_pose(_pelvis, Transform3D(hips.basis, hips.origin + down))
	for f in 2:
		var hip := poses[f * 3].origin + down
		var knee := poses[f * 3 + 1].origin + down
		var foot := poses[f * 3 + 2].origin + down
		var a := hip.distance_to(knee)
		var b := knee.distance_to(foot)
		var to := goal[f] - hip
		var d := clampf(to.length(), absf(a - b) + 0.01 / size, (a + b) * 0.998)
		var n := to.normalized()
		# The knee goes on bending the way it does in the move, turned along with the leg.
		var bend := Quaternion((foot - hip).normalized(), n) * (knee - hip)
		bend -= n * bend.dot(n)
		bend = bend.normalized() * 0.5 + ahead - n * ahead.dot(n)
		bend = (bend - n * bend.dot(n)).normalized()
		var along := (a * a + d * d - b * b) / (2.0 * d)
		var knee2 := hip + n * along + bend * sqrt(maxf(a * a - along * along, 0.0))
		var foot2 := hip + n * d
		var thigh := Basis(Quaternion((knee - hip).normalized(), (knee2 - hip).normalized())) * poses[f * 3].basis
		var calf := Basis(Quaternion((foot - knee).normalized(), (foot2 - knee2).normalized())) * poses[f * 3 + 1].basis
		var sole := poses[f * 3 + 2].basis
		if _t[f] >= 0.0:  # the heel comes up first and goes down first
			var pitch := sin(TAU * minf(_t[f], 1.0)) * 0.38 * clampf(_speed.dot(body.global_basis.z) / 1.2, -0.6, 1.0) * k
			sole = Basis(up.cross(ahead).normalized(), pitch) * sole
		sk.set_bone_global_pose(_bones[f * 3], Transform3D(thigh, hip))
		sk.set_bone_global_pose(_bones[f * 3 + 1], Transform3D(calf, knee2))
		sk.set_bone_global_pose(_bones[f * 3 + 2], Transform3D(sole, foot2))
