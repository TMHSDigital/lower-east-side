extends RefCounted
## What hangs on a shop front and in its window (catalog/shop_looks.gd), and the doors of the houses:
## one mesh for each front, out of one picture for all of them, so it costs a draw call or two, no more
## than the plain lettering of signs.gd. +Z faces the street, and the front's middle is at 0.

const Sheet := preload("res://scripts/catalog/sign_sheet.gd")
const PICTURE := "res://assets/street/shop_signs.webp"
const RANGE := 130.0  # meters: seen as far as the painted boards of the walls are told apart
const BAND := 2.805  # meters up to the middle of a sign
const AWNING_TOP := Vector2(3.12, 0.03)  # height and distance from the wall
const AWNING_EDGE := Vector2(2.40, 0.95)
const VALANCE := 0.24  # meters that hang down from it
const PAPER := 0.012  # meters a poster is before the glass

static var _mats := {}
static var _meshes := {}  # sign or house -> its mesh: a front that comes back needs no new one

## A front with a `look`, or a house's door.
static func make(d: Dictionary) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var key: String = d.house.door if d.has("house") else str(d.look.at)
	if not _meshes.has(key):
		_meshes[key] = _house(d.house) if d.has("house") else _front(d.look)
	mi.mesh = _meshes[key]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(d.xz.x, 0, d.xz.y)
	mi.rotation.y = atan2(d.n.x, d.n.y)
	if d.has("look"):
		mi.add_to_group("shop_front")
	if d.has("look") and d.look.how in ["board", "lit", "cloth", "awning"]:  # titles keep off its lettering (ui/titles.gd)
		var low := AWNING_EDGE.x - VALANCE if d.look.how == "awning" else BAND - 0.33
		mi.set_meta("board", Rect2(-2.81, low, 5.62, AWNING_TOP.x - low))
		mi.add_to_group("shop_board")
	return mi

## The two materials: signs and paper, and what has holes in it or dissolves before the camera.
static func materials() -> Array:
	return [_mat("shop_sign"), _mat("shop_sign_cut")]

static func _mat(shader: String) -> ShaderMaterial:
	if not _mats.has(shader):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/%s.gdshader" % shader)
		if ResourceLoader.exists(PICTURE):
			m.set_shader_parameter("picture", load(PICTURE))
		_mats[shader] = m
	return _mats[shader]

static func _front(look: Dictionary) -> ArrayMesh:
	var solid := SurfaceTool.new()
	var cut := SurfaceTool.new()
	solid.begin(Mesh.PRIMITIVE_TRIANGLES)
	cut.begin(Mesh.PRIMITIVE_TRIANGLES)
	var holes := false
	match look.how:
		"board":
			_box(solid, look.sign, Vector2(0, BAND), 0.05, 0.0)
		"lit":
			_box(solid, look.sign, Vector2(0, BAND), 0.17, 1.0)
		"cloth":
			_flat(solid, look.sign, Vector2(0, BAND), 0.03, 0.6)
		"awning":
			_awning(cut, look.sign)
			holes = true
		"paint":
			_flat(cut, look.sign, look.at_sign, 0.004, 0.0)
			holes = true
	var i := 0
	for p in look.up:
		var torn: bool = p[0] == "drummer"
		_flat(cut if torn else solid, p[0], Vector2(p[1], p[2]), PAPER + 0.002 * (i % 3), p[3])
		holes = holes or torn
		i += 1
	return _done(solid, cut, look.how in ["board", "lit", "cloth"] or not look.up.is_empty(), holes)

static func _house(h: Dictionary) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var size: Array = Sheet.AT[h.door]
	_box(st, h.door, Vector2(h.x, size[5] * 0.5), 0.07, 0.0)
	return _done(st, null, true, false)

static func _done(solid: SurfaceTool, cut: SurfaceTool, has_solid: bool, has_cut: bool) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if has_solid:
		solid.commit(mesh)
		mesh.surface_set_material(0, _mat("shop_sign"))
	if has_cut:
		cut.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _mat("shop_sign_cut"))
	return mesh

