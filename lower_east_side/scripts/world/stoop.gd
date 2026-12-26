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

const LAMP := Vector3(-0.74, 3.05, 0.27)  # beside the door

const Solid := preload("res://scripts/world/solid.gd")
const Things := preload("res://scripts/world/things.gd")
const StreetGlow := preload("res://scripts/world/street_glow.gd")

static var _kept := {}

## Where someone who sits on step `k` (1 is the lowest) has their feet: two steps down, with the
## seat just behind them. The clips' feet are at the figure's own ground.
static func seat(k: int, x: float) -> Vector3:
	return Vector3(x, RISE * (k - 2), front_of(k) - 0.03)

## How far out the front edge of step k is.
static func front_of(k: int) -> float:
	return LANDING + TREAD * (STEPS - k)

static func _lit(key: String, params: Dictionary) -> ShaderMaterial:
	if not _kept.has(key):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/stoop.gdshader")
		m.set_shader_parameter("lamp", LAMP)
		for k in params:
			m.set_shader_parameter(k, params[k])
		StreetGlow.join(m)
		_kept[key] = m
	return _kept[key]

static func _stone(color: Color) -> ShaderMaterial:
	return _lit("stone " + color.to_html(), {"color": color, "stone": 1.0, "stone_tex": load("res://assets/tex/concrete_color.jpg")})

static func _painted(color: Color, rough := 0.7, metal := 0.0) -> ShaderMaterial:
	return _lit("painted " + color.to_html(), {"color": color, "rough": rough, "metal": metal})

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

static func _solid(parent: Node3D, size: Vector3, at: Vector3, layer := LAYER) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = at
	body.add_child(cs)
	parent.add_child(body)
	return body

# ---------------------------------------------------------------- the steps

static func steps(stone: Color, door: Color) -> Node3D:
	var out := _stoop(stone, door, "", RISE, TREAD, LANDING, WIDE, SIDE)
	# One block for all of it, sitters too: nobody walks through a neighbor.
	_solid(out, Vector3(WIDE, 1.9, DEEP), Vector3(0, 0.95, DEEP * 0.5))
	return out

const NARROW_DEEP := 2.08  # how far the narrow one's lowest step is from the wall
const NARROW_WIDE := 1.7

## A narrower one with a deeper landing, which nobody sits on (the dice game).
static func narrow_steps(stone: Color, door: Color) -> Node3D:
	var out := _stoop(stone, door, "narrow ", 0.2, 0.27, 1.0, NARROW_WIDE, 0.16)
	_solid(out, Vector3(NARROW_WIDE, 1.9, NARROW_DEEP), Vector3(0, 0.95, NARROW_DEEP * 0.5))
	return out

static func _stoop(stone: Color, door: Color, kind: String, rise: float, tread: float, landing: float, wide: float, side: float) -> Node3D:
	var out := Node3D.new()
	out.name = "Stoop"
	out.add_child(_shown(_mesh(kind + "steps", _steps_mesh.bind(rise, tread, landing, wide, side)), 160.0))
	out.get_child(0).material_override = _stone(stone)
	out.add_child(_shown(_mesh(kind + "rails", _rails_mesh.bind(rise, tread, landing, wide, side)), 70.0))
	out.get_child(1).material_override = _painted(Color(0.03, 0.03, 0.035), 0.5, 0.4)
	out.add_child(_shown(_mesh("frame", _frame_mesh), 160.0))
	out.get_child(2).material_override = _stone(stone.lightened(0.08))
	out.add_child(_shown(_mesh("door", _door_mesh), 160.0))
	out.get_child(3).material_override = _painted(door, 0.45)
	out.add_child(_shown(_mesh("panes", _panes_mesh), 90.0))
	out.get_child(4).material_override = _lit("lit panes", {"color": Color(0.05, 0.06, 0.07), "rough": 0.2, "what": 1})
	out.add_child(_shown(_mesh("lamp", _lamp_mesh), 110.0))
	out.get_child(5).material_override = _lit("lit lamp", {"rough": 0.4, "what": 2})
	out.get_child(5).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	out.add_to_group("door_lamps")  # main.gd: its light falls on the sidewalk
	for k in [2, 3, 4, 5]:  # the frame, the door and the lamp stand on the landing
		out.get_child(k).position.y = (rise - RISE) * STEPS
	return out

## Only the lamp, for a wall without a door: the wall's foot is at 0, and it faces +z.
static func lamp_alone() -> Node3D:
	var out := Node3D.new()
	out.name = "WallLamp"
	out.add_child(_shown(_mesh("lamp", _lamp_mesh), 110.0))
	out.get_child(0).material_override = _lit("lit lamp", {"rough": 0.4, "what": 2})
	out.get_child(0).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	out.add_to_group("door_lamps")
	return out

