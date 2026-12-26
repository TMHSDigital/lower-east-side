extends SkeletonModifier3D
## Somebody who takes what the player hands over (carrying.gd): the fence, whoever waits for a
## package. They step up, put their hands on it, and have it: a bag in the right hand, a box in
## both. If the player is already past, it falls to the sidewalk and they go and pick it up.
## Looks only: the money and the job are settled before this begins. For the crowd's figures.

const Carrying := preload("res://scripts/carrying.gd")
const Look := preload("res://scripts/look.gd")

enum { COME, TAKE, FETCH, BEND, HAVE }

const NEAR := {"bag": 0.88, "parcel": 1.1}  # meters between the two of them for it to go from hand to hand
const STEP := 2.3  # m/s
const LEASH := 3.0  # meters they step away from their place to meet somebody
const FAR := 7.0  # further than this they leave it lying
const TOO_LONG := 2.0  # seconds the player holds it out
const HAND_ON := 0.24
const DRAW := 0.42  # seconds to bring it to them
const DOWN := 0.5  # to bend down for it, and up again
const FIST := 0.09
const BONES := {"arm": "Bip01 %s UpperArm", "fore": "Bip01 %s Forearm", "hand": "Bip01 %s Hand",
	"thigh": "Bip01 %s Thigh", "calf": "Bip01 %s Calf", "foot": "Bip01 %s Foot"}

var holder: Node3D
var player: Node3D
var giver: SkeletonModifier3D  # the player's carrying.gd while they still have it
var kind := "bag"
var state := HAVE
var thing: Node3D  # once it is theirs, or on the ground
var goes_too := false  # the person goes with it, when nobody looks
var _t := 0.0
var _hands := 0.0  # how far the arms are out to it
var _bent := 0.0
var _from := Transform3D()
var _home := Transform3D()
var _ids := {}
var _fist := {}
var _frame := -1

## `who` takes the `kind` ("bag" or "parcel") that `from` holds out. Null for a stand-in.
static func give(who: Node3D, from: SkeletonModifier3D, what: String) -> SkeletonModifier3D:
	var t: SkeletonModifier3D = who.get_meta("taker") if who.has_meta("taker") else null
	if t == null:
		var found := who.find_children("*", "Skeleton3D", true, false)
		if found.is_empty() or (found[0] as Skeleton3D).find_bone("Bip01 R Hand") < 0:
			return null
		t = load("res://scripts/taker.gd").new()
		t.name = "Taker"
		t.holder = who
		t._home = who.global_transform
		t._learn(found[0])
		found[0].add_child(t)
		who.set_meta("taker", t)
	t._begin(from, what)
	return t

func _learn(sk: Skeleton3D) -> void:
	for s in ["L", "R"]:
		for b in BONES:
			_ids[b + s] = sk.find_bone(BONES[b] % s)
	_ids.hips = sk.find_bone("Bip01 Pelvis")
	_ids.spine = sk.find_bone("Bip01 Spine")
	var ap := Art.anim_player(holder)
	if ap == null or not ap.has_animation(&"punch_1"):
		return
	var a := ap.get_animation(&"punch_1")
	for i in a.get_track_count():
		var b := String(a.track_get_path(i).get_concatenated_subnames())
		if a.track_get_type(i) == Animation.TYPE_ROTATION_3D and b.begins_with("Bip01 R Finger"):
			_fist[sk.find_bone(b)] = a.rotation_track_interpolate(i, 0.0)

func _begin(from: SkeletonModifier3D, what: String) -> void:
	_drop_thing()
	giver = from
	player = from.player
	kind = what
	_to(COME)

func _to(next: int) -> void:
	state = next
	_t = 0.0

func _drop_thing() -> void:
	if is_instance_valid(thing):
		thing.queue_free()
	thing = null

func _exit_tree() -> void:
	_drop_thing()

## Whether the player still holds it out to them.
func _offered() -> bool:
	return is_instance_valid(giver) and giver.is_inside_tree() and giver.offers(kind)

# ---------------------------------------------------------------- what they do

