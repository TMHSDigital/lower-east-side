extends RefCounted
## Every car on the streets: which models there are (assets/cars), their paint, and where their
## lamps, their roof and their driver's seat are. The models are to scale, in meters, standing on
## y 0 with the front toward +Z. make() gives one as a Node3D that remembers its model in the
## meta "car"; without the files it gives null, and the callers show a plain box.

const DIR := "res://assets/cars/"
## `head` and `tail`: [how far from the middle, height, how far along, width, height of the lamp].
## `floor` and `room`: the height of the floor under the driver's feet, and from there to the roof. `seat`: how far along whoever drives has their feet under them. `wheels`: [how far from the middle, their radius, the front axle, the rear axle, half a tire's width].
const MODELS := {
	"sedan80": {"head": [0.56, 0.685, 2.24, 0.33, 0.1], "tail": [0.62, 0.66, -2.27, 0.23, 0.22], "floor": 0.12, "room": 1.16, "seat": 0.35, "wheels": [0.71, 0.298, 1.39, -1.165, 0.1],
		"signals": [[0.38, 0.76, 0.57, 0.64, 2.1, 2.3], [0.5, 0.75, 0.637, 0.685, -2.3, -2.2]]},
	"wagon84": {"head": [0.59, 0.71, 2.08, 0.29, 0.1], "tail": [0.66, 0.71, -2.29, 0.12, 0.27], "floor": 0.12, "room": 1.2, "seat": 0.33, "wheels": [0.73, 0.31, 1.379, -1.209, 0.1],
		"signals": [[0.665, 0.74, 0.655, 0.765, 2.0, 2.15], [0.72, 0.82, 0.41, 0.48, 1.78, 1.97], [0.58, 0.72, 0.775, 0.85, -2.31, -2.2]]},
	"sedan88": {"head": [0.522, 0.67, 2.21, 0.385, 0.12], "tail": [0.48, 0.72, -2.27, 0.59, 0.12], "floor": 0.12, "room": 1.16, "seat": 0.4, "wheels": [0.74, 0.326, 1.301, -1.31, 0.09],
		"signals": [[0.715, 0.8, 0.6, 0.74, 2.0, 2.2], [0.64, 0.8, 0.665, 0.795, -2.28, -2.08]]},
	"sedan86": {"head": [0.59, 0.68, 2.03, 0.21, 0.12], "tail": [0.56, 0.79, -2.11, 0.42, 0.11], "floor": 0.12, "room": 1.18, "seat": 0.4, "wheels": [0.718, 0.3, 1.355, -1.164, 0.09],
		"signals": [[0.715, 0.82, 0.6, 0.77, 1.87, 2.06], [0.6, 0.82, 0.475, 0.525, 1.98, 2.17], [0.54, 0.79, 0.782, 0.85, -2.13, -1.87]]},
	"van92": {"head": [0.66, 1.03, 2.41, 0.31, 0.1], "tail": [0.75, 0.97, -2.42, 0.16, 0.21], "floor": 0.5, "room": 1.4, "seat": 1.36, "wheels": [0.817, 0.357, 1.771, -1.364, 0.11],
		"signals": [[0.655, 0.802, 0.798, 0.871, 2.34, 2.395], [0.9, 0.96, 0.98, 1.05, 2.1, 2.27], [0.67, 0.83, 0.868, 0.93, -2.44, -2.36]]},
	"box95": {"head": [0.69, 0.9, 3.0, 0.41, 0.25], "tail": [0.83, 0.65, -3.06, 0.39, 0.11], "floor": 0.8, "room": 1.4, "seat": 2.06, "wheels": [0.945, 0.405, 1.9, -1.653, 0.26],
		"signals": [[0.88, 1.12, 0.78, 1.03, 2.75, 3.0], [0.88, 1.04, 0.59, 0.71, -3.08, -3.0]]},
	"pickup89": {"head": [0.51, 0.79, 2.25, 0.22, 0.17], "tail": [0.67, 0.78, -2.25, 0.08, 0.24], "floor": 0.4, "room": 1.2, "seat": 0.54, "wheels": [0.653, 0.352, 1.571, -1.1435, 0.12],
		"signals": [[0.62, 0.73, 0.72, 0.88, 2.03, 2.23], [0.62, 0.73, 0.735, 0.785, -2.27, -2.15]]},
}
## The same car in another coat: the model it takes its lamps and its seat from.
const COATS := {"taxi80": "sedan80", "cop80": "sedan80"}
## What drives by and what is left at the curb. One that is there more often is listed more often.
const TRAFFIC: Array[String] = ["taxi80", "taxi80", "taxi80", "sedan80", "sedan88", "sedan88", "wagon84", "sedan86", "van92", "pickup89"]
const PARKED: Array[String] = ["sedan80", "sedan80", "sedan88", "sedan88", "wagon84", "sedan86", "sedan86", "pickup89"]
## Dull paint, as cars of the time wore it.
const PAINTS: Array[Color] = [Color(0.36, 0.07, 0.07), Color(0.16, 0.2, 0.27), Color(0.46, 0.44, 0.38), Color(0.09, 0.09, 0.1),
	Color(0.38, 0.4, 0.42), Color(0.14, 0.23, 0.2), Color(0.3, 0.22, 0.15), Color(0.62, 0.61, 0.57), Color(0.12, 0.17, 0.34), Color(0.33, 0.38, 0.44)]
