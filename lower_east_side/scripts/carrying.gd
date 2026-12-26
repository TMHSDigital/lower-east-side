extends SkeletonModifier3D
## What the player carries, and how: stolen goods in an old duffel bag, a package run's box in
## a box (assets/carry). Looks only: what is carried is player.gd's `carrying` and the job's
## `package`. It lies over whatever move the figure is in, sees for itself what the player is
## doing, and finds each thing a place for it:
##   bag     in the left hand; on the back by its strap for a fight or with the box in the arms;
##           on the ground beside somebody kneeling or rolling; on the seat next to the driver
##   box     on the left shoulder, a hand on it, where it is seen from behind; under the left arm
##           with a weapon out or in a fight; in front in both hands when it changes hands;
##           ground and seat as above
## What is sold or delivered is held out to whoever gets it, who takes it (taker.gd).
## The right hand is free whenever it has something else to hold.

const Ground := preload("res://scripts/world/ground.gd")
const Cars := preload("res://scripts/cars.gd")
const Crowd := preload("res://scripts/crowd.gd")
const Taker := preload("res://scripts/taker.gd")
const DIR := "res://assets/carry/"

enum Spot { HAND, BACK, SHOULDER, FRONT, ARM, GROUND, SEAT }

const TAKE := 0.42  # seconds to pick something up or to hand it over
const MOVE := 0.26  # and to shift it from one place to another
const SLING := 0.16  # onto the back, before a blow lands
const READY := 4.0  # seconds after a blow or a shot that the hands stay free
const FIST := 0.085  # meters from the wrist to the middle of the hand...
const PALM := 0.022  # ...and from there into the palm
const BAG_LOW := 0.318  # meters from the grips down to the bottom of the bag
const BAG_MID := Vector3(-0.007, -0.2, 0.0)
const BAG_HALF := 0.12  # half as thick as it is
const BOX := Vector3(0.186, 0.12, 0.135)  # half its size
const HANGS := 0.2  # meters from the grips to the middle of its weight
const SWING_MOST := 0.38
const HINGE: Array[Vector3] = [Vector3(0, -0.09, -0.076), Vector3(0, -0.095, 0.076)]  # where the handles are sewn on
const FLOP: Array[float] = [-2.6, -1.6]  # how far each falls over when let go
const FINGERS := ["thumb", "index", "middle", "ring", "pinky"]
const TORSO := ["pelvis", "spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r", "neck_01"]
## Which way each thing lies in the world of whoever has it: +z ahead, +x to their left.
const BAG_ALONG := Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0))
const BAG_BACK := Basis(Vector3(0.7, -0.714, 0), Vector3(0.714, 0.7, 0), Vector3(0, 0, 1))
const BOX_SHOULDER := Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0))
const BOX_ARM := Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))

static var _kept := {}

## One thing carried, and where it is on its way to.
class Thing:
	var node: Node3D
	var on := false
	var spot := Spot.HAND
	var from := Transform3D()  # where it came from: in the figure's space, or in the world if `taken`
	var t := 1.0  # how far it is from there to its spot
	var secs := MOVE
	var taken := false  # picked up just now: a hand goes to it first
	var to: Node3D  # who it is held out to
	var held_out := 0.0  # seconds of that
	var shade: MeshInstance3D  # under it on the ground
	var lies := Transform3D()  # on the ground, in the world

var player: Node3D
var holder: Node3D
var bag := Thing.new()
var box := Thing.new()
var face := Vector3.INF  # what they turn to while they take or give something
var _face_t := 0.0
var _bones := {}
var _rest := {}
var _fist := {"l": {}, "r": {}}
var _arm := {"l": 0.0, "r": 0.0}  # how much each arm does this and not its move
var _closed := 0.0
var _down := 0.0  # how far the bag's handles have fallen over
var _strap: MeshInstance3D  # the bag's, round the body
var _loose: Node3D  # and as it hangs from the bag
var _handles: Array[Node3D] = []
var _front := 0.13  # how far the chest, the back, the sides and the hips reach, from the middle
var _back := -0.13
var _side := 0.165
var _hip := 0.17
var _swing := Vector2.ZERO  # the bag's: along, and away from the leg
var _swing_v := Vector2.ZERO
var _grip := Vector3.INF
var _grip_v := Vector3.ZERO
var _yaw := 0.0
var _out := 0.0  # how far the arms are out with it
var _runs := 0
var _drop_at := Vector3.INF  # where the package goes
var _frame := -1

## Puts one on the player's figure; null for a stand-in without arms.
static func on(who: Node3D, figure: Node3D) -> SkeletonModifier3D:
	var found := figure.find_children("*", "Skeleton3D", true, false)
	if found.is_empty() or (found[0] as Skeleton3D).find_bone("upperarm_l") < 0:
		return null
	var c: SkeletonModifier3D = load("res://scripts/carrying.gd").new()
	c.name = "Carrying"
	c.player = who
	c.holder = figure
	c._setup(found[0])
	found[0].add_child(c)
	return c

# ---------------------------------------------------------------- what others ask

## The goods are in hand from now on. With `at` (in the world) they are picked up there first.
func take_goods(at := Vector3.INF) -> void:
	_take(bag, at, Spot.HAND)

