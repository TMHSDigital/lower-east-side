extends RefCounted
## What the regulars (world/regulars.gd) sit on and keep about them, all of it built here: the
## brownstone steps with a door at the top, milk crates, a kitchen chair, a radio, a paper cup,
## the coffee urn by the bodega and a skully board chalked on the ground.
##
## Everything is in meters from a point on a building's wall, on the ground: +z is out toward
## the street, +x along the wall.

const RISE := 0.22  # a step's height
const TREAD := 0.28  # and its depth
const STEPS := 5  # the last one is the landing
const LANDING := 0.45  # how deep that is
const WIDE := 2.5  # between the outsides of the two side walls
const SIDE := 0.22  # how thick those are
const DEEP := LANDING + TREAD * (STEPS - 1)
const CRATE := Vector3(0.36, 0.42, 0.36)
const LAYER := 32  # as world/dressing.gd's: solid to the player and the cars they drive

static var _kept := {}

## Where someone who sits on step `k` (1 is the lowest) has their feet: two steps down, with the
## seat just behind them. The clips' feet are at the figure's own ground.
static func seat(k: int, x: float) -> Vector3:
	return Vector3(x, RISE * (k - 2), front_of(k) - 0.03)

## How far out the front edge of step k is.
static func front_of(k: int) -> float:
	return LANDING + TREAD * (STEPS - k)

static func _stone(color: Color, scale := 0.6) -> StandardMaterial3D:
	var key := "stone %s" % color.to_html()
	if not _kept.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_texture = load("res://assets/tex/concrete_color.jpg")
		m.albedo_color = color
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * scale
		m.roughness = 0.92
		_kept[key] = m
	return _kept[key]

static func _paint(color: Color, rough := 0.7, metal := 0.0) -> StandardMaterial3D:
	var key := "paint %s %.2f %.2f" % [color.to_html(), rough, metal]
	if not _kept.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = rough
		m.metallic = metal
		_kept[key] = m
	return _kept[key]

## Adds a box to a mesh in the making, from corner a to corner b.
static func _box(st: SurfaceTool, a: Vector3, b: Vector3) -> void:
	var box := BoxMesh.new()
	box.size = (b - a).abs()
	st.append_from(box, 0, Transform3D(Basis(), (a + b) * 0.5))

static func _tube(st: SurfaceTool, a: Vector3, b: Vector3, r: float) -> void:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = a.distance_to(b)
	c.radial_segments = 6
	c.rings = 1
	var y := (b - a).normalized()
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	st.append_from(c, 0, Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5))

static func _start() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

## One mesh for each kind, kept for the next.
static func _mesh(key: String, make: Callable) -> Mesh:
	if not _kept.has(key):
		_kept[key] = make.call()
	return _kept[key]

