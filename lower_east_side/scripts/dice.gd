extends Node3D
## The two dice in front of the stoop: they lie there, go into the shooter's hand, and are thrown
## so that they come to rest showing what was rolled.

const SIZE := 0.05  # large for dice, or nobody would see them from the camera
const TAKE := 0.4  # seconds until they are in the hand...
const LEAVE := 0.68  # ...and leave it...
const REST := 1.1  # ...and lie still
const APART := 0.075  # between their middles at rest: turned any way, they touch up to SIZE * sqrt(2)
const LIE: Array[Vector3] = [Vector3(-0.06, 0, 0.57), Vector3(0.08, 0, 0.48)]
## Which way each face looks on a die that hasn't been turned, 1 to 6; opposite faces make seven.
const FACES: Array[Vector3] = [Vector3.UP, Vector3.RIGHT, Vector3.BACK, Vector3.FORWARD, Vector3.LEFT, Vector3.DOWN]
const PIPS := {1: [Vector2.ZERO], 2: [Vector2(-1, -1), Vector2(1, 1)], 3: [Vector2(-1, -1), Vector2.ZERO, Vector2(1, 1)],
	4: [Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1)],
	5: [Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2.ZERO],
	6: [Vector2(-1, -1), Vector2(-1, 0), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 0), Vector2(1, 1)]}

var dice: Array[MeshInstance3D] = []
var hand := Callable()  # where the shooter's hand is, in the world
var _t := -1.0  # seconds since the throw began, or -1 with the dice at rest
var _was: Array[Transform3D] = []
var _off: Array[Transform3D] = []  # where they left the hand
var _end: Array[Transform3D] = []
var _spin: Array[Vector3] = []
var rng := RandomNumberGenerator.new()
static var _mesh: ArrayMesh

func _ready() -> void:
	rng.randomize()
	var at := _resting([3, 4])
	for i in 2:
		var d := MeshInstance3D.new()
		d.mesh = mesh()
		d.visibility_range_end = 40.0
		add_child(d)
		dice.append(d)
		d.transform = at[i]

## Where the two come to rest showing `pair`: each at its place, or a little further apart where
## chance put them too close.
func _resting(pair: Array) -> Array[Transform3D]:
	var at: Array[Transform3D] = [_lying(0, pair[0]), _lying(1, pair[1])]
	var way := at[1].origin - at[0].origin
	if way.length() < APART:
		if way.length() < 0.001:
			way = LIE[1] - LIE[0]
		var more := way.normalized() * (APART - (at[1].origin - at[0].origin).length()) * 0.5
		at[0].origin -= more
		at[1].origin += more
	return at

## A die lying at its place with `face` up, turned any way round.
func _lying(i: int, face: int) -> Transform3D:
	var up := FACES[face - 1]
	var b := Basis(Quaternion(up, Vector3.UP)) if up != Vector3.DOWN else Basis(Vector3.RIGHT, PI)
	return Transform3D(Basis(Vector3.UP, rng.randf() * TAU) * b, LIE[i] + Vector3(rng.randf_range(-0.05, 0.05), SIZE * 0.5, rng.randf_range(-0.05, 0.05)))

## The face a die shows, 1 to 6.
func shows(i: int) -> int:
	var best := 0
	for f in 6:
		if (dice[i].basis * FACES[f]).y > (dice[i].basis * FACES[best]).y:
			best = f
	return best + 1

func throw(pair: Array, from: Callable) -> void:
	hand = from
	_t = 0.0
	_was = [dice[0].transform, dice[1].transform]
	_end = _resting(pair)
	_off = _was.duplicate()
	_spin = []
	for i in 2:
		_spin.append(Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.4, 0.4), rng.randf_range(-1, 1)).normalized())

func _in_hand(i: int) -> Vector3:
	return to_local(hand.call()) + Vector3(0.02 if i == 0 else -0.02, -0.02, 0.015 if i == 0 else -0.015)

func _process(delta: float) -> void:
	if _t < 0.0:
		return
	_t += delta
	for i in 2:
		var d := dice[i]
		if _t < TAKE:
			if _t > TAKE - 0.08:  # the hand closes on them
				d.position = d.position.lerp(_in_hand(i), 1.0 - exp(-40.0 * delta))
		elif _t < LEAVE:
			d.position = _in_hand(i)
			d.rotate(_spin[i], delta * 9.0)
			_off[i] = d.transform
		else:
			var k := clampf((_t - LEAVE) / (REST - LEAVE), 0.0, 1.0)
			var on := 1.0 - pow(1.0 - k, 1.7)
			var at := _off[i].origin.lerp(_end[i].origin, on)
			# Down in the first third, then two hops, each lower than the last.
			var hop := 0.09 * sin(PI * (k - 0.35) / 0.35) if k > 0.35 and k < 0.7 else (0.03 * sin(PI * (k - 0.7) / 0.3) if k >= 0.7 else 0.0)
			at.y = lerpf(_off[i].origin.y, SIZE * 0.5, minf(pow(k / 0.35, 2.0), 1.0)) + hop
			d.transform = Transform3D(Basis(_spin[i], (1.0 - on) * 11.0) * _end[i].basis, at)
	if _t >= REST:
		_t = -1.0

static func mesh() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var body := BoxMesh.new()
	body.size = Vector3.ONE * SIZE
	var pip := CylinderMesh.new()
	pip.top_radius = SIZE * 0.105
	pip.bottom_radius = pip.top_radius
	pip.height = SIZE * 0.02
	pip.radial_segments = 10
	pip.rings = 0
	var st := SurfaceTool.new()
	st.append_from(body, 0, Transform3D())
	_mesh = st.commit()
	var dots := SurfaceTool.new()
	for f in 6:
		var up := FACES[f]
		var side := up.cross(Vector3(0.0, 0.0, 1.0) if absf(up.z) < 0.5 else Vector3(1.0, 0.0, 0.0)).normalized()
		var b := Basis(side, up, side.cross(up))
		for p: Vector2 in PIPS[f + 1]:
			dots.append_from(pip, 0, Transform3D(b, up * SIZE * 0.5 + (side * p.x + side.cross(up) * p.y) * SIZE * 0.26))
	dots.commit(_mesh)
	for s in [[0, Color(0.95, 0.94, 0.9), 0.35], [1, Color(0.06, 0.05, 0.05), 0.5]]:
		var m := StandardMaterial3D.new()
		m.albedo_color = s[1]
		m.roughness = s[2]
		_mesh.surface_set_material(s[0], m)
	return _mesh