## The goods go to somebody, who comes for them.
func give_goods(to: Node3D) -> void:
	_hand_over(bag, to)

## For whoever takes it (taker.gd): whether it is held out to them, whether the arms are out with
## it by now, and where it is in the world.
func offers(kind: String) -> bool:
	return _named(kind).to != null

func ready_to_give(kind: String) -> bool:
	return _named(kind).t >= 1.0 and _out > 0.85

func where(kind: String) -> Transform3D:
	return _named(kind).node.global_transform.orthonormalized()

func _named(kind: String) -> Thing:
	return bag if kind == "bag" else box

## It is out of the player's hands: the same thing where it was, on its own in the world.
func pass_on(kind: String) -> Node3D:
	var thing := _named(kind)
	var copy := piece(kind)
	player.get_parent().add_child(copy)
	copy.global_transform = where(kind)
	thing.to = null
	thing.on = false
	thing.node.visible = false
	return copy

## Nobody took it in time: it falls to the sidewalk where they are.
func let_fall(kind: String) -> Node3D:
	var thing := _named(kind)
	var from := where(kind)
	var copy := pass_on(kind)
	var on: Vector3 = Vector3(player.velocity.x, 0, player.velocity.z) * 0.3
	var end := Transform3D(Basis(Vector3.UP, from.basis.get_euler().y), from.origin + on)
	end.origin.y = _floor(end.origin) + (BAG_LOW if thing == bag else BOX.y)
	_fall(copy, from, end, Vector3.ZERO)
	return copy

func shown() -> Dictionary:
	return {"bag": bag.on, "box": box.on, "bag_spot": bag.spot, "box_spot": box.spot}

## Whether they are turning to somebody, or to a car, while the hands are busy.
func turning() -> bool:
	return _face_t > 0.0 and face != Vector3.INF

# ---------------------------------------------------------------- the things

static func piece(kind: String) -> Node3D:
	if not _kept.has(kind):
		var path := DIR + kind + ".glb"
		_kept[kind] = load(path) if ResourceLoader.exists(path) else null
		var m := StandardMaterial3D.new()
		m.albedo_texture = Art.res(DIR + kind + ".webp") as Texture2D
		var n := Art.res(DIR + kind + "_n.webp") as Texture2D
		if n:
			m.normal_enabled = true
			m.normal_texture = n
		m.roughness = 0.88
		m.metallic_specular = 0.3
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_kept[kind + "_look"] = m
	var out: Node3D = (_kept[kind] as PackedScene).instantiate() if _kept[kind] else Node3D.new()
	for mi: MeshInstance3D in out.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = _kept[kind + "_look"]
	return out

func _setup(sk: Skeleton3D) -> void:
	for s in ["l", "r"]:
		for b in ["clavicle", "upperarm", "lowerarm", "hand", "middle_01", "index_01", "pinky_01"]:
			_bones["%s_%s" % [b, s]] = sk.find_bone("%s_%s" % [b, s])
	for b in ["pelvis", "spine_02", "spine_03"]:
		_bones[b] = sk.find_bone(b)
	for b in _bones:
		_rest[b] = sk.get_bone_global_rest(_bones[b])
	_learn_fist(sk)
	bag.node = piece("bag")
	box.node = piece("parcel")
	_loose = bag.node.find_child("strap", true, false) as Node3D
	for n in ["handle_l", "handle_r"]:
		var h := bag.node.find_child(n, true, false) as Node3D
		if h:
			_handles.append(h)
	for t in [bag, box]:
		t.node.visible = false
		sk.add_child(t.node)
	_measure(sk)
	_runs = GameState.deliveries

## A hand closed round something, from the first punch.
func _learn_fist(sk: Skeleton3D) -> void:
	var ap := Art.anim_player(holder)
	if ap == null or not ap.has_animation(&"punch_1"):
		return
	var a := ap.get_animation(&"punch_1")
	for i in a.get_track_count():
		var b := String(a.track_get_path(i).get_concatenated_subnames())
		if a.track_get_type(i) == Animation.TYPE_ROTATION_3D and FINGERS.any(func(f): return b.begins_with(f)):
			_fist[b.right(1)][sk.find_bone(b)] = a.rotation_track_interpolate(i, 0.0)

# ---------------------------------------------------------------- the body it lies on

