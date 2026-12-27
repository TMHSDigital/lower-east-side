extends RefCounted
## What hangs on a shop front and in its window (catalog/shop_looks.gd), and the doors of the houses:
## one mesh for each front, and one material or two for all of them, so it costs a draw call or two, no
## more than the plain lettering of signs.gd. +Z faces the street, and the front's middle is at 0.
##
## A sign is either a picture of its own (sign_sheet.gd: the first block's, all posters) or a board in
## a color with lettering out of one gray sheet for all names (line_sheet.gd), painted by
## shaders/shop_sign.gdshaderinc. So a name takes 20 KB and not 700, and has any colors.

const Sheet := preload("res://scripts/catalog/sign_sheet.gd")
const Lines := preload("res://scripts/catalog/line_sheet.gd")
const DIR := "res://assets/street/"
const PICTURES := {"picture": DIR + "shop_signs.webp", "lines": DIR + "sign_lines.webp", "wear": DIR + "sign_wear.webp"}
const RANGE := 110.0  # meters: farther off nobody tells the painted boards of the walls from these
const BAND := 2.805  # meters up to the middle of a sign
const SIGN := Vector2(5.62, 0.66)
const RIM := 0.04
const AWNING_TOP := Vector2(3.12, 0.03)  # height and distance from the wall
const AWNING_EDGE := Vector2(2.40, 0.95)
const AWNING_WIDE := 5.4
const VALANCE := 0.24  # meters that hang down from it
const PAPER := 0.012  # meters a poster is before the glass
const HOUSE := Vector2(1.62, 2.98)  # a door with its stone
enum Set { PLAIN, SHADOW, OUTLINE }  # how letters stand out

static var _mats := {}

## The corners of a mesh, as they are put together.
class Corners:
	var at := PackedVector3Array()
	var normal := PackedVector3Array()
	var color := PackedColorArray()
	var uv := PackedVector2Array()
	var spot := PackedFloat32Array()
	var paper := PackedByteArray()
	var ink := PackedByteArray()
	var turns := PackedInt32Array()

	## Four corners, from the lower left one round against the clock as seen from before it.
	func quad(p: Array, uvs: Array, c: Color, where := Vector4.ZERO, ground := Color(0, 0, 0, 0), letters := Color(0, 0, 0, 0)) -> void:
		var n := ((p[1] - p[0]) as Vector3).cross(p[3] - p[0]).normalized()
		var from := at.size()
		for k in 4:
			at.append(p[k])
			normal.append(n)
			color.append(c)
			uv.append(uvs[k])
			spot.append_array([where.x, where.y, where.z, where.w])
			paper.append_array([ground.r8, ground.g8, ground.b8, ground.a8])
			ink.append_array([letters.r8, letters.g8, letters.b8, letters.a8])
		for k in [0, 2, 1, 0, 3, 2]:
			turns.append(from + k)

	func put_in(mesh: ArrayMesh, material: Material) -> void:
		if at.is_empty():
			return
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = at
		a[Mesh.ARRAY_NORMAL] = normal
		a[Mesh.ARRAY_COLOR] = color
		a[Mesh.ARRAY_TEX_UV] = uv
		a[Mesh.ARRAY_CUSTOM0] = spot
		a[Mesh.ARRAY_CUSTOM1] = paper
		a[Mesh.ARRAY_CUSTOM2] = ink
		a[Mesh.ARRAY_INDEX] = turns
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
			| Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT | Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)

## A front with a `look`, or a house's door.
static func make(d: Dictionary) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _house(d.house) if d.has("house") else _front(d)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(d.xz.x, 0, d.xz.y)
	mi.rotation.y = atan2(d.n.x, d.n.y)
	if not d.has("house"):
		mi.add_to_group("shop_front")
		if d.look.how in ["board", "lit", "cloth", "awning"]:  # titles keep off its lettering (ui/titles.gd)
			var low := AWNING_EDGE.x - VALANCE if d.look.how == "awning" else BAND - 0.33
			var ends := _ends(d.look)
			mi.set_meta("board", Rect2(ends.x, low, ends.y - ends.x, AWNING_TOP.x - low))
			mi.add_to_group("shop_board")
	return mi

