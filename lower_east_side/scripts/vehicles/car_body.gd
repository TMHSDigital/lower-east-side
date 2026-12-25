extends Node3D
## The body of a car on its springs: it leans out of a turn, dips its nose under the brakes and
## squats when it pulls away, rocks after a knock, and keeps its dents. The wheels stay on the
## road, roll with it and steer. Looks only: drivable_car.gd moves the player's car and tells this
## how, and a car in traffic is watched as it goes; nothing here changes how either drives.
##
## The models (assets/cars) are one piece, so the first car of a kind is taken apart here: the
## triangles within its four wheels (Cars.MODELS says where they are) become wheels of their own.
## All cars of a kind draw the same parts; one that takes a dent gets a body of its own. A car in
## traffic further off than NEAR is drawn in one piece again and stands still on its springs.

const Cars := preload("res://scripts/cars.gd")

const ROLL := 0.0085  # radians of lean for each m/s² sideways...
const PITCH := 0.0042  # ...and of dip or squat for each m/s² along
const ROLL_MOST := 0.12
const PITCH_MOST := 0.075
const SPRING := 95.0  # how hard the springs push back...
const DAMPER := 8.5  # ...and how soon the rocking dies: a big old car, so it takes two swings
const HEIGHT := 0.32  # metres: the height it leans about
const DENTS_FROM := 5.5  # m/s: a knock this hard dents it
const DENT_REACH := 0.95  # metres around a knock that give way
const DENT_DEEP := 0.3  # metres at most, for one knock
const DENTS := 7  # knocks that leave a mark; after that it is dented enough

const NEAR := 48.0  # metres from the camera that a car in traffic is on its springs
const EASE := 3.0  # it turns at a corner in a few steps; its body takes this share of that a second...
const TURN_MOST := 1.4  # ...and never leans for more than this many radians a second
const WHEELBASE := 2.7
const HOP := 0.35  # metres: a car that moves on more than this at once changed lanes at a corner...
const HOP_MOST := 7.0  # ...and more than this, it was put somewhere else
const FOLLOWS := 4.5  # how fast what is seen of it catches up after a corner, a share a second

static var _apart := {}  # model -> {"rest": [surface arrays], "body": Mesh, "wheels": [4 x Mesh]}

var sprung: Node3D  # everything that leans; the lamps and the smoke hang here too
var steer := 0.0  # radians of the front wheels, for show
var _wheels: Array[Node3D] = []  # front left, front right, rear left, rear right
var _radius := 0.3
var _spun := 0.0
var _tilt := Vector2.ZERO  # pitch (nose down) and roll (toward +X), radians
var _tilt_v := Vector2.ZERO
var _heave := 0.0
var _heave_v := 0.0
var _load := Vector2.ZERO  # the accelerations it feels, along and toward +X, smoothed
var _shell: MeshInstance3D  # the mesh that takes dents
var _arrays := []  # its surfaces
var _dents := 0
var _model: Node3D
var _whole: Mesh  # the model in one piece
var _parts := {}  # its kind's, from _apart
var _watched: Node3D  # the car in traffic it belongs to
var _far := false
var _look_in := 0  # physics steps until it looks how far off it is
var _was := Vector3.INF
var _was_yaw := 0.0
var _was_speed := 0.0
var _behind := Vector3.ZERO  # metres, in the world, that what is seen is behind the car after a corner
var _behind_yaw := 0.0  # and radians
var _rest := Transform3D.IDENTITY  # where it is on its car otherwise
var _turning := 0.0  # radians it has turned that its body hasn't leaned for yet

func _init() -> void:
	set_physics_process(false)
	sprung = Node3D.new()
	sprung.name = "Sprung"
	add_child(sprung)