## How far this body reaches in what it wears, and a strap laid round it, from the right shoulder
## to the left hip. Without a mesh to read (headless) the numbers above stay.
func _measure(sk: Skeleton3D) -> void:
	var points := PackedVector3Array()
	var binds: Array[PackedInt32Array] = []
	var shares: Array[PackedFloat32Array] = []
	var skin: Skin = null
	for mi: MeshInstance3D in sk.find_children("*", "MeshInstance3D", true, false):
		var part := String(mi.name).get_slice("_", 0)
		if not part in ["top", "all"] or mi.mesh == null or mi.skin == null:
			continue
		skin = mi.skin
		var core := {}
		for i in skin.get_bind_count():
			var bone := String(skin.get_bind_name(i))
			if bone == "":
				bone = sk.get_bone_name(skin.get_bind_bone(i))
			if bone in TORSO:
				core[i] = true
		for s in mi.mesh.get_surface_count():
			var a := mi.mesh.surface_get_arrays(s)
			if a.is_empty() or a[Mesh.ARRAY_BONES] == null:
				continue
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var b: PackedInt32Array = a[Mesh.ARRAY_BONES]
			var w: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
			var each := b.size() / maxi(v.size(), 1)
			for i in v.size():
				var share := 0.0
				for k in each:
					if core.has(b[i * each + k]):
						share += w[i * each + k]
				if share > 0.6:
					points.append(v[i])
					binds.append(b.slice(i * each, i * each + 4))
					shares.append(w.slice(i * each, i * each + 4))
	if points.size() < 50:
		return
	var hips: float = _rest.pelvis.origin.y
	var chest: float = _rest.upperarm_l.origin.y
	_front = 0.0
	_back = 0.0
	_side = 0.0
	_hip = 0.0
	for p in points:
		var up := (p.y - hips) / (chest - hips)
		if up > 0.1 and up < 0.62 and absf(p.x) < 0.14:
			_front = maxf(_front, p.z)
		if up > 0.25 and up < 0.95 and absf(p.x) < 0.14:
			_back = minf(_back, p.z)
		if up > 0.35 and up < 0.7:
			_side = maxf(_side, p.x)
		if up < 0.15:
			_hip = maxf(_hip, p.x)
	_hip = maxf(_hip, 0.16)
	_lay_strap(sk, skin, points, binds, shares)

func _lay_strap(sk: Skeleton3D, skin: Skin, points: PackedVector3Array, binds: Array[PackedInt32Array], shares: Array[PackedFloat32Array]) -> void:
	var a := Vector3(-0.115, _rest.upperarm_r.origin.y + 0.04, 0)
	var way := (Vector3(0.15, _rest.pelvis.origin.y + 0.09, 0) - a).normalized()
	var wide := Vector3(-way.y, way.x, 0)
	var flat := PackedVector2Array()
	var near: Array[int] = []
	for i in points.size():
		var p := points[i] - a
		if absf(p.dot(wide)) < 0.03:
			flat.append(Vector2(p.dot(way), p.z))
			near.append(i)
	if flat.size() < 8:
		return
	var hull := Geometry2D.convex_hull(flat)  # closed: the last point is the first
	var grown := Geometry2D.offset_polygon(hull.slice(0, -1), 0.007, Geometry2D.JOIN_ROUND)
	if grown.is_empty():
		return
	var ring: PackedVector2Array = grown[0]
	ring.append(ring[0])
	var long := 0.0
	for i in ring.size() - 1:
		long += ring[i].distance_to(ring[i + 1])
	const N := 44
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mid := Vector2.ZERO
	for p in ring:
		mid += p / ring.size()
	var seg := 0
	var gone := 0.0
	for k in N:
		var want := long * k / N
		while seg < ring.size() - 2 and gone + ring[seg].distance_to(ring[seg + 1]) < want:
			gone += ring[seg].distance_to(ring[seg + 1])
			seg += 1
		var p := ring[seg].move_toward(ring[seg + 1], want - gone)
		var best := 0
		for i in flat.size():
			if flat[i].distance_squared_to(p) < flat[best].distance_squared_to(p):
				best = i
		var tan2 := (ring[seg + 1] - ring[seg]).normalized()
		var out := Vector2(tan2.y, -tan2.x)
		if out.dot(p - mid) < 0.0:
			out = -out
		for e in [-1.0, 1.0]:
			st.set_normal((way * out.x + Vector3(0, 0, out.y)).normalized())
			st.set_uv(Vector2(0.5, 0.5))
			st.set_bones(binds[near[best]])
			var w := shares[near[best]]
			st.set_weights(w)
			st.add_vertex(a + way * p.x + Vector3(0, 0, p.y) + wide * 0.02 * e)
	for k in N:
		var n := (k + 1) % N
		for i in [k * 2, k * 2 + 1, n * 2, n * 2, k * 2 + 1, n * 2 + 1]:
			st.add_index(i)
	_strap = MeshInstance3D.new()
	_strap.name = "BagStrap"
	_strap.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.24, 0.235, 0.215)
	m.roughness = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_strap.material_override = m
	_strap.skin = skin
	_strap.visible = false
	sk.add_child(_strap)
	_strap.skeleton = NodePath("..")

# ---------------------------------------------------------------- where things go

func _doing(clip: String) -> bool:
	var ap := Art.anim_player(holder)
	return ap != null and String(ap.assigned_animation).begins_with(clip)

## Whether the left hand is wanted for something else than a bag.
func fighting() -> bool:
	return player.aiming or player.blocking or player._since_swing < READY or player._fire_cool > 0.0 \
		or (player._since_shot < READY and player.gun_in_hand())

func _want(thing: Thing) -> Spot:
	var boarding = player._boarding
	if player.vehicle != null:
		if boarding == null:
			return Spot.SEAT
		# In by the driver's door it goes ahead of them, by the other one it is pulled in after.
		var until: float = boarding.wait + boarding._walk + (0.1 if boarding.side > 0.0 else boarding.TURN + boarding.SIT)
		if boarding.t >= until:
			return Spot.SEAT
	elif boarding != null and thing.spot == Spot.SEAT and not boarding.leap and boarding.t < boarding.total() - boarding.AWAY - boarding.RISE * 0.6:
		return Spot.SEAT
	if player._tumble > 0.0 or player.health.is_down() or _doing("kneel") and not _doing("kneel_up") or _doing("dice_throw"):
		return Spot.GROUND
	if thing.to != null:
		return Spot.FRONT if thing == box else Spot.HAND
	if thing == box:
		var armed: bool = player._in_hand != "" and player._in_hand != "fists"
		return Spot.ARM if armed or fighting() else Spot.SHOULDER
	return Spot.BACK if box.on or fighting() or player.errand != null and player.errand.close(player.global_position) or _reaching() else Spot.HAND