## The two materials: signs and paper, and what has holes in it or dissolves before the camera.
static func materials() -> Array:
	return [_mat("shop_sign"), _mat("shop_sign_cut")]

static func _mat(shader: String) -> ShaderMaterial:
	if not _mats.has(shader):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/%s.gdshader" % shader)
		for p in PICTURES:
			if ResourceLoader.exists(PICTURES[p]):
				m.set_shader_parameter(p, load(PICTURES[p]))
		m.set_shader_parameter("lines_size", Lines.SIZE)
		m.set_shader_parameter("spread", float(Lines.SPREAD))
		_mats[shader] = m
	return _mats[shader]

static func _front(d: Dictionary) -> ArrayMesh:
	var look: Dictionary = d.look
	var solid := Corners.new()
	var cut := Corners.new()
	if look.has("sign"):  # it has a picture of its own
		match look.how:
			"board":
				_box(solid, look.sign, Vector2(0, BAND), 0.05, 0.0)
			"lit":
				_box(solid, look.sign, Vector2(0, BAND), 0.17, 1.0)
			"cloth":
				_flat(solid, look.sign, Vector2(0, BAND), 0.03, 0.6, 1.0)
			"awning":
				_awning(cut, look.sign)
			"paint":
				_flat(cut, look.sign, look.at_sign, 0.004, 0.0, 0.0)
	else:
		match look.how:
			"board", "lit":
				_board(solid, look)
			"cloth":
				_banner(solid, look)
			"awning":
				_made_awning(cut, look)
			"paint":
				_lettered(cut if d.get("shut", false) else solid, look, d)
	var i := 0
	for p in look.up:
		var torn: bool = p[0] == "drummer"
		_flat(cut if torn else solid, p[0], Vector2(p[1], p[2]), PAPER + 0.002 * (i % 3), p[3], 0.0 if torn else 1.0)
		i += 1
	return _done(solid, cut)

static func _done(solid: Corners, cut: Corners) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	solid.put_in(mesh, _mat("shop_sign"))
	cut.put_in(mesh, _mat("shop_sign_cut"))
	return mesh

# ---------------------------------------------------------------- pictures

## Where a picture is in the sheet, 0 to 1.
static func uv(picture: String) -> Rect2:
	var a: Array = Sheet.AT[picture]
	return Rect2(Vector2(a[0], a[1]) / Sheet.SIZE, Vector2(a[2], a[3]) / Sheet.SIZE)

static func _round(r: Rect2) -> Array:
	return [Vector2(r.position.x, r.end.y), r.end, Vector2(r.end.x, r.position.y), r.position]

## `whole`: 0 if there are holes in it.
static func _flat(to: Corners, picture: String, mid: Vector2, z: float, askew: float, whole: float) -> void:
	var a: Array = Sheet.AT[picture]
	var x: Vector3 = Vector3(cos(deg_to_rad(askew)), sin(deg_to_rad(askew)), 0) * a[4] * 0.5
	var y: Vector3 = Vector3(-sin(deg_to_rad(askew)), cos(deg_to_rad(askew)), 0) * a[5] * 0.5
	var m := Vector3(mid.x, mid.y, z)
	to.quad([m - x - y, m + x - y, m + x + y, m - x + y], _round(uv(picture)), Color(0, 0, 0, whole))

## A board `deep` meters thick; its sides have the color of its rim. `lit`: it glows at night.
static func _box(to: Corners, picture: String, mid: Vector2, deep: float, lit: float) -> void:
	var a: Array = Sheet.AT[picture]
	var r := uv(picture)
	var half := Vector2(a[4], a[5]) * 0.5
	to.quad(_face(mid - half, mid + half, deep), _round(r), Color(lit, 0, 0))
	var rim := r.position + Vector2(0.5, 0.5) / Sheet.SIZE
	for side in _sides(mid - half, mid + half, deep):
		to.quad(side, [rim, rim, rim, rim], Color(0, 0, 0))