const OWN_PAINT := {"taxi80": Color(0.86, 0.55, 0.06), "van92": Color(0.66, 0.65, 0.61), "box95": Color(0.68, 0.67, 0.63)}

## Number plates: three of these letters and four digits. No vowels, so they never spell a word.
## Vans and trucks belong to companies, by their number: the one in car_decals.webp or one of car_decals_2.webp,
## whose lettering is this far off, in shares of the picture (across, down).
const COMPANIES := {"van92": [Vector2(0, 0), Vector2(0.5, 0), Vector2(0, 0.175), Vector2(0.5, 0.175)], "box95": [Vector2(0, 0.35), Vector2(0, 0.6625)]}
const CELLS := {"van92": Vector2(0.5, 0.09375), "box95": Vector2(0, 0.375)}  # where car_decals.webp has it
const LETTERED := ["van92", "box95"]
const LETTERS := "BCDFGHJKLMNPRSTVWXYZ"
const PLATES := 8000 * 10000

static var _mats := {}
static var _plates := 0  # how many next_plate() has given out
static var _under: PlaneMesh
static var _lamps := {}  # model -> tail_lamps()
static var _signals := {}  # model and side -> signal_lamps()
static var _roofs := {}  # model -> the middle of its roof

## A car of a model from `of`, picked by `roll` and `coat` (whole numbers, random unless given).
static func pick(of: Array[String], roll := randi(), coat := randi()) -> Node3D:
	return make(of[roll % of.size()], PAINTS[coat % PAINTS.size()])

## A number no other car got from here: a step through all of them so long that neighbours have
## nothing in common. It draws no random number, so the run's seed places everything as before.
static func next_plate() -> int:
	_plates += 1
	return posmod(_plates * 48271693, PLATES)  # the two have no divisor in common

## The number of a car that always stands in the same place.
static func plate_at(p: Vector2) -> int:
	return posmod(hash(Vector2i((p * 4.0).round())), PLATES)

## Gives a car this number: a value of its own to the one material (shaders/car_trim.gdshader).
static func set_plate(car: Node3D, number: int) -> void:
	car.set_meta("plate", number)
	for mi in _meshes(car):
		mi.set_instance_shader_parameter("plate", number)

static func plate_of(car: Node) -> int:
	return car.get_meta("plate", 0) if car else 0

## What it says on it.
static func plate_text(number: int) -> String:
	var l := number / 10000
	return "%s%s%s %04d" % [LETTERS[l / 400 % 20], LETTERS[l / 20 % 20], LETTERS[l % 20], number % 10000]