func _process(delta: float) -> void:
	_t += delta
	if not is_instance_valid(player):
		return
	var gap := _flat(player.global_position - holder.global_position)
	match state:
		COME:
			if not _offered():
				_got_or_not()
				return
			_turn(gap, delta)
			var room := holder.global_position.distance_to(_home.origin) < LEASH
			_walk(gap.normalized() * STEP if gap.length() > NEAR[kind] and room else Vector3.ZERO, delta)
			if gap.length() < NEAR[kind] + 0.08 and giver.ready_to_give(kind):
				_to(TAKE)
			elif _t > TOO_LONG or gap.length() > 2.1 and gap.dot(player.velocity) > 1.0:
				_let_fall()
		TAKE:
			if not _offered():
				_got_or_not()
				return
			_turn(gap, delta)
			_walk(Vector3.ZERO, delta)
			if gap.length() > NEAR[kind] + 0.5:
				_let_fall()
			elif _t >= HAND_ON:
				thing = giver.pass_on(kind)
				_mine()
		FETCH:
			if not is_instance_valid(thing):
				_to(HAVE)
				return
			var to := _flat(thing.global_position - holder.global_position)
			if to.length() > FAR:
				_walk(Vector3.ZERO, delta)
				_tidy()
				return
			if _t < 0.45:
				return
			_turn(to, delta)
			var reach := 0.44 if kind == "parcel" else 0.4
			_walk(to.normalized() * 1.5 if to.length() > reach else Vector3.ZERO, delta)
			if to.length() <= reach:
				_to(BEND)
		BEND:
			_walk(Vector3.ZERO, delta)
			if not is_instance_valid(thing):
				_to(HAVE)
			elif _t >= DOWN:
				_mine()
		HAVE:
			if _t > 0.9:
				var back := _flat(_home.origin - holder.global_position)
				if back.length() > 0.08:
					_turn(back if back.length() > 0.5 else holder.global_basis.z, delta)
					_walk(back.normalized() * minf(1.3, back.length() / maxf(delta, 0.001)), delta)
				else:
					_turn(_home.basis.z, delta)
					_walk(Vector3.ZERO, delta)
			if is_instance_valid(thing):
				_tidy()

func _mine() -> void:
	thing.reparent(holder)  # so that it goes faint with them (see_through.gd)
	_from = thing.global_transform.orthonormalized()
	for n in thing.get_children():
		if n.name == "ContactShadow":
			n.queue_free()
	_to(HAVE)

func _let_fall() -> void:
	thing = giver.let_fall(kind)
	_to(FETCH if thing else HAVE)

## The player no longer has it: something else let it go first (a fall, new clothes).
func _got_or_not() -> void:
	_to(HAVE)

## Gone once the player is well away, or not looking a while later.
func _tidy() -> void:
	var cam := get_viewport().get_camera_3d()
	if holder.global_position.distance_to(player.global_position) > 30.0 \
			or _t > 25.0 and cam != null and not cam.is_position_in_frustum(holder.global_position + Vector3.UP):
		_drop_thing()
		if goes_too:
			holder.queue_free()

static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)

func _turn(to: Vector3, delta: float) -> void:
	if to.length() > 0.05:
		holder.global_rotation.y = lerp_angle(holder.global_rotation.y, atan2(to.x, to.z), 1.0 - exp(-9.0 * delta))

func _walk(v: Vector3, delta: float) -> void:
	holder.global_position += v * delta
	Look.move(holder, v.length())

# ---------------------------------------------------------------- how it looks

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or _ids.is_empty() or _ids.values().has(-1):
		return
	var dt := get_process_delta_time() if _frame != Engine.get_process_frames() and can_process() else 0.0
	_frame = Engine.get_process_frames()
	var has := is_instance_valid(thing) and state in [BEND, HAVE]
	var out := has or state == TAKE and _offered()
	_hands = move_toward(_hands, 1.0 if out else 0.0, dt / HAND_ON)
	_bent = move_toward(_bent, 1.0 if state == BEND else 0.0, dt / DOWN)
	if _bent > 0.0:
		_bend_down(sk, smoothstep(0.0, 1.0, _bent))
	if _hands <= 0.0:
		return
	var b := holder.global_basis.orthonormalized()
	var at: Transform3D
	if state == HAVE and has:
		var k := ease(minf(_t / DRAW, 1.0), 0.45)
		at = _from.interpolate_with(_place(sk, b), k)
		thing.global_transform = at
	elif has:
		at = thing.global_transform
	elif _offered():
		at = giver.where(kind)
	else:
		_hands = 0.0
		return
	if kind == "bag":
		_arm(sk, "R", at.origin, -b.z * 0.6 - b.x * 0.4 - Vector3.UP * 0.3)
		for f in _fist:
			sk.set_bone_pose_rotation(f, sk.get_bone_pose_rotation(f).slerp(_fist[f], _hands))
	else:
		# Whichever ends of the box are to their left and right.
		var along := at.basis.x.normalized() * Carrying.BOX.x
		if absf(at.basis.z.normalized().dot(b.x)) > absf(at.basis.x.normalized().dot(b.x)):
			along = at.basis.z.normalized() * Carrying.BOX.z
		if along.dot(b.x) < 0.0:
			along = -along
		var low := Vector3(0, -0.05, 0)
		_arm(sk, "L", at.origin + along + along.normalized() * 0.02 + low, b.x * 0.5 - Vector3.UP)
		_arm(sk, "R", at.origin - along - along.normalized() * 0.02 + low, -b.x * 0.5 - Vector3.UP)