static func _face(lo: Vector2, hi: Vector2, z: float) -> Array:
	return [Vector3(lo.x, lo.y, z), Vector3(hi.x, lo.y, z), Vector3(hi.x, hi.y, z), Vector3(lo.x, hi.y, z)]

## The four narrow sides of something `deep` meters thick on the wall.
static func _sides(lo: Vector2, hi: Vector2, deep: float) -> Array:
	var c := func(x: float, y: float, z: float) -> Vector3: return Vector3(x, y, z)
	return [[c.call(lo.x, lo.y, 0), c.call(lo.x, lo.y, deep), c.call(lo.x, hi.y, deep), c.call(lo.x, hi.y, 0)],
		[c.call(hi.x, lo.y, deep), c.call(hi.x, lo.y, 0), c.call(hi.x, hi.y, 0), c.call(hi.x, hi.y, deep)],
		[c.call(lo.x, hi.y, deep), c.call(hi.x, hi.y, deep), c.call(hi.x, hi.y, 0), c.call(lo.x, hi.y, 0)],
		[c.call(lo.x, lo.y, 0), c.call(hi.x, lo.y, 0), c.call(hi.x, lo.y, deep), c.call(lo.x, lo.y, deep)]]

## Cloth over a frame, with the name on its slope and the goods on the strip that hangs from it.
static func _awning(to: Corners, picture: String) -> void:
	var dissolves := Color(0, 1, 0)
	var half: float = Sheet.AT[picture][4] * 0.5
	to.quad(_slope(-half, half, 0.0, 1.0), _round(uv(picture)), dissolves)
	to.quad(_face(Vector2(-half, AWNING_EDGE.x - VALANCE), Vector2(half, AWNING_EDGE.x), AWNING_EDGE.y), _round(uv(picture + "_edge")), dissolves)
	var r := uv(picture)
	var plain := r.position + r.size * Vector2(0.17, 0.3)
	for side in _cheeks(half):
		to.quad(side, [plain, plain, plain, plain], dissolves)

## A piece of an awning's slope: from `lo` to `hi` (0 its edge over the sidewalk, 1 at the wall).
static func _slope(x0: float, x1: float, lo: float, hi: float) -> Array:
	var a := AWNING_EDGE.lerp(AWNING_TOP, lo)
	var b := AWNING_EDGE.lerp(AWNING_TOP, hi)
	return [Vector3(x0, a.x, a.y), Vector3(x1, a.x, a.y), Vector3(x1, b.x, b.y), Vector3(x0, b.x, b.y)]

## The cloth at an awning's two ends: a corner less than four.
static func _cheeks(half: float) -> Array:
	var foot := Vector3(0, AWNING_EDGE.x, AWNING_TOP.y)
	var edge := Vector3(0, AWNING_EDGE.x, AWNING_EDGE.y)
	var top := Vector3(0, AWNING_TOP.x, AWNING_TOP.y)
	var x := Vector3(half, 0, 0)
	return [[foot - x, edge - x, top - x, top - x], [edge + x, foot + x, top + x, top + x]]

# ---------------------------------------------------------------- painted here

## A piece of a board: corners `p` as in Corners.quad, in the color `ground`, worn `old` (0 to 1), with one
## line of lettering (a key of line_sheet.gd, or "") as large as fits in `fill` of its height.
static func _row(to: Corners, p: Array, line: String, ground: Color, letters: Color, set_as := Set.PLAIN, old := 0.0, color := Color(0, 0, 1), fill := 0.7, wide := 0.92) -> void:
	ground.a = old
	if line == "" or not Lines.AT.has(line):
		to.quad(p, [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO], color, Vector4.ZERO, ground)
		return
	letters.a = set_as * 0.5
	var a: Array = Lines.AT[line]
	var size := Vector2(p[0].distance_to(p[1]), p[0].distance_to(p[3]))
	var dots := minf(size.y * fill / (a[3] - 2.0 * Lines.EDGE), size.x * wide / (a[2] - 2.0 * Lines.EDGE))  # meters to a dot
	var mid := Vector2(a[0] + a[2] * 0.5, a[1] + a[3] * 0.5)
	var half := size / dots * 0.5
	to.quad(p, _round(Rect2((mid - half) / Lines.SIZE, half * 2.0 / Lines.SIZE)), color,
		Vector4((a[0] + 0.5) / Lines.SIZE.x, (a[1] + 0.5) / Lines.SIZE.y, (a[0] + a[2] - 0.5) / Lines.SIZE.x, (a[1] + a[3] - 0.5) / Lines.SIZE.y), ground, letters)