## Takes the car's model in. With `watched`, a car that says its current_speed(), it rides as
## that one goes; nobody has to call ride().
func setup(model: Node3D, watched: Node3D = null) -> void:
	_model = model
	_watched = watched
	_rest = transform
	set_physics_process(watched != null)
	sprung.add_child(model)
	Cars.set_plate(model, Cars.plate_of(model))  # a copy of a car's model keeps its number
	var under := model.get_node_or_null("Under")
	if under:  # the dark under a car lies on the road
		model.remove_child(under)
		add_child(under)
	var id: String = model.get_meta("car", "")
	var about: Dictionary = Cars.about(model)
	if id == "" or not about.has("wheels"):
		return
	var mi := _mesh_of(model)
	if mi == null:
		return
	if not _apart.has(id):
		_apart[id] = _take_apart(mi.mesh, about.wheels)
	_parts = _apart[id]
	var trim := -1
	for i in mi.mesh.get_surface_count():
		if mi.mesh.surface_get_material(i).resource_name == "car_trim":
			trim = i
	var tires := mi.get_surface_override_material(trim)
	_shell = mi
	_whole = _parts.whole
	if model.has_meta("dents"):  # a copy of a dented one
		_arrays = model.get_meta("dents")[0]
		_dents = model.get_meta("dents")[1]
		_wear(_mesh_from(_arrays, _whole))
	else:
		_arrays = _parts.rest
		_wear(_parts.body)
	var w: Array = about.wheels
	_radius = w[1]
	for k in 4:
		var hub := Node3D.new()
		hub.position = _hub(w, k)
		add_child(hub)
		var wheel := MeshInstance3D.new()
		wheel.mesh = _parts.wheels[k]
		wheel.set_surface_override_material(0, tires)
		if watched:  # the dark under it is shadow enough
			wheel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		hub.add_child(wheel)
		_wheels.append(hub)

## Where wheel k is: [from the middle, radius, front axle, rear axle] in Cars.MODELS.
static func _hub(w: Array, k: int) -> Vector3:
	return Vector3(w[0] if k % 2 == 0 else -w[0], w[1], w[2] if k < 2 else w[3])

static func _mesh_of(model: Node3D) -> MeshInstance3D:
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh is ArrayMesh and mi.mesh.surface_get_material(0) != null and mi.mesh.surface_get_material(0).resource_name.begins_with("car_"):
			return mi
	return null

## The mesh as arrays: the body without its wheels, and each wheel about its own hub.
static func _take_apart(mesh: Mesh, w: Array) -> Dictionary:
	var rest := []
	var wheels := []
	for i in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(i)
		if mesh.surface_get_material(i).resource_name != "car_trim":
			rest.append(a)
			continue
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var of := PackedByteArray()  # which wheel a corner is within, 1 to 4, or 0
		of.resize(v.size())
		var r2: float = pow(w[1] + 0.03, 2.0)
		for n in v.size():
			var p := v[n]
			var x: float = absf(p.x) - w[0]
			if x < -0.32 or x > 0.35:
				continue
			for ax in 2:
				var z: float = p.z - w[2 + ax]
				var y: float = p.y - w[1]
				if z * z + y * y < r2:
					of[n] = 1 + ax * 2 + (0 if p.x > 0.0 else 1)
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var keep := PackedInt32Array()
		var own: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
		for n in range(0, idx.size(), 3):
			var k := of[idx[n]]
			if k > 0 and of[idx[n + 1]] == k and of[idx[n + 2]] == k:
				own[k - 1].append_array(idx.slice(n, n + 3))
			else:
				keep.append_array(idx.slice(n, n + 3))
		for k in 4:
			var m := ArrayMesh.new()
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _only(a, own[k], _hub(w, k)))
			wheels.append(m)
		a[Mesh.ARRAY_INDEX] = keep
		rest.append(a)
	return {"rest": rest, "body": _mesh_from(rest, mesh), "wheels": wheels, "whole": mesh}

## A mesh of these surfaces, with the materials of `like`.
static func _mesh_from(arrays: Array, like: Mesh) -> ArrayMesh:
	var m := ArrayMesh.new()
	for i in arrays.size():
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays[i])
		m.surface_set_material(i, like.surface_get_material(i))
	return m

## The part of a surface these corners make, moved so that `mid` is its middle.
static func _only(a: Array, idx: PackedInt32Array, mid: Vector3) -> Array:
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	var at := {}
	var v := PackedVector3Array()
	var nm := PackedVector3Array()
	var uv := PackedVector2Array()
	var ix := PackedInt32Array()
	for i in idx:
		if not at.has(i):
			at[i] = v.size()
			v.append(a[Mesh.ARRAY_VERTEX][i] - mid)
			nm.append(a[Mesh.ARRAY_NORMAL][i])
			uv.append(a[Mesh.ARRAY_TEX_UV][i])
		ix.append(at[i])
	out[Mesh.ARRAY_VERTEX] = v
	out[Mesh.ARRAY_NORMAL] = nm
	out[Mesh.ARRAY_TEX_UV] = uv
	out[Mesh.ARRAY_INDEX] = ix
	return out