## Down on a knee they keep a hand on the bag beside them.
func _minding() -> bool:
	return bag.on and bag.spot == Spot.GROUND and player._tumble <= 0.0 and not player.health.is_down()

func _reaching() -> bool:
	var arm = holder.get_meta("reach") if holder.has_meta("reach") else null
	return arm != null and arm.active

## Where a spot is, in the skeleton's space.
func _place(thing: Thing, spot: Spot, sk: Skeleton3D, size: float) -> Transform3D:
	var small := 1.0 / size
	match spot:
		Spot.HAND:
			return _in_hand(sk, size)
		Spot.BACK:
			var b := BAG_BACK
			var y: float = lerpf(_rest.pelvis.origin.y, _rest.upperarm_l.origin.y, 0.52)
			var mid := Vector3(0.0, y, _back - (BAG_HALF - 0.012) * small)
			return _with(sk, "spine_03") * Transform3D(b.scaled(Vector3.ONE * small), mid - b * BAG_MID * small)
		Spot.SHOULDER:
			# It keeps nearly level while they lean, over the shoulder it lies on.
			var on := _with(sk, "spine_03")
			var level := (sk.global_transform.affine_inverse().basis * holder.global_basis).orthonormalized()
			var turn := Basis(on.basis.orthonormalized().get_rotation_quaternion().slerp(level.get_rotation_quaternion(), 0.55)) * BOX_SHOULDER
			var top := on * Vector3(_rest.upperarm_l.origin.x + 0.065 * small, _rest.upperarm_l.origin.y + 0.062 * small, -0.005 * small)
			return Transform3D(turn.scaled(Vector3.ONE * small), top + turn.y * BOX.y * small)
		Spot.FRONT:
			var y: float = lerpf(_rest.pelvis.origin.y, _rest.upperarm_l.origin.y, 0.38)
			return _with(sk, "spine_02") * Transform3D(Basis().scaled(Vector3.ONE * small), Vector3(0, y, _front + (BOX.z + 0.004 + 0.17 * _out) * small))
		Spot.ARM:
			var y: float = _rest.upperarm_l.origin.y - (0.12 + BOX.z) * small
			return _with(sk, "spine_03") * Transform3D(BOX_ARM.scaled(Vector3.ONE * small), Vector3(_side + (BOX.y - 0.01) * small, y, (BOX.x + 0.07) * small))  # ahead of the arm
		Spot.GROUND:
			if player._tumble > 0.0:
				thing.lies = _beside(thing)  # it slides along
			return sk.global_transform.affine_inverse() * thing.lies
	return sk.global_transform.affine_inverse() * _seat(thing)

## How a bone has moved from its rest.
func _with(sk: Skeleton3D, bone: String) -> Transform3D:
	return sk.get_bone_global_pose(_bones[bone]) * (_rest[bone] as Transform3D).affine_inverse()

func _floor(at: Vector3) -> float:
	return player.global_position.y + Ground.height_at(Vector2(at.x, at.z))

func _beside(thing: Thing) -> Transform3D:
	var b := holder.global_basis.orthonormalized()
	var at := holder.global_position + b.x * (0.62 if thing == bag else 0.58) + b.z * (-0.12 if thing == bag else 0.36)
	if thing == bag:  # all of it on the sidewalk, or all of it on the street
		for z: float in [-0.12, 0.08, 0.24, 0.4, 0.55]:
			var try := holder.global_position + b.x * 0.56 + b.z * z
			var ends := [_floor(try + b.z * 0.27 + b.x * 0.13), _floor(try + b.z * 0.27 - b.x * 0.13), _floor(try - b.z * 0.27 + b.x * 0.13), _floor(try - b.z * 0.27 - b.x * 0.13)]
			if ends.max() - ends.min() < 0.02 and ends.min() > player.global_position.y - 0.03:
				at = try
				break
	at.y = _floor(at) + (BAG_LOW if thing == bag else BOX.y)
	return Transform3D(b * (BAG_ALONG if thing == bag else Basis(Vector3.UP, 0.35)), at)

func _seat(thing: Thing) -> Transform3D:
	var car: Node3D = player.vehicle if player.vehicle != null else player._boarding.car if player._boarding != null else null
	if car == null or not is_instance_valid(car):
		return holder.global_transform
	var s: Vector3 = car.seat()
	var about: Dictionary = Cars.about(car.model)
	var y: float = about.floor + 0.36
	var at := Vector3(-s.x, y + (BAG_LOW if thing == bag else BOX.y), s.z - 0.3)
	if thing == bag and box.on:
		at.y += BOX.y * 2.0
	return car.seen_transform() * car.body.lean() * Transform3D(Basis() if thing == bag else Basis(Vector3.UP, 0.1), at)