## Where a picture is in the sheet, 0 to 1.
static func uv(picture: String) -> Rect2:
	var a: Array = Sheet.AT[picture]
	return Rect2(Vector2(a[0], a[1]) / Sheet.SIZE, Vector2(a[2], a[3]) / Sheet.SIZE)

## Four corners, from the lower left one round against the clock as seen from before it.
static func _quad(st: SurfaceTool, p: Array, r: Rect2, color: Color) -> void:
	st.set_normal((p[1] - p[0]).cross(p[3] - p[0]).normalized())
	st.set_color(color)
	for k in [0, 2, 1, 0, 3, 2]:
		st.set_uv(r.position + r.size * [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)][k])
		st.add_vertex(p[k])

static func _flat(st: SurfaceTool, picture: String, mid: Vector2, z: float, askew: float) -> void:
	var a: Array = Sheet.AT[picture]
	var size := Vector2(a[4], a[5]) * 0.5
	var x := Vector3(cos(deg_to_rad(askew)), sin(deg_to_rad(askew)), 0) * size.x
	var y := Vector3(-sin(deg_to_rad(askew)), cos(deg_to_rad(askew)), 0) * size.y
	var m := Vector3(mid.x, mid.y, z)
	_quad(st, [m - x - y, m + x - y, m + x + y, m - x + y], uv(picture), Color(0, 0, 0))

## A board `deep` meters thick; its sides have the color of its rim. `lit`: it glows at night.
static func _box(st: SurfaceTool, picture: String, mid: Vector2, deep: float, lit: float) -> void:
	var a: Array = Sheet.AT[picture]
	var x: float = a[4] * 0.5
	var y: float = a[5] * 0.5
	var c := func(sx: float, sy: float, z: float) -> Vector3: return Vector3(mid.x + sx * x, mid.y + sy * y, z)
	var r := uv(picture)
	_quad(st, [c.call(-1, -1, deep), c.call(1, -1, deep), c.call(1, 1, deep), c.call(-1, 1, deep)], r, Color(lit, 0, 0))
	var rim := Rect2(r.position + Vector2(0.5, 0.5) / Sheet.SIZE, Vector2(0.5, 0.5) / Sheet.SIZE)
	var dark := Color(0, 0, 0)
	_quad(st, [c.call(-1, -1, 0), c.call(-1, -1, deep), c.call(-1, 1, deep), c.call(-1, 1, 0)], rim, dark)
	_quad(st, [c.call(1, -1, deep), c.call(1, -1, 0), c.call(1, 1, 0), c.call(1, 1, deep)], rim, dark)
	_quad(st, [c.call(-1, 1, deep), c.call(1, 1, deep), c.call(1, 1, 0), c.call(-1, 1, 0)], rim, dark)
	_quad(st, [c.call(-1, -1, 0), c.call(1, -1, 0), c.call(1, -1, deep), c.call(-1, -1, deep)], rim, dark)

## Cloth over a frame, with the name on its slope and the goods on the strip that hangs from it.
static func _awning(st: SurfaceTool, picture: String) -> void:
	var w: float = Sheet.AT[picture][4] * 0.5
	var top := Vector3(0, AWNING_TOP.x, AWNING_TOP.y)
	var edge := Vector3(0, AWNING_EDGE.x, AWNING_EDGE.y)
	var low := edge - Vector3(0, VALANCE, 0)
	var x := Vector3(w, 0, 0)
	var dissolves := Color(0, 1, 0)
	_quad(st, [edge - x, edge + x, top + x, top - x], uv(picture), dissolves)
	_quad(st, [low - x, low + x, edge + x, edge - x], uv(picture + "_edge"), dissolves)
	var r := uv(picture)
	var plain := Rect2(r.position + r.size * Vector2(0.17, 0.3), r.size * Vector2(0.01, 0.1))
	var foot := Vector3(0, edge.y, 0.03)
	for s in [-1.0, 1.0]:
		for tri in [[foot, edge, top]]:
			st.set_normal(Vector3(s, 0, 0))
			st.set_color(dissolves)
			for p: Vector3 in tri if s < 0.0 else [tri[0], tri[2], tri[1]]:
				st.set_uv(plain.position)
				st.add_vertex(p + x * s)