## From where to where a sign goes: as wide as the front, or as the piece of it the shop has.
static func _ends(look: Dictionary) -> Vector2:
	var part: Vector2 = look.get("part", Vector2(-3, 3))
	return Vector2(maxf(part.x + 0.1, -SIGN.x * 0.5), minf(part.y - 0.1, SIGN.x * 0.5))

## A painted board, or a box with tubes in it, with the name over what there is to buy.
static func _board(to: Corners, look: Dictionary) -> void:
	var lit: bool = look.how == "lit"
	var deep := 0.17 if lit else 0.05
	var ends := _ends(look)
	var lo := Vector2(ends.x, BAND - SIGN.y * 0.5)
	var hi := Vector2(ends.y, BAND + SIGN.y * 0.5)
	var c: Dictionary = look.colors
	var rim: Color = Color(0.36, 0.35, 0.33) if lit else c.paper.darkened(0.6)
	for side in _sides(lo, hi, deep):
		_row(to, side, "", rim, rim)
	var a := lo + Vector2(RIM, RIM)
	var b := hi - Vector2(RIM, RIM)
	for p in [[lo, Vector2(hi.x, a.y)], [Vector2(lo.x, b.y), hi], [Vector2(lo.x, a.y), Vector2(a.x, b.y)], [Vector2(b.x, a.y), Vector2(hi.x, b.y)]]:
		_row(to, _face(p[0], p[1], deep), "", rim, rim, Set.PLAIN, 0.0 if lit else 0.5)
	var glow := Color(1.0 if lit else 0.0, 0, 1)
	var old := 0.0 if lit else 0.5
	for s in look.get("panel", []):  # [which end, the upper word, the lower one]
		var x0 := a.x if s[0] < 0 else b.x - 0.8
		var mid := (a.y + b.y) * 0.5
		for half in 2:
			_row(to, _face(Vector2(x0, a.y if half else mid), Vector2(x0 + 0.8, mid if half else b.y), deep), "panel " + s[1 + half], c.side, c.on_side, Set.PLAIN, old, glow, 0.72, 0.84)
		if s[0] < 0:
			a.x += 0.8
		else:
			b.x -= 0.8
	var under := a.y + (b.y - a.y) * 0.31
	_row(to, _face(Vector2(a.x, under), b, deep), "big " + look.big, c.paper, c.ink, Set.PLAIN if lit else Set.SHADOW, old, glow, 0.80)
	_row(to, _face(a, Vector2(b.x, under), deep), "sub " + look.sub, c.band, c.on_band, Set.PLAIN, old, glow, 0.66)

## Cloth or paper hung where a sign should be, not quite straight.
static func _banner(to: Corners, look: Dictionary) -> void:
	var tilt: float = look.get("tilt", 0.03)
	var p := _face(Vector2(-2.6, BAND - 0.33), Vector2(2.6, BAND + 0.33), 0.03)
	for k in 4:
		p[k].y += tilt * (-1.0 if k in [0, 3] else 1.0)
	_row(to, p, "big " + look.big, look.colors.paper, look.colors.ink, Set.PLAIN, 0.05, Color(0, 0, 1), 0.68)