## Hanging from the left hand, swinging a little.
func _in_hand(sk: Skeleton3D, size: float) -> Transform3D:
	var hand := sk.get_bone_global_pose(_bones.hand_l)
	var into := sk.global_transform.affine_inverse()
	var f := _frame_of(hand, "l")
	var grip := hand.origin + (f.x * FIST + f.z * PALM) / size
	var b := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _swing.x) * Basis(Vector3.BACK, _swing.y) * BAG_ALONG
	return Transform3D((into.basis.orthonormalized() * b).scaled(Vector3.ONE / size), grip)

## The fingers' way, the way from the little finger to the index, and out of a left palm.
static func _frame_from(fingers: Vector3, index: Vector3) -> Basis:
	var x := fingers.normalized()
	var y := (index - x * index.dot(x)).normalized()
	return Basis(x, y, x.cross(y))

func _rest_frame(s: String) -> Basis:
	var hand: Transform3D = _rest["hand_" + s]
	return _frame_from(_rest["middle_01_" + s].origin - hand.origin, _rest["index_01_" + s].origin - _rest["pinky_01_" + s].origin)

func _frame_of(hand: Transform3D, s: String) -> Basis:
	return hand.basis.orthonormalized() * (_rest["hand_" + s] as Transform3D).basis.orthonormalized().inverse() * _rest_frame(s)

# ---------------------------------------------------------------- each frame

func _take(thing: Thing, at: Vector3, spot: Spot) -> void:
	thing.on = true
	thing.spot = spot
	thing.t = 1.0
	thing.taken = false
	if at != Vector3.INF and is_inside_tree():
		var b := holder.global_basis.orthonormalized() * (BAG_ALONG if thing == bag else Basis())
		thing.from = Transform3D(b, at)
		thing.t = 0.0
		thing.secs = TAKE
		thing.taken = true
		_turn_to(at)

func _turn_to(at: Vector3) -> void:
	face = at
	_face_t = 0.35

func _hand_over(thing: Thing, to: Node3D) -> void:
	if not thing.on or to == null or not is_inside_tree() or not thing.node.visible:
		return
	if Taker.give(to, self, "bag" if thing == bag else "parcel"):
		thing.to = to
		thing.held_out = 0.0

## Lost with a knockout: it lies beside them until they get up without it.
func _lose(thing: Thing) -> void:
	var end := _beside(thing)
	var from := where("bag" if thing == bag else "parcel")
	var copy := pass_on("bag" if thing == bag else "parcel")
	var stay := Left.new()
	stay.player = player
	copy.add_child(stay)
	_fall(copy, from, end, holder.global_basis.x.normalized() * 0.22)

func _fall(copy: Node3D, from: Transform3D, end: Transform3D, out: Vector3) -> void:
	var low := BAG_LOW if copy.find_child("handle_l", true, false) else BOX.y
	var tw := copy.create_tween()
	tw.tween_method(func(k: float):
		var at := from.interpolate_with(end, k)
		at.origin.y = lerpf(from.origin.y, end.origin.y, k * k)
		at.origin += out * sin(PI * k)
		copy.global_transform = at, 0.0, 1.0, 0.34)
	tw.tween_callback(func(): _shade(copy, low))

## The dark under something that stands on the ground, which the sun's shadow is too coarse for.
static func _shade(on: Node3D, low: float) -> MeshInstance3D:
	var s := Art.contact_shadow()
	var bag_like := low == BAG_LOW
	s.position = Vector3(BAG_MID.x if bag_like else 0.0, 0.012 - low, 0.0)
	s.scale = Vector3(1.0, 1.0, 0.62) if bag_like else Vector3(0.85, 1.0, 0.68)
	on.add_child(s)
	return s

## The job's own person goes with its marker; one just like them stays on to take the package.
func _who_takes_it() -> Node3D:
	var guy := Crowd.person(Crowd.STREET.job)
	if guy == null:
		return null
	player.get_parent().add_child(guy)
	guy.global_position = _drop_at * Vector3(1, 0, 1)
	return guy

func _exit_tree() -> void:
	for thing in [bag, box]:
		thing.to = null

## Something lost: gone when the player gets up, or is taken away.
class Left extends Node:
	var player: Node3D

	func _process(_delta: float) -> void:
		if not is_instance_valid(player) or not player.health.is_down():
			get_parent().queue_free()