## A car of this model; one with a coat of its own takes no notice of `paint`, and one without a
## number gets the next.
static func make(id: String, paint := PAINTS[0], plate := -1) -> Node3D:
	var path := DIR + id + ".glb"
	if not ResourceLoader.exists(path):
		return null
	var holder := Node3D.new()
	holder.set_meta("car", id)
	holder.add_child((load(path) as PackedScene).instantiate())
	for mi in _meshes(holder):
		for i in mi.mesh.get_surface_count():
			var part := mi.mesh.surface_get_material(i).resource_name
			mi.set_surface_override_material(i, _paint(OWN_PAINT.get(id, paint), id == "cop80") if part == "car_paint" else _part(part))
	set_plate(holder, plate if plate >= 0 else next_plate())
	if id in LETTERED and plate_of(holder) % (COMPANIES[id].size() + 1) > 0:
		_letter(holder, id, plate_of(holder) % (COMPANIES[id].size() + 1) - 1)
	var about: Dictionary = MODELS[COATS.get(id, id)]
	var under := MeshInstance3D.new()
	under.name = "Under"
	under.mesh = _under_mesh()
	under.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	under.visibility_range_end = 90.0
	under.scale = Vector3(2.45, 1.0, about.head[2] - about.tail[2] + 0.75)
	under.position = Vector3(0, 0.03, (about.head[2] + about.tail[2]) * 0.5)
	holder.add_child(under)
	return holder

## The dark under a car, where no light of the sky gets: without it, it floats on a gray day.
static func _under_mesh() -> Mesh:
	if _under == null:
		var m := ShaderMaterial.new()
		m.shader = Shader.new()
		m.shader.code = """shader_type spatial;
render_mode unshaded, blend_mul, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
void fragment() {
	vec2 q = max(abs(UV - 0.5) * 2.0 - vec2(0.62, 0.80), 0.0) / vec2(0.38, 0.20);
	ALBEDO = vec3(mix(0.16, 1.0, smoothstep(0.0, 1.0, length(q))));
}
"""
		_under = PlaneMesh.new()
		_under.size = Vector2.ONE
		_under.material = m
	return _under

## Gives a van or a truck to another company than the first.
static func _letter(car: Node3D, id: String, which: int) -> void:
	var key := "%s of company %d" % [id, which]
	if not _mats.has(key):
		var m: StandardMaterial3D = _part("car_decal_2").duplicate()
		m.uv1_scale = Vector3(1.0, 0.8, 1.0)  # that picture is a quarter taller
		m.uv1_offset = Vector3(COMPANIES[id][which].x - CELLS[id].x, COMPANIES[id][which].y - CELLS[id].y * 0.8, 0)
		_mats[key] = m
	for mi in _meshes(car):
		for i in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_material(i).resource_name == "car_decal":
				mi.set_surface_override_material(i, _mats[key])

## Paints a car over.
static func repaint(car: Node3D, paint: Color, stripe := Color.TRANSPARENT) -> void:
	for mi in _meshes(car):
		for i in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_material(i).resource_name == "car_paint":
				mi.set_surface_override_material(i, _paint(paint, false) if stripe.a == 0.0 else _striped(paint, stripe))

static func _striped(paint: Color, stripe: Color) -> ShaderMaterial:
	var m: ShaderMaterial = _paint(paint, false).duplicate()
	m.set_shader_parameter("striped", true)
	m.set_shader_parameter("stripe", stripe)
	return m

## Washes a car: the street's dirt comes off its paint, until it is painted or made anew.
static func wash(car: Node3D) -> void:
	for mi in _meshes(car):
		for i in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_material(i).resource_name != "car_paint":
				continue
			var m := mi.get_active_material(i) as ShaderMaterial
			var dirt = m.get_shader_parameter("dirt") if m else 0.0
			if dirt != null and dirt < 0.1:
				continue  # clean already
			var key := "clean%d" % m.get_instance_id()
			if not _mats.has(key):
				var c := m.duplicate() as ShaderMaterial
				c.set_shader_parameter("dirt", 0.04)
				_mats[key] = c
			mi.set_surface_override_material(i, _mats[key])

## What MODELS says of a car made here (or of the first one, for a plain box).
static func about(car: Node) -> Dictionary:
	var id: String = car.get_meta("car", "sedan80") if car else "sedan80"
	return MODELS[COATS.get(id, id)]