static func _made_awning(to: Corners, look: Dictionary) -> void:
	var c: Dictionary = look.colors
	var dissolves := Color(0, 1, 1)
	var half := AWNING_WIDE * 0.5
	var inner := half
	if c.has("stripe"):  # at both ends, and the middle left for the name
		inner = half - 0.9
		for i in 3:
			for s in [-1.0, 1.0]:
				var x0: float = s * (half - 0.3 * i)
				var x1: float = s * (half - 0.3 * (i + 1))
				_row(to, _slope(minf(x0, x1), maxf(x0, x1), 0.0, 1.0), "", c.stripe if i % 2 == 0 else c.paper, c.ink, Set.PLAIN, 0.0, dissolves)
	_row(to, _slope(-inner, inner, 0.94, 1.0), "", c.paper, c.ink, Set.PLAIN, 0.0, dissolves)
	_row(to, _slope(-inner, inner, 0.32, 0.94), "big " + look.big, c.paper, c.ink, Set.PLAIN, 0.0, dissolves, 0.62, 0.86)
	_row(to, _slope(-inner, inner, 0.0, 0.32), "", c.paper, c.ink, Set.PLAIN, 0.0, dissolves)
	_row(to, _face(Vector2(-half, AWNING_EDGE.x - VALANCE), Vector2(half, AWNING_EDGE.x), AWNING_EDGE.y), "sub " + look.sub, c.band, c.on_band, Set.PLAIN, 0.0, dissolves, 0.6)
	for side in _cheeks(half):
		_row(to, side, "", c.paper, c.ink, Set.PLAIN, 0.0, dissolves)

## The name on the gate, or on the glass, where it has a dark ground to be read by with the lamps on behind it.
static func _lettered(to: Corners, look: Dictionary, d: Dictionary) -> void:
	var c: Dictionary = look.colors
	if d.get("shut", false):
		var bare := Color(0, 0, 1, 0)
		_row(to, _face(Vector2(-2.3, 1.35), Vector2(2.0, 2.1), 0.006), "big " + look.big, c.ink, c.ink, Set.OUTLINE, 0.0, bare, 0.72, 0.9)
		_row(to, _face(Vector2(-2.3, 1.05), Vector2(2.0, 1.35), 0.006), "sub " + look.sub, c.ink, c.ink, Set.OUTLINE, 0.0, bare, 0.62, 0.9)
		return
	var x: Vector2 = look.get("span", Vector2(-2.7, 0.6))
	_row(to, _face(Vector2(x.x, 1.86), Vector2(x.y, 2.24), PAPER), "big " + look.big, c.paper, c.ink, Set.PLAIN, 0.1, Color(0, 0, 1), 0.74)
	_row(to, _face(Vector2(x.x, 1.66), Vector2(x.y, 1.86), PAPER), "sub " + look.sub, c.paper, c.ink, Set.PLAIN, 0.1, Color(0, 0, 1), 0.6)

# ---------------------------------------------------------------- houses

## A house's door: its picture, the number on the glass over it, and its name in the stone if it has one.
static func _house(h: Dictionary) -> ArrayMesh:
	var solid := Corners.new()
	var cut := Corners.new()
	_box(solid, h.door, Vector2(h.x, HOUSE.y * 0.5), 0.07, 0.0)
	var bare := Color(0, 0, 1, 0)
	var gold := Color(0.84, 0.67, 0.28)
	var digits := str(h.number)
	var wide := 0.17
	for i in digits.length():
		var x: float = h.x + (i - digits.length() * 0.5) * wide
		_row(cut, _face(Vector2(x, 2.12), Vector2(x + wide, 2.40), 0.075), "digit " + digits[i], gold, gold, Set.PLAIN, 0.0, bare, 0.82, 0.96)
	if h.name != "":
		var cut_in := Color(0.17, 0.15, 0.13) if h.door != "door_gray" else Color(0.88, 0.82, 0.66)  # light on the dark stone
		_row(cut, _face(Vector2(h.x - 0.78, 2.60), Vector2(h.x + 0.78, 2.90), 0.075), "house " + h.name, cut_in, cut_in, Set.PLAIN, 0.0, bare, 0.8, 0.96)
	return _done(solid, cut)