func _follow(thing: Thing, there: bool, dt: float) -> void:
	if there and thing.to != null and thing.held_out > 0.05:  # the next one, so soon
		pass_on("bag" if thing == bag else "parcel").queue_free()
	if there and not thing.on:
		thing.on = true
		thing.t = 1.0
		thing.spot = _want(thing)
		if thing.spot == Spot.GROUND:
			thing.lies = _beside(thing)
	elif not there and thing.on:
		if player.health.is_down() and thing.node.visible:
			_lose(thing)
		elif thing.to == null or thing.held_out > 3.0:
			thing.to = null
			thing.on = false
	thing.node.visible = thing.on
	if not thing.on:
		return
	if thing.to != null:
		thing.held_out += dt
	thing.t = minf(thing.t + dt / thing.secs, 1.0)
	var want := _want(thing)
	if want != thing.spot:
		if not (thing.taken and thing.t < 0.4):
			thing.from = thing.node.transform.orthonormalized()
			thing.t = 0.0
			thing.secs = SLING if want == Spot.BACK else MOVE
			thing.taken = false
		thing.spot = want
		if want == Spot.GROUND:
			thing.lies = _beside(thing)

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or player == null or not is_instance_valid(player) or not player.is_inside_tree():
		return
	var dt := get_process_delta_time() if _frame != Engine.get_process_frames() and can_process() else 0.0
	_frame = Engine.get_process_frames()
	dt = minf(dt, 0.1)
	_face_t = maxf(0.0, _face_t - dt)
	var size := sk.global_basis.y.length()
	_watch_package()
	_follow(bag, player.carrying != "", dt)
	_follow(box, GameState.job.get("package", false), dt)
	var taker := box.to if box.to != null else bag.to
	_out = move_toward(_out, 1.0 if taker != null and (box if box.to != null else bag).t >= 0.6 else 0.0, dt / 0.2)
	if taker != null and is_instance_valid(taker):
		face = taker.global_position
		_face_t = 0.1
	if not bag.on and not box.on and _arm.l <= 0.0 and _arm.r <= 0.0 and _closed <= 0.0:
		_grip = Vector3.INF
		if _strap:
			_strap.visible = false
		return
	_arms(sk, size, dt)
	if bag.on:
		_swing_on(sk, size, dt)
	for thing in [bag, box]:
		if thing.on:
			thing.node.transform = _now(thing, sk, size)
			thing.node.visible = not thing.taken or thing.t > 0.36  # not before the hand is there
	_bag_looks(dt)

## The package comes from whoever hands it out, and goes to whoever waits for it.
func _watch_package() -> void:
	var there: bool = GameState.job.get("package", false)
	if there:
		var places: Array = GameState.job.get("places", [])
		if not places.is_empty():
			_drop_at = Vector3(places.back()[0], player.global_position.y, places.back()[1])
	if there and not box.on:
		for n in player._nearby:
			if is_instance_valid(n) and "contact_id" in n:
				var at: Vector3 = n.global_position + (player.global_position - n.global_position).normalized() * 0.4
				_take(box, Vector3(at.x, _floor(at) + 1.0, at.z), Spot.SHOULDER)
				break
	elif not there and box.on and GameState.deliveries > _runs and player.vehicle == null:
		var who := _who_takes_it()
		if who != null:
			_hand_over(box, who)
			if box.to == who:
				(who.get_meta("taker") as Taker).goes_too = true
			else:
				who.queue_free()
	_runs = GameState.deliveries

func _source(thing: Thing, sk: Skeleton3D) -> Transform3D:
	var a := sk.global_transform.affine_inverse() * thing.from if thing.taken else thing.from
	return Transform3D(a.basis.orthonormalized(), a.origin)

## Where a thing is now, on its way or there. Something picked up waits for the hand.
func _now(thing: Thing, sk: Skeleton3D, size: float) -> Transform3D:
	var to := _place(thing, thing.spot, sk, size)
	if thing.t >= 1.0:
		return to
	var k := smoothstep(0.0, 1.0, inverse_lerp(0.4, 1.0, maxf(thing.t, 0.4)) if thing.taken else thing.t)
	var a := _source(thing, sk)
	var out := a.interpolate_with(Transform3D(to.basis.orthonormalized(), to.origin), k)
	if thing == bag and not thing.taken and thing.spot in [Spot.BACK, Spot.HAND]:
		# Round the body, not through it and not far out.
		var way := Vector2(a.origin.x, a.origin.z)
		var end := Vector2(to.origin.x, to.origin.z)
		var flat := Vector2.from_angle(lerp_angle(way.angle(), end.angle(), k)) * (lerpf(way.length(), end.length(), k) + 0.05 * sin(PI * k))
		out.origin.x = flat.x
		out.origin.z = flat.y
	elif thing.spot == Spot.GROUND:
		out.origin += Vector3(0.22, 0.0, 0.0) * sin(PI * k)  # clear of the legs
	return Transform3D(out.basis.orthonormalized().scaled(Vector3.ONE / size), out.origin)

func _bag_looks(dt: float) -> void:
	var on_back := bag.on and bag.spot == Spot.BACK
	_down = move_toward(_down, 1.0 if bag.on and bag.spot != Spot.HAND and not _minding() else 0.0, dt / 0.2)
	for thing in [bag, box]:
		var low: bool = thing.on and thing.spot == Spot.GROUND and thing.t >= 0.8 and player._tumble <= 0.0
		if low and thing.shade == null:
			thing.shade = _shade(thing.node, BAG_LOW if thing == bag else BOX.y)
		if thing.shade:
			thing.shade.visible = low
	if _loose:
		_loose.visible = not on_back
	if _strap:
		_strap.visible = on_back and bag.t > 0.5
	for i in _handles.size():
		var b := Basis(Vector3.RIGHT, FLOP[i] * smoothstep(0.0, 1.0, _down))
		_handles[i].transform = Transform3D(b, HINGE[i] - b * HINGE[i])