static func _steps_mesh(rise: float, tread: float, landing: float, wide: float, side: float) -> Mesh:
	var st := _start()
	var deep := landing + tread * (STEPS - 1)
	var w := wide * 0.5 - side
	for k in range(1, STEPS + 1):
		var f := landing + tread * (STEPS - k)
		_box(st, Vector3(-w, 0, -0.1), Vector3(w, rise * k - 0.045, f))
		_box(st, Vector3(-w, rise * k - 0.045, -0.1), Vector3(w, rise * k, f + 0.025))  # its nosing
	for s in [-1.0, 1.0]:
		# The side walls go down with the steps, in three blocks, with a cap on each.
		for b in [[landing + 0.1, rise * STEPS + 0.12, -0.1], [landing + tread * 2.0, rise * 3.0 + 0.2, landing + 0.1], [deep + 0.12, rise + 0.3, landing + tread * 2.0]]:
			_box(st, Vector3(s * w, 0, b[2]), Vector3(s * (w + side), b[1], b[0]))
			_box(st, Vector3(s * w - 0.02, b[1], b[2] - 0.01), Vector3(s * w + s * side + 0.02, b[1] + 0.06, b[0] + 0.02))
	st.generate_tangents()
	return st.commit()

static func _rails_mesh(rise: float, tread: float, landing: float, wide: float, side: float) -> Mesh:
	var st := _start()
	var deep := landing + tread * (STEPS - 1)
	for s in [-1.0, 1.0]:
		var x: float = s * (wide * 0.5 - side * 0.5)
		var top := Vector3(x, rise * STEPS + 0.85, 0.12)
		var turn := Vector3(x, rise * STEPS + 0.85, landing)
		var foot := Vector3(x, rise + 1.0, deep + 0.02)
		_tube(st, top, turn, 0.022)
		_tube(st, turn, foot, 0.022)
		_tube(st, foot, Vector3(x, rise + 0.34, deep + 0.02), 0.028)
		_tube(st, turn, Vector3(x, rise * STEPS + 0.12, landing), 0.022)
		for i in range(1, 6):
			var p := turn.lerp(foot, i / 6.0)
			var z := p.z
			var base := rise * STEPS + 0.12 if z < landing + 0.1 else (rise * 3.0 + 0.2 if z < landing + tread * 2.0 else rise + 0.3)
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

## A glass jar in an iron cage's place: a plate on the wall, an arm, a cap and the jar.
static func _lamp_mesh() -> Mesh:
	var st := _start()
	_box(st, Vector3(LAMP.x - 0.05, LAMP.y - 0.02, 0.15), Vector3(LAMP.x + 0.05, LAMP.y + 0.2, 0.18))
	_tube(st, Vector3(LAMP.x, LAMP.y + 0.14, 0.16), LAMP + Vector3(0, 0.14, 0), 0.015)
	_tube(st, LAMP + Vector3(0, 0.1, 0), LAMP + Vector3(0, 0.15, 0), 0.07)
	var jar := SphereMesh.new()
	jar.radius = 0.06
	jar.height = 0.17
	jar.radial_segments = 12
	jar.rings = 6
	st.append_from(jar, 0, Transform3D(Basis(), LAMP + Vector3(0, 0.012, 0)))
	return st.commit()

static func _panes_mesh() -> Mesh:
	var st := _start()
	var y := RISE * STEPS
	_box(st, Vector3(-0.6, y + 0.5, 0.0), Vector3(0.6, y + 2.33, 0.035))
	_box(st, Vector3(0.7, y + 1.15, 0.15), Vector3(0.8, y + 1.5, 0.175))  # the buzzers
	return st.commit()

# ---------------------------------------------------------------- something to sit on

static func crate(color: Color) -> Node3D:
	return Things.piece("crate", 60.0, color)

static func chair() -> Node3D:
	return Things.piece("chair")

## What stands under someone who sits on a crate or a chair, solid with them on it: to the player,
## as a car knocks it over (knocks.gd).
static func seat_box(parent: Node3D, at: Vector3) -> StaticBody3D:
	return _solid(parent, Vector3(0.6, 1.4, 0.75), at + Vector3(0, 0.7, 0.12), Solid.LAYER)

# ---------------------------------------------------------------- what they have about them

static func radio() -> Node3D:
	var out := Node3D.new()
	out.name = "Radio"
	Things.put(out, "boombox", Vector3.ZERO, 0.0, 50.0)
	return out

## A paper cup of coffee, its middle at 0.
static func cup() -> MeshInstance3D:
	return Things.piece("cup", 30.0)

## Curtis Boone's wrench, its grip at 0.
static func wrench() -> Node3D:
	var out := Node3D.new()
	Things.put(out, "wrench", Vector3(0, -0.12, 0), 0.0, 40.0)
	return out

## The coffee urn on its crate, with cups and a tin for the money.
static func urn() -> Node3D:
	var out := Node3D.new()
	out.add_child(crate(Things.CRATE_BLUE))
	Things.put(out, "urn", Vector3(0, CRATE.y, 0), 0.0, 50.0)
	for i in 3:
		var c := cup()
		c.position = Vector3(0.12, CRATE.y + 0.05 + i * 0.016, -0.09)
		out.add_child(c)
	Things.put(out, "coffee_card", Vector3(0, 0.2, CRATE.z * 0.5 + 0.004), 0.0, 40.0)
	_solid(out, Vector3(0.5, 1.0, 0.5), Vector3(0, 0.5, 0), Solid.LAYER)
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