## The glass of a car's own tail lamps, as a mesh in its own space, to be lit when it brakes; null
## for a plain box. One for each model.
static func tail_lamps(car: Node3D) -> ArrayMesh:
	var id: String = car.get_meta("car", "") if car else ""
	if id == "":
		return null
	if not _lamps.has(id):
		var at: Array = about(car).tail
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var any := false
		for mi in _meshes(car):
			var to := Transform3D()
			var n: Node = mi
			while n != car and n is Node3D:
				to = (n as Node3D).transform * to
				n = n.get_parent()
			for i in mi.mesh.get_surface_count():
				if mi.mesh.surface_get_material(i).resource_name != "car_trim":
					continue
				var a: Array = mi.mesh.surface_get_arrays(i)
				var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
				var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
				for k in range(0, idx.size(), 3):
					var on := true  # all of it within the lamp, or it is trim beside it
					for j in 3:
						var p := to * v[idx[k + j]]
						on = on and absf(absf(p.x) - at[0]) < at[3] * 0.5 + 0.12 and absf(p.y - at[1]) < at[4] * 0.5 + 0.08 and p.z < at[2] + 0.35
					if not on:
						continue
					any = true
					for j in 3:
						st.set_normal(to.basis * a[Mesh.ARRAY_NORMAL][idx[k + j]])
						st.set_uv(a[Mesh.ARRAY_TEX_UV][idx[k + j]])
						st.add_vertex(to * v[idx[k + j]])
		_lamps[id] = st.commit() if any else null
		if any:
			_lamps[id].surface_set_material(0, _brake_lamp())
	return _lamps[id]

## The glass of a car's own turn signals on one side (1 its left, +X, or -1 its right), front and
## rear in one mesh in its own space, to be lit amber; null for a plain box. MODELS says where they
## are, as [x from, x to, y from, y to, z from, z to] for the left: the amber part of its lamps where
## it has one, or else the outer end of the lamp. One for each model and side.
static func signal_lamps(car: Node3D, side: int) -> ArrayMesh:
	var id: String = car.get_meta("car", "") if car else ""
	if id == "":
		return null
	id = COATS.get(id, id)
	if not _signals.has("%s %d" % [id, side]):
		_cut_signals(car, id)
	return _signals["%s %d" % [id, side]]

## Cuts out both sides' glass in one go. A model has thousands of triangles and a car comes into
## the street in the middle of play, so all but the few at the lamps are passed over quickly.
static func _cut_signals(car: Node3D, id: String) -> void:
	var boxes: Array = about(car).signals
	var near: Array[AABB] = []  # each box on the left, then on the right
	for side in [1, -1]:
		for b: Array in boxes:
			near.append(AABB(Vector3(b[0] if side == 1 else -b[1], b[2], b[4]), Vector3(b[1] - b[0], b[3] - b[2], b[5] - b[4])))
	var all := near[0]
	for b in near:
		all = all.merge(b)
	var st := [SurfaceTool.new(), SurfaceTool.new()]
	var any := [false, false]
	for s in st:
		s.begin(Mesh.PRIMITIVE_TRIANGLES)
	for mi in _meshes(car):
		var to := Transform3D()
		var n: Node = mi
		while n != car and n is Node3D:
			to = (n as Node3D).transform * to
			n = n.get_parent()
		for i in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_material(i).resource_name != "car_trim":
				continue
			var a: Array = mi.mesh.surface_get_arrays(i)
			var v: PackedVector3Array = to * (a[Mesh.ARRAY_VERTEX] as PackedVector3Array)
			var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			var uvs: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
			for k in range(0, idx.size(), 3):
				var its := AABB(v[idx[k]], Vector3.ZERO).expand(v[idx[k + 1]]).expand(v[idx[k + 2]]).grow(0.001)
				if not its.intersects(all):
					continue
				for b in near.size():
					if not its.intersects(near[b]):
						continue
					var tri := []
					for j in 3:
						tri.append([v[idx[k + j]], to.basis * normals[idx[k + j]], uvs[idx[k + j]]])
					var right := b / boxes.size()
					var cut := _within(tri, boxes[b % boxes.size()], 1 if right == 0 else -1)
					for j in range(1, cut.size() - 1):
						any[right] = true
						for c in [cut[0], cut[j], cut[j + 1]]:
							st[right].set_normal(c[1])
							st[right].set_uv(c[2])
							st[right].add_vertex(c[0])
	for right in 2:
		var mesh: ArrayMesh = st[right].commit() if any[right] else null
		if mesh:
			mesh.surface_set_material(0, _signal_lamp())
		_signals["%s %d" % [id, 1 if right == 0 else -1]] = mesh