## The bag is a weight on a short cord: it lags behind the hand and swings out from the leg.
func _swing_on(sk: Skeleton3D, size: float, dt: float) -> void:
	var hand := sk.get_bone_global_pose(_bones.hand_l)
	var grip := sk.global_transform * (hand.origin + _frame_of(hand, "l").x * FIST / size)
	var turned := holder.global_basis.get_euler().y
	if _grip == Vector3.INF or grip.distance_to(_grip) > 1.5 or dt <= 0.0 or bag.spot != Spot.HAND:
		if dt > 0.0 or _grip == Vector3.INF:
			_grip = grip
			_grip_v = Vector3.ZERO
			_yaw = turned
			_swing = Vector2.ZERO
			_swing_v = Vector2.ZERO
		return
	var v := (grip - _grip) / dt
	var push := ((v - _grip_v) / dt).limit_length(14.0)
	_grip_v = v
	_grip = grip
	_yaw = turned + clampf(angle_difference(turned, lerp_angle(_yaw, turned, 1.0 - exp(-14.0 * dt))), -0.35, 0.35)
	var body := holder.global_basis.orthonormalized()
	var pull := Vector2(push.dot(body.z), push.dot(body.x)) * 0.45
	var left := dt
	while left > 0.0:
		var d := minf(left, 1.0 / 120.0)
		left -= d
		# + is the bottom to the back (x turns y to z, so the other way round), and out from the leg.
		_swing_v += (Vector2(pull.x, -pull.y) / HANGS - _swing * 9.8 / HANGS * 1.3 - _swing_v * 5.5) * d
		_swing += _swing_v * d
		if _swing.y < -0.03:  # the leg is in the way
			_swing.y = -0.03
			_swing_v.y = maxf(0.0, -_swing_v.y * 0.3)
	_swing = _swing.clamp(Vector2(-SWING_MOST, -0.03), Vector2(SWING_MOST, 0.3))

# ---------------------------------------------------------------- the arms

func _arms(sk: Skeleton3D, size: float, dt: float) -> void:
	var in_hand := bag.on and bag.spot == Spot.HAND
	var minding := _minding()
	var slinging := bag.on and bag.spot == Spot.BACK and bag.t < 0.55 and not box.on
	var both := box.on and (box.spot == Spot.FRONT or box.taken and box.t < 0.7)
	var high := box.on and box.spot == Spot.SHOULDER and not both
	var under := box.on and box.spot == Spot.ARM
	_arm.l = move_toward(_arm.l, 1.0 if in_hand or both or high or under or slinging or minding else 0.0, dt / 0.16)
	_arm.r = move_toward(_arm.r, 1.0 if both else 0.0, dt / 0.16)
	_closed = move_toward(_closed, 1.0 if in_hand or minding else 0.0, dt / 0.14)
	if _arm.l <= 0.0 and _arm.r <= 0.0:
		return
	var into := sk.global_transform.affine_inverse()
	var up := (into.basis * Vector3.UP).normalized()
	var ahead := (into.basis * holder.global_basis.z).normalized()
	var left := up.cross(ahead)
	if in_hand:  # the weight pulls that shoulder down
		var c := sk.get_bone_global_pose(_bones.clavicle_l)
		sk.set_bone_global_pose(_bones.clavicle_l, Transform3D(Basis(ahead, -0.075 * _arm.l) * c.basis, c.origin))
	if under:  # and that shoulder keeps still over the box, however they stand
		var c := sk.get_bone_global_pose(_bones.clavicle_l)
		sk.set_bone_global_pose(_bones.clavicle_l, c.interpolate_with(_with(sk, "spine_03") * (_rest.clavicle_l as Transform3D), _arm.l))
	if both or high or under:
		var spot := _now(box, sk, size)
		if box.taken and box.t < 0.4:
			spot = _place(box, box.spot, sk, size).interpolate_with(spot, box.t / 0.4)
		var b := spot.basis.orthonormalized()
		if both:
			for s in ["l", "r"]:
				var o := 1.0 if s == "l" else -1.0
				var palm := (b * Vector3(-0.8 * o, 0.6, 0)).normalized()
				var f := (b * Vector3(-0.22 * o, -0.06, 1.0)).normalized()
				var touch := spot.origin + b * Vector3((BOX.x - 0.012) * o, -BOX.y + 0.022, 0.0) / size
				_bend(sk, s, touch - (f * FIST + palm * PALM) / size, _frame_from(f, (palm * o).cross(f)), left * 0.35 * o - up - ahead * 0.5, _arm[s])
		elif high:
			# From below and outside, the elbow out in front.
			var palm := (b * Vector3(0.15, 0.55, 0.83)).normalized()
			var f := (b * Vector3(0.45, 0.72, -0.5)).normalized()
			f = (f - palm * f.dot(palm)).normalized()
			var touch := spot.origin + b * Vector3(BOX.x * 0.42, -BOX.y * 0.55, -BOX.z - 0.004) / size
			_bend(sk, "l", touch - (f * FIST + palm * PALM) / size, _frame_from(f, palm.cross(f)), ahead * 0.8 + left * 0.5 - up * 0.6, _arm.l)
		else:
			var palm := Vector3(-0.35, 0.93, 0).normalized()
			var f := Vector3(-0.45, -0.1, 0.9).normalized()
			var turn := _with(sk, "spine_03").basis.orthonormalized()
			var touch := spot.origin + turn * Vector3(BOX.y - 0.05, -BOX.z - 0.004, -0.07) / size
			_bend(sk, "l", touch - turn * (f * FIST + palm * PALM) / size, _frame_from(turn * f, turn * palm.cross(f)), turn * Vector3(0.3, -0.3, -1.0), _arm.l)
	elif slinging:
		var at := _now(bag, sk, size).origin
		_bend(sk, "l", at, _frame_from(at - sk.get_bone_global_pose(_bones.upperarm_l).origin, ahead), left - ahead * 0.5, _arm.l)
	elif minding:
		var at := _now(bag, sk, size).origin
		_bend(sk, "l", at + (up * (FIST - 0.01) + left * 0.01) / size, _frame_from(-up + ahead * 0.15, ahead), left * 0.6 - ahead, _arm.l)
	elif in_hand:
		_hang(sk, size, up, ahead, left)
	for s in (["l"] if _closed > 0.0 else []):
		for f in _fist[s]:
			sk.set_bone_pose_rotation(f, sk.get_bone_pose_rotation(f).slerp(_fist[s][f], _closed))