static func _shown(mesh: Mesh, seen := 90.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.visibility_range_end = seen
	return mi

static func _solid(parent: Node3D, size: Vector3, at: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = LAYER
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = at
	body.add_child(cs)
	parent.add_child(body)

# ---------------------------------------------------------------- the steps

static func steps(stone: Color, door: Color) -> Node3D:
	var out := Node3D.new()
	out.name = "Stoop"
	out.add_child(_shown(_mesh("steps", _steps_mesh), 160.0))
	out.get_child(0).material_override = _stone(stone)
	out.add_child(_shown(_mesh("rails", _rails_mesh), 70.0))
	out.get_child(1).material_override = _paint(Color(0.03, 0.03, 0.035), 0.5, 0.4)
	out.add_child(_shown(_mesh("frame", _frame_mesh), 160.0))
	out.get_child(2).material_override = _stone(stone.lightened(0.08))
	out.add_child(_shown(_mesh("door", _door_mesh), 160.0))
	out.get_child(3).material_override = _paint(door, 0.45)
	out.add_child(_shown(_mesh("panes", _panes_mesh), 90.0))
	out.get_child(4).material_override = _paint(Color(0.05, 0.06, 0.07), 0.12, 0.2)
	# One block for all of it, sitters too: nobody walks through a neighbor.
	_solid(out, Vector3(WIDE, 1.9, DEEP), Vector3(0, 0.95, DEEP * 0.5))
	return out

static func _steps_mesh() -> Mesh:
	var st := _start()
	var w := WIDE * 0.5 - SIDE
	for k in range(1, STEPS + 1):
		var f := front_of(k)
		_box(st, Vector3(-w, 0, -0.1), Vector3(w, RISE * k - 0.045, f))
		_box(st, Vector3(-w, RISE * k - 0.045, -0.1), Vector3(w, RISE * k, f + 0.025))  # its nosing
	for s in [-1.0, 1.0]:
		# The side walls go down with the steps, in three blocks, with a cap on each.
		for b in [[LANDING + 0.1, RISE * STEPS + 0.12, -0.1], [LANDING + TREAD * 2.0, RISE * 3.0 + 0.2, LANDING + 0.1], [DEEP + 0.12, RISE + 0.3, LANDING + TREAD * 2.0]]:
			_box(st, Vector3(s * w, 0, b[2]), Vector3(s * (w + SIDE), b[1], b[0]))
			_box(st, Vector3(s * w - 0.02, b[1], b[2] - 0.01), Vector3(s * w + s * SIDE + 0.02, b[1] + 0.06, b[0] + 0.02))
	st.generate_tangents()
	return st.commit()

static func _rails_mesh() -> Mesh:
	var st := _start()
	for s in [-1.0, 1.0]:
		var x: float = s * (WIDE * 0.5 - SIDE * 0.5)
		var top := Vector3(x, RISE * STEPS + 0.85, 0.12)
		var turn := Vector3(x, RISE * STEPS + 0.85, LANDING)
		var foot := Vector3(x, RISE + 1.0, DEEP + 0.02)
		_tube(st, top, turn, 0.022)
		_tube(st, turn, foot, 0.022)
		_tube(st, foot, Vector3(x, RISE + 0.34, DEEP + 0.02), 0.028)
		_tube(st, turn, Vector3(x, RISE * STEPS + 0.12, LANDING), 0.022)
		for i in range(1, 6):
			var p := turn.lerp(foot, i / 6.0)
			var z := p.z
			var base := RISE * STEPS + 0.12 if z < LANDING + 0.1 else (RISE * 3.0 + 0.2 if z < LANDING + TREAD * 2.0 else RISE + 0.3)
			_tube(st, p, Vector3(x, base, z), 0.011)
	return st.commit()

static func _frame_mesh() -> Mesh:
	var st := _start()
	var y := RISE * STEPS
	for s in [-1.0, 1.0]:
		_box(st, Vector3(s * 0.62, y, 0.0), Vector3(s * 0.86, y + 2.35, 0.16))
	_box(st, Vector3(-0.95, y + 2.35, 0.0), Vector3(0.95, y + 2.6, 0.2))
	_box(st, Vector3(-1.05, y + 2.6, 0.0), Vector3(1.05, y + 2.7, 0.34))
	st.generate_tangents()
	return st.commit()

static func _door_mesh() -> Mesh:
	var st := _start()
	var y := RISE * STEPS
	_box(st, Vector3(-0.62, y, 0.0), Vector3(0.62, y + 0.55, 0.07))
	_box(st, Vector3(-0.62, y + 1.95, 0.0), Vector3(0.62, y + 2.05, 0.07))
	_box(st, Vector3(-0.62, y + 2.28, 0.0), Vector3(0.62, y + 2.35, 0.07))
	for x in [-0.62, -0.06, 0.5]:
		_box(st, Vector3(x, y + 0.5, 0.0), Vector3(x + 0.12, y + 2.35, 0.07))
	return st.commit()

static func _panes_mesh() -> Mesh:
	var st := _start()
	var y := RISE * STEPS
	_box(st, Vector3(-0.6, y + 0.5, 0.0), Vector3(0.6, y + 2.33, 0.035))
	_box(st, Vector3(0.7, y + 1.15, 0.15), Vector3(0.8, y + 1.5, 0.175))  # the buzzers
	return st.commit()

# ---------------------------------------------------------------- something to sit on

static func crate(color: Color) -> Node3D:
	var out := Node3D.new()
	out.add_child(_shown(_mesh("crate", _crate_mesh), 60.0))
	out.get_child(0).material_override = _paint(color, 0.55)
	return out

static func _crate_mesh() -> Mesh:
	var st := _start()
	var h := CRATE * 0.5
	for y in [0.0, CRATE.y * 0.36, CRATE.y * 0.68, CRATE.y - 0.07]:
		for s in [-1.0, 1.0]:
			_box(st, Vector3(-h.x, y, s * h.z), Vector3(h.x, y + 0.07, s * (h.z - 0.02)))
			_box(st, Vector3(s * h.x, y, -h.z), Vector3(s * (h.x - 0.02), y + 0.07, h.z))
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			_box(st, Vector3(x * h.x, 0, z * h.z), Vector3(x * (h.x - 0.04), CRATE.y, z * (h.z - 0.04)))
	for i in 5:  # its bottom is up, to sit on
		var x := -h.x + 0.02 + i * (CRATE.x - 0.08) / 4.0
		_box(st, Vector3(x, CRATE.y - 0.02, -h.z), Vector3(x + 0.045, CRATE.y, h.z))
		_box(st, Vector3(-h.x, CRATE.y - 0.02, x), Vector3(h.x, CRATE.y, x + 0.045))
	return st.commit()

static func chair() -> Node3D:
	var out := Node3D.new()
	out.add_child(_shown(_mesh("chair legs", _chair_mesh), 60.0))
	out.get_child(0).material_override = _paint(Color(0.55, 0.56, 0.58), 0.3, 0.8)
	out.add_child(_shown(_mesh("chair pads", func():
		var st := _start()
		_box(st, Vector3(-0.21, 0.39, -0.2), Vector3(0.21, 0.44, 0.22))
		_box(st, Vector3(-0.2, 0.62, -0.25), Vector3(0.2, 0.86, -0.21))
		return st.commit()), 60.0))
	out.get_child(1).material_override = _paint(Color(0.42, 0.07, 0.06), 0.4)
	return out

static func _chair_mesh() -> Mesh:
	var st := _start()
	for s in [-1.0, 1.0]:
		_tube(st, Vector3(s * 0.2, 0, 0.2), Vector3(s * 0.19, 0.4, 0.17), 0.012)
		_tube(st, Vector3(s * 0.2, 0, -0.24), Vector3(s * 0.19, 0.42, -0.19), 0.012)
		_tube(st, Vector3(s * 0.19, 0.42, -0.19), Vector3(s * 0.19, 0.86, -0.25), 0.012)
	return st.commit()

## What stands under someone who sits on a crate or a chair, solid with them on it.
static func seat_box(parent: Node3D, at: Vector3) -> void:
	_solid(parent, Vector3(0.6, 1.4, 0.75), at + Vector3(0, 0.7, 0.12))

# ---------------------------------------------------------------- what they have about them

static func radio() -> Node3D:
	var out := Node3D.new()
	out.name = "Radio"
	out.add_child(_shown(_mesh("radio", func():
		var st := _start()
		_box(st, Vector3(-0.32, 0, -0.08), Vector3(0.32, 0.3, 0.08))
		_tube(st, Vector3(-0.28, 0.37, 0), Vector3(0.28, 0.37, 0), 0.013)
		for s in [-1.0, 1.0]:
			_tube(st, Vector3(s * 0.28, 0.29, 0), Vector3(s * 0.28, 0.37, 0), 0.013)
		return st.commit()), 50.0))
	out.get_child(0).material_override = _paint(Color(0.09, 0.09, 0.1), 0.45)
	out.add_child(_shown(_mesh("radio front", func():
		var st := _start()
		for s in [-1.0, 1.0]:
			var ring := CylinderMesh.new()
			ring.top_radius = 0.1
			ring.bottom_radius = 0.115
			ring.height = 0.02
			ring.radial_segments = 20
			ring.rings = 1
			st.append_from(ring, 0, Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(s * 0.19, 0.13, 0.085)))
		_box(st, Vector3(-0.07, 0.05, 0.08), Vector3(0.07, 0.15, 0.09))
		_box(st, Vector3(-0.28, 0.255, 0.08), Vector3(0.28, 0.28, 0.088))
		return st.commit()), 40.0))
	out.get_child(1).material_override = _paint(Color(0.6, 0.6, 0.62), 0.3, 0.8)
	return out

## A paper cup in blue, white and gold, its middle at 0.
static func cup() -> MeshInstance3D:
	var mi := _shown(_mesh("cup", func():
		var c := CylinderMesh.new()
		c.top_radius = 0.041
		c.bottom_radius = 0.03
		c.height = 0.1
		c.radial_segments = 14
		c.rings = 1
		var img := Image.create(8, 32, false, Image.FORMAT_RGB8)
		img.fill(Color(0.07, 0.16, 0.42))
		img.fill_rect(Rect2i(0, 0, 8, 3), Color(0.95, 0.94, 0.9))
		img.fill_rect(Rect2i(0, 5, 8, 1), Color(0.85, 0.65, 0.2))
		img.fill_rect(Rect2i(0, 12, 8, 1), Color(0.85, 0.65, 0.2))
		var m := StandardMaterial3D.new()
		m.albedo_texture = ImageTexture.create_from_image(img)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		m.roughness = 0.6
		c.material = m
		return c), 30.0)
	return mi

## Curtis Boone's wrench: a long bar with a square eye.
static func wrench() -> MeshInstance3D:
	return _shown(_mesh("wrench", func():
		var st := SurfaceTool.new()
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.28, 0.27, 0.26)
		m.metallic = 0.7
		m.roughness = 0.45
		st.set_material(m)
		for part in [[Vector3(0.026, 0.4, 0.016), Vector3(0, 0.08, 0)], [Vector3(0.075, 0.022, 0.026), Vector3(0, 0.29, 0)],
				[Vector3(0.075, 0.022, 0.026), Vector3(0, 0.345, 0)], [Vector3(0.022, 0.075, 0.026), Vector3(-0.028, 0.317, 0)], [Vector3(0.022, 0.075, 0.026), Vector3(0.028, 0.317, 0)]]:
			var b := BoxMesh.new()
			b.size = part[0]
			st.append_from(b, 0, Transform3D(Basis(), part[1]))
		return st.commit()), 40.0)