## Puts another mesh on, in the same paint.
func _wear(mesh: Mesh) -> void:
	var coats := []
	for i in _shell.get_surface_override_material_count():
		coats.append(_shell.get_surface_override_material(i))
	_shell.mesh = mesh
	for i in coats.size():
		_shell.set_surface_override_material(i, coats[i])

## The model once more, dents and all, for a car that takes this one's place.
func copy_model() -> Node3D:
	if _model == null:
		return null
	var out := _model.duplicate() as Node3D
	var under := get_node_or_null("Under")
	if under:
		out.add_child(under.duplicate())
	if _dents > 0:
		out.set_meta("dents", [_arrays, _dents])
	return out

## As good as new.
func mend() -> void:
	if _dents > 0:
		_dents = 0
		_arrays = _parts.rest
		_wear(_whole if _far else _parts.body)

## Still on its springs, wherever it is now.
func settle() -> void:
	if _behind != Vector3.ZERO or _behind_yaw != 0.0:
		_behind = Vector3.ZERO
		_behind_yaw = 0.0
		transform = _rest
	_tilt = Vector2.ZERO
	_tilt_v = Vector2.ZERO
	_heave = 0.0
	_heave_v = 0.0
	_load = Vector2.ZERO
	_turning = 0.0
	steer = 0.0
	_was = Vector3.INF

## Near the camera or not: in one piece from far off, which nobody sees and costs a fifth.
func _set_far(on: bool) -> void:
	if on == _far:
		return
	_far = on
	settle()
	_process(0.0)
	set_process(not on)
	if _shell and _dents == 0:
		_wear(_whole if on else _parts.body)
		for hub in _wheels:
			hub.visible = not on

## Watches its car: what it feels comes from how its speed and its heading change.
func _physics_process(delta: float) -> void:
	_look_in -= 1
	if _look_in <= 0:
		_look_in = 15
		var cam := get_viewport().get_camera_3d()
		_set_far(cam != null and cam.global_position.distance_to(global_position) > NEAR + (0.0 if _far else 6.0))
	if _far:
		return
	var at := _watched.global_position
	var yaw := _watched.global_rotation.y
	var pace: float = _watched.current_speed()
	if at.distance_squared_to(_was) > HOP_MOST * HOP_MOST:  # put somewhere else
		settle()
	else:
		_catch_up(at - _was, angle_difference(_was_yaw, yaw), pace, delta)
		_turning += angle_difference(_was_yaw, yaw)
		var rate := clampf(_turning * EASE, -TURN_MOST, TURN_MOST)
		_turning -= rate * delta
		var rolls := pace if pace > 0.1 else (at - _was).dot(_watched.global_basis.z) / delta  # backing up
		ride((pace - _was_speed) / delta, rate * pace, rolls, clampf(atan(rate * WHEELBASE / maxf(pace, 2.0)), -0.6, 0.6), delta)
	_was = at
	_was_yaw = yaw
	_was_speed = pace

## A car in traffic goes round a corner in one step, from lane to lane. What is seen of it comes
## after in a curve: it stays where it was, and closes the gap while the car drives on.
func _catch_up(moved: Vector3, turned: float, pace: float, delta: float) -> void:
	if moved.length() > absf(pace) * delta + HOP:
		_behind -= moved
	if _behind != Vector3.ZERO or absf(turned) > 0.001:
		_behind_yaw = wrapf(_behind_yaw - turned, -PI, PI)
	if _behind == Vector3.ZERO and _behind_yaw == 0.0:
		return
	var left := exp(-FOLLOWS * delta)
	_behind *= left
	_behind_yaw *= left
	if _behind.length() < 0.01 and absf(_behind_yaw) < 0.002:
		_behind = Vector3.ZERO
		_behind_yaw = 0.0
	transform = Transform3D(Basis(Vector3.UP, _behind_yaw), _watched.global_basis.inverse() * _behind) * _rest