## The arm with the bag: nearly straight, off the leg, and hardly swinging.
func _hang(sk: Skeleton3D, size: float, up: Vector3, ahead: Vector3, left: Vector3) -> void:
	var shoulder := sk.get_bone_global_pose(_bones.upperarm_l).origin
	var long: float = _long("l")
	var clip := sk.get_bone_global_pose(_bones.hand_l).origin - shoulder
	var hips := sk.get_bone_global_pose(_bones.pelvis).origin
	var off := maxf(_hip + (BAG_HALF + 0.03 + PALM) / size - (shoulder - hips).dot(left), 0.05)
	var swing := clampf(clip.dot(ahead) * 0.28, -0.1, 0.1) - 0.01
	var reach := long * 0.975
	var way := left * off + ahead * swing
	way -= up * sqrt(maxf(reach * reach - way.length_squared(), 0.01))
	var to := shoulder + way
	if bag.taken and bag.t < 1.0:  # out to it, and back with it
		var at := _source(bag, sk).origin - way.normalized() * FIST / size
		to = to.lerp(at, smoothstep(0.0, 1.0, bag.t / 0.4) if bag.t < 0.4 else 1.0 - smoothstep(0.0, 1.0, (bag.t - 0.4) / 0.6))
	if _out > 0.0 and bag.to != null and is_instance_valid(bag.to):  # held out to somebody
		var them := (sk.global_transform.affine_inverse() * bag.to.global_position - hips) * (Vector3.ONE - up)
		them = (them.normalized() + ahead * 0.6).normalized()
		to = to.lerp(shoulder + (them * 0.74 + left * 0.1 - up * 0.62).normalized() * reach * 0.97, smoothstep(0.0, 1.0, _out))
	var fingers := (to - shoulder).normalized().lerp(-up, 0.6)
	_bend(sk, "l", to, _frame_from(fingers, ahead), -ahead * 0.9 + left * 0.35, _arm.l)

func _long(s: String) -> float:
	return _rest["upperarm_" + s].origin.distance_to(_rest["lowerarm_" + s].origin) + _rest["lowerarm_" + s].origin.distance_to(_rest["hand_" + s].origin)

## Puts a wrist at `to`, the hand turned like `frame` (_frame_from), the elbow toward `elbow`.
func _bend(sk: Skeleton3D, s: String, to: Vector3, frame: Basis, elbow_way: Vector3, much: float) -> void:
	var k := smoothstep(0.0, 1.0, much)
	if k <= 0.0:
		return
	var bones := [_bones["upperarm_" + s], _bones["lowerarm_" + s], _bones["hand_" + s]]
	var pose: Array[Transform3D] = []
	for b in bones:
		pose.append(sk.get_bone_global_pose(b))
	var shoulder := pose[0].origin
	var a := shoulder.distance_to(pose[1].origin)
	var b := pose[1].origin.distance_to(pose[2].origin)
	var way := (pose[2].origin - shoulder).lerp(to - shoulder, k)
	var d := clampf(way.length(), absf(a - b) + 0.02, (a + b) * 0.99)
	var n := way.normalized()
	var old := pose[1].origin - shoulder
	old -= n * old.dot(n)
	var hint := elbow_way - n * elbow_way.dot(n)
	var bend := old.normalized().lerp(hint.normalized(), k)
	bend = (bend - n * bend.dot(n)).normalized()
	var along := (a * a + d * d - b * b) / (2.0 * d)
	var elbow := shoulder + n * along + bend * sqrt(maxf(a * a - along * along, 0.0))
	var wrist := shoulder + n * d
	var upper := Quaternion((pose[1].origin - shoulder).normalized(), (elbow - shoulder).normalized())
	var lower := Quaternion((pose[2].origin - pose[1].origin).normalized(), (wrist - elbow).normalized())
	var hand := frame * _rest_frame(s).inverse() * (_rest["hand_" + s] as Transform3D).basis.orthonormalized()
	var was := (Basis(lower) * pose[2].basis).orthonormalized()
	sk.set_bone_global_pose(bones[0], Transform3D(Basis(upper) * pose[0].basis, shoulder))
	sk.set_bone_global_pose(bones[1], Transform3D(Basis(lower) * pose[1].basis, elbow))
	sk.set_bone_global_pose(bones[2], Transform3D(was.slerp(hand.orthonormalized(), k), wrist))