## The coffee urn on its crate, with cups and a tin for the money.
static func urn() -> Node3D:
	var out := Node3D.new()
	var under := crate(Color(0.12, 0.2, 0.42))
	out.add_child(under)
	out.add_child(_shown(_mesh("urn", func():
		var st := _start()
		_tube(st, Vector3(-0.05, 0.42, 0), Vector3(-0.05, 0.8, 0), 0.115)
		_tube(st, Vector3(-0.05, 0.8, 0), Vector3(-0.05, 0.84, 0), 0.07)
		_tube(st, Vector3(-0.05, 0.5, 0.1), Vector3(-0.05, 0.5, 0.17), 0.014)
		_box(st, Vector3(0.1, 0.42, -0.02), Vector3(0.17, 0.52, 0.06))
		return st.commit()), 50.0))
	out.get_child(1).material_override = _paint(Color(0.62, 0.63, 0.65), 0.28, 0.9)
	for i in 3:
		var c := cup()
		c.position = Vector3(0.12, 0.47 + i * 0.022, -0.11)
		out.add_child(c)
	var words := Label3D.new()
	words.text = "COFFEE $1\nHONOR BOX\nWE KNOW YOUR FACE"
	words.font = Art.font(true)
	words.font_size = 44
	words.pixel_size = 0.0011
	words.outline_size = 0
	words.modulate = Color(0.08, 0.07, 0.06)
	words.position = Vector3(0, 0.215, CRATE.z * 0.5 + 0.022)
	words.visibility_range_end = 25.0
	out.add_child(words)
	var card := _shown(_mesh("card", func():
		var st := _start()
		_box(st, Vector3(-0.165, 0.09, CRATE.z * 0.5), Vector3(0.165, 0.34, CRATE.z * 0.5 + 0.012))
		return st.commit()), 40.0)
	card.material_override = _paint(Color(0.66, 0.52, 0.36), 0.95)
	out.add_child(card)
	_solid(out, Vector3(0.5, 1.0, 0.5), Vector3(0, 0.5, 0))
	return out