## One physics step: `along` and `aside` are what the car speeds up by toward its nose and toward
## +X (m/s²), `speed` its speed and `wheel` the angle of the front wheels.
func ride(along: float, aside: float, speed: float, wheel: float, delta: float) -> void:
	_load = _load.lerp(Vector2(clampf(along, -20.0, 20.0), clampf(aside, -16.0, 16.0)), 1.0 - exp(-14.0 * delta))
	var want := Vector2(clampf(-_load.x * PITCH, -PITCH_MOST, PITCH_MOST), clampf(-_load.y * ROLL, -ROLL_MOST, ROLL_MOST))
	_tilt_v += ((want - _tilt) * SPRING - _tilt_v * DAMPER) * delta
	_tilt += _tilt_v * delta
	_heave_v += (-_heave * SPRING * 1.6 - _heave_v * DAMPER) * delta
	_heave = clampf(_heave + _heave_v * delta, -0.09, 0.09)
	steer = lerpf(steer, wheel, 1.0 - exp(-18.0 * delta))
	_spun = fposmod(_spun + speed / _radius * delta, TAU)

## A knock from `way` (car space, toward the car) at `hard` m/s sets it rocking.
func knock(way: Vector3, hard: float) -> void:
	var k := minf(hard, 18.0)
	_tilt_v += Vector2(way.z, way.x) * k * 0.055
	_heave_v += k * 0.03

## Up or down a curb.
func bump(up: float) -> void:
	_heave_v += up

## How far it is over now: pitch (nose down) and roll (toward +X), radians.
func tilt() -> Vector2:
	return _tilt

func _process(_delta: float) -> void:
	sprung.transform = lean()
	for k in _wheels.size():
		_wheels[k].basis = Basis(Vector3.UP, steer if k < 2 else 0.0) * Basis(Vector3.RIGHT, _spun)

## Where the body is on its springs, for whoever sits in it.
func lean() -> Transform3D:
	var b := Basis.from_euler(Vector3(_tilt.x, 0.0, -_tilt.y))
	var about := Vector3(0, HEIGHT, 0)
	return Transform3D(b, about - b * about + Vector3(0, _heave, 0))

## Pushes the body in around `at` (car space) along `way` by how `hard` it was hit (m/s).
## Returns false once it is dented all over.
func dent(at: Vector3, way: Vector3, hard: float) -> bool:
	if _shell == null or _dents >= DENTS:
		return false
	_dents += 1
	_arrays = _arrays.duplicate()  # its kind's until now
	var deep := clampf(hard * 0.021, 0.06, DENT_DEEP)
	for i in _arrays.size():
		var a: Array = _arrays[i].duplicate()
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX].duplicate()
		var nm: PackedVector3Array = a[Mesh.ARRAY_NORMAL].duplicate()
		var hit := false
		for n in v.size():
			var p := v[n]
			var off := p - at
			if absf(off.x) > DENT_REACH or absf(off.z) > DENT_REACH:
				continue
			var d := off.length()
			if d >= DENT_REACH:
				continue
			hit = true
			var k := 1.0 - d / DENT_REACH
			# Crumpled rather than bent: every corner goes in by an amount of its own.
			var own := 0.65 + 0.35 * sin(p.x * 23.0 + p.y * 31.0 + p.z * 19.0)
			v[n] = p + (way * own + Vector3(0, -0.25 * own, 0)) * deep * k * (2.0 - k)
			nm[n] = (nm[n] + off / DENT_REACH * (0.5 * k) + Vector3(sin(p.y * 37.0), cos(p.z * 29.0), sin(p.x * 41.0)) * 0.3 * k).normalized()
		if hit:
			a[Mesh.ARRAY_VERTEX] = v
			a[Mesh.ARRAY_NORMAL] = nm
			_arrays[i] = a
	_wear(_mesh_from(_arrays, _whole))
	for hub in _wheels:
		hub.visible = true
	return true

## Where a car is hit that is thrown `way` (car space): as far out as it reaches against that, or
## where the two `met`. A head-on knock takes the whole width, not the corner the physics names.
static func struck_at(way: Vector3, half: Vector2, met := Vector3.INF) -> Vector3:
	var at := Vector3(clampf(-way.x * 4.0, -1.0, 1.0) * half.x, 0.65, clampf(-way.z * 4.0, -1.0, 1.0) * half.y)
	if met != Vector3.INF:
		at = Vector3(clampf(met.x, -half.x, half.x), 0.65, clampf(met.z, -half.y, half.y))
	if absf(way.z) > 0.8:
		at.x *= 0.3
	return at

func dents() -> int:
	return _dents