## Where they carry it.
func _place(sk: Skeleton3D, b: Basis) -> Transform3D:
	if kind == "bag":
		var shoulder := _at(sk, "armR")
		var long := shoulder.distance_to(_at(sk, "foreR")) + _at(sk, "foreR").distance_to(_at(sk, "handR"))
		return Transform3D(b * Carrying.BAG_ALONG, shoulder - b.x * 0.12 - Vector3.UP * (long + FIST) * 0.97 + b.z * 0.02)
	return Transform3D(b, holder.global_position + Vector3.UP * (_at(sk, "armR").y - holder.global_position.y) * 0.74 + b.z * (0.16 + Carrying.BOX.z))

func _at(sk: Skeleton3D, bone: String) -> Vector3:
	return sk.global_transform * sk.get_bone_global_pose(_ids[bone]).origin

func _arm(sk: Skeleton3D, s: String, to: Vector3, elbow: Vector3) -> void:
	var shoulder := _at(sk, "arm" + s)
	var way := to - shoulder
	limb(sk, [_ids["arm" + s], _ids["fore" + s], _ids["hand" + s]], shoulder + way.normalized() * maxf(way.length() - FIST, 0.05), elbow, smoothstep(0.0, 1.0, _hands))

## Knees and back bent, the feet where they are.
func _bend_down(sk: Skeleton3D, k: float) -> void:
	var into := sk.global_transform.affine_inverse()
	var b := holder.global_basis.orthonormalized()
	var feet := [_at(sk, "footL"), _at(sk, "footR")]
	var turned := [sk.get_bone_global_pose(_ids.footL).basis, sk.get_bone_global_pose(_ids.footR).basis]
	var hips := sk.get_bone_global_pose(_ids.hips)
	hips.origin += into.basis * ((Vector3.DOWN * 0.34 - b.z * 0.16) * k)
	sk.set_bone_global_pose(_ids.hips, hips)
	var spine := sk.get_bone_global_pose(_ids.spine)
	spine.basis = Basis((into.basis * b.x).normalized(), 1.05 * k) * spine.basis
	sk.set_bone_global_pose(_ids.spine, spine)
	for i in 2:
		var s: String = ["L", "R"][i]
		limb(sk, [_ids["thigh" + s], _ids["calf" + s], _ids["foot" + s]], feet[i], b.z, 1.0)
		var foot := sk.get_bone_global_pose(_ids["foot" + s])
		sk.set_bone_global_pose(_ids["foot" + s], Transform3D(turned[i], foot.origin))

## Three bones so that the last one is at `to` (in the world), the middle one bent toward `mid`.
static func limb(sk: Skeleton3D, bones: Array, to: Vector3, mid: Vector3, k: float) -> void:
	var into := sk.global_transform.affine_inverse()
	var pose: Array[Transform3D] = []
	for b in bones:
		pose.append(sk.get_bone_global_pose(b))
	var root := pose[0].origin
	var a := root.distance_to(pose[1].origin)
	var c := pose[1].origin.distance_to(pose[2].origin)
	var way := (pose[2].origin - root).lerp(into * to - root, k)
	var d := clampf(way.length(), absf(a - c) * 1.02, (a + c) * 0.99)
	var n := way.normalized()
	var old := pose[1].origin - root
	old -= n * old.dot(n)
	var hint := (into.basis * mid).normalized()
	hint -= n * hint.dot(n)
	var side := old.normalized().lerp(hint.normalized(), k)
	side = (side - n * side.dot(n)).normalized()
	var along := (a * a + d * d - c * c) / (2.0 * d)
	var joint := root + n * along + side * sqrt(maxf(a * a - along * along, 0.0))
	var end := root + n * d
	var upper := Quaternion((pose[1].origin - root).normalized(), (joint - root).normalized())
	var lower := Quaternion((pose[2].origin - pose[1].origin).normalized(), (end - joint).normalized())
	sk.set_bone_global_pose(bones[0], Transform3D(Basis(upper) * pose[0].basis, root))
	sk.set_bone_global_pose(bones[1], Transform3D(Basis(lower) * pose[1].basis, joint))
	sk.set_bone_global_pose(bones[2], Transform3D(Basis(lower) * pose[2].basis, end))