# ---------------------------------------------------------------- skully

## A skully board in chalk: numbered boxes round the edge and 13 in the middle, about 6 feet a side.
static func skully() -> Node3D:
	var out := Node3D.new()
	out.name = "Skully"
	out.add_child(_shown(_mesh("skully", _skully_mesh), 45.0))
	out.get_child(0).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 1 and 2 sit in opposite corners and the next two in the others; you shoot back and forth.
	var at := {1: Vector2(-1, -1), 2: Vector2(1, 1), 3: Vector2(1, -1), 4: Vector2(-1, 1), 5: Vector2(-0.3, -1), 6: Vector2(-0.3, 1),
		7: Vector2(1, 0.3), 8: Vector2(-1, 0.3), 9: Vector2(1, -0.3), 10: Vector2(-1, -0.3), 11: Vector2(0.3, 1), 12: Vector2(0.3, -1), 13: Vector2.ZERO}
	for n in at:
		var l := Label3D.new()
		l.text = str(n)
		l.font = Art.font(true)
		l.font_size = 64
		l.pixel_size = 0.0022
		l.outline_size = 0
		l.modulate = Color(0.92, 0.9, 0.84, 0.75)
		l.rotation.x = -PI / 2
		l.position = Vector3(at[n].x * 0.77, 0.013, at[n].y * 0.77)
		l.visibility_range_end = 18.0
		out.add_child(l)
	for c in [[0.42, 0.3, Color(0.6, 0.1, 0.08)], [-0.2, 0.55, Color(0.1, 0.3, 0.5)], [0.1, -0.05, Color(0.75, 0.6, 0.15)]]:
		var cap := _shown(_mesh("cap", func():
			var m := CylinderMesh.new()
			m.top_radius = 0.017
			m.bottom_radius = 0.02
			m.height = 0.009
			m.radial_segments = 12
			m.rings = 1
			return m), 14.0)
		cap.material_override = _paint(c[2], 0.35, 0.3)
		cap.position = Vector3(c[0], 0.012, c[1])
		out.add_child(cap)
	return out

static func _skully_mesh() -> Mesh:
	var st := _start()
	var line := func(a: Vector2, b: Vector2):
		var n := (b - a).normalized().orthogonal() * 0.012
		for q in [a - n, b - n, b + n, a - n, b + n, a + n]:
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(q.x, 0.011, q.y))
	var square := func(c: Vector2, h: float):
		for i in 4:
			line.call(c + Vector2(-h, -h).rotated(i * PI / 2), c + Vector2(h, -h).rotated(i * PI / 2))
	square.call(Vector2.ZERO, 0.95)
	square.call(Vector2.ZERO, 0.13)
	square.call(Vector2.ZERO, 0.3)
	for i in 4:
		line.call(Vector2(0.13, 0.13).rotated(i * PI / 2), Vector2(0.3, 0.3).rotated(i * PI / 2))
	for x in [-1.0, -0.3, 0.3, 1.0]:
		for y in [-1.0, -0.3, 0.3, 1.0]:
			if absf(x) == 1.0 or absf(y) == 1.0:
				square.call(Vector2(x, y) * 0.77, 0.15)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.albedo_color = Color(0.92, 0.9, 0.84, 0.6)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	st.set_material(m)
	return st.commit()