## What of a polygon of [place, normal, uv] lies in a box of MODELS.signals, on that side of the car.
static func _within(poly: Array, box: Array, side: int) -> Array:
	for k in 6:
		var axis := k / 2
		var less := k % 2 == 1  # the box's far end: what is under it stays
		var out := []
		for i in poly.size():
			var a: Array = poly[i]
			var b: Array = poly[(i + 1) % poly.size()]
			var da: float = a[0][axis] * (side if axis == 0 else 1) - box[k]
			var db: float = b[0][axis] * (side if axis == 0 else 1) - box[k]
			if less:
				da = -da
				db = -db
			if da >= 0.0:
				out.append(a)
			if (da >= 0.0) != (db >= 0.0):
				var t := da / (da - db)
				out.append([a[0].lerp(b[0], t), a[1].lerp(b[1], t), a[2].lerp(b[2], t)])
		poly = out
		if poly.size() < 3:
			return []
	return poly

## The signals shine harder after dark (`lit`, 0 to 1), or the head and tail lights beside them drown them.
static func signal_power(lit: float) -> void:
	_signal_lamp().set_shader_parameter("night", lit)

static func _signal_lamp() -> ShaderMaterial:
	if not _mats.has("signal lamp"):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/signal_lamp.gdshader")
		m.set_shader_parameter("trim_tex", load(DIR + "car_trim.webp"))
		_mats["signal lamp"] = m
	return _mats["signal lamp"]

static func _brake_lamp() -> ShaderMaterial:
	if not _mats.has("brake lamp"):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/brake_lamp.gdshader")
		m.set_shader_parameter("trim_tex", load(DIR + "car_trim.webp"))
		_mats["brake lamp"] = m
	return _mats["brake lamp"]

## The middle of its roof, in its own space.
static func roof(car: Node3D) -> Vector3:
	var id: String = car.get_meta("car", "")
	if not _roofs.has(id):
		var top := Vector3.ZERO
		for mi in _meshes(car):
			for i in mi.mesh.get_surface_count():
				if mi.mesh.surface_get_material(i).resource_name == "car_paint":
					top = _top(mi.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX])
		_roofs[id] = top
	return _roofs[id]

static func _top(verts: PackedVector3Array) -> Vector3:
	var high := 0.0
	for v in verts:
		high = maxf(high, v.y)
	var from := INF
	var to := -INF
	for v in verts:
		if v.y > high - 0.05:
			from = minf(from, v.z)
			to = maxf(to, v.z)
	return Vector3(0, high, (from + to) * 0.5)

static func _meshes(car: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	out.assign(car.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.mesh is ArrayMesh and m.mesh.surface_get_material(0) != null))
	return out

static func _paint(c: Color, patrol: bool) -> ShaderMaterial:
	var key := "patrol" if patrol else c.to_html()
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/car_paint.gdshader")
		m.set_shader_parameter("color", c)
		m.set_shader_parameter("patrol", patrol)
		if patrol:
			m.set_shader_parameter("dirt", 0.35)
		_mats[key] = m
	return _mats[key]

static func _part(part: String) -> Material:
	if _mats.has(part):
		return _mats[part]
	if part == "car_trim":
		var trim := ShaderMaterial.new()
		trim.shader = load("res://shaders/car_trim.gdshader")
		trim.set_shader_parameter("trim_tex", load(DIR + "car_trim.webp"))
		trim.set_shader_parameter("letters_tex", load(DIR + "car_plates.webp"))
		_mats[part] = trim
		return trim
	var m := StandardMaterial3D.new()
	match part:
		"car_glass":  # dark, with the seats and whoever drives just showing
			m.albedo_color = Color(0.02, 0.026, 0.028, 0.74)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.08
		"car_decal", "car_decal_2":  # the lettering
			m.albedo_texture = load(DIR + ("car_decals.webp" if part == "car_decal" else "car_decals_2.webp"))
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.5
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats[part] = m
	return m
