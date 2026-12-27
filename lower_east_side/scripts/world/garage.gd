extends Node3D
## Brisk Auto Body: the front of a repair shop, where Lenny's special order (catalog/jobs.gd
## steal_order) is dropped off. A roll-up door between striped posts, a painted board over it, a
## small door, a lamp, and tires by the wall. The job runner's marker and the arrow show where to
## stop. Whoever stops there at the wheel of a car with a flat can buy new tires (vehicles/tires.gd
## has the price), without getting out. Not an Interactable, so the shop signs, tag gates and street lamps, which
## keep clear of those, are placed as before it existed.

const DOOR_W := 3.3
const DOOR_H := 2.75
const SLAT := 0.115
const FAR := 130.0  # meters: past this it isn't drawn
const WALL := -0.48  # where the building begins; +Z faces the street
const STEEL := Color(0.30, 0.335, 0.34)
const BOARD := Color(0.055, 0.10, 0.17)
const YELLOW := Color(0.86, 0.62, 0.09)
const WORDS := Color(0.93, 0.89, 0.77)

const Tires := preload("res://scripts/vehicles/tires.gd")
const Controls := preload("res://scripts/controls.gd")
const TITLE := "Brisk Auto Body"

static var _built: ArrayMesh

## Whether `car` stands before a garage's door with a flat tire.
static func can_fix(car: Node3D) -> bool:
	if car == null or not car.is_inside_tree() or car.is_wrecked() or car.body.flats() == 0 or absf(car.speed) > Tires.REPAIR_SPEED:
		return false
	for g: Node3D in car.get_tree().get_nodes_in_group("garages"):
		if g.global_position.distance_to(car.global_position) < Tires.REPAIR_REACH:
			return true
	return false

## The prompt at the wheel there; "" anywhere else.
static func offer(car: Node3D) -> String:
	if not can_fix(car):
		return ""
	var n: int = car.body.flats()
	return "%s: %s, $%d" % [Controls.use_key(), "New tire" if n == 1 else "%d new tires" % n, Tires.price(n)]

## Fits them, if there is the money for all. True if it did.
static func serve(car: Node3D) -> bool:
	if not can_fix(car):
		return false
	var cost := Tires.price(car.body.flats())
	if not GameState.spend(cost):
		GameState.toast.emit("%s wants $%d for that." % [TITLE, cost])
		return false
	var n: int = car.new_tires()
	Art.sfx(car.get_tree(), "cash")
	load("res://scripts/vehicles/crash_fx.gd").play(car, "clang", -12.0, 1.4)
	GameState.toast.emit("%s. $%d. Good to go." % ["New tire" if n == 1 else "%d new tires" % n, cost])
	return true

func _ready() -> void:
	add_to_group("garages")
	if _built == null:
		_built = _build()
	var front := MeshInstance3D.new()
	front.mesh = _built
	front.visibility_range_end = FAR
	add_child(front)
	_write("BRISK AUTO BODY", 150, 0.0040, Vector3(0.45, DOOR_H + 0.66, WALL + 0.215), WORDS)
	_write("COLLISION  -  PAINT  -  FRAMES", 64, 0.0036, Vector3(0.45, DOOR_H + 0.29, WALL + 0.215), YELLOW)
	_write("NO PARKING", 96, 0.0036, Vector3(0.0, 1.62, WALL + 0.125), Color(0.80, 0.77, 0.66))
	_write("DAY OR NIGHT", 60, 0.0036, Vector3(0.0, 1.30, WALL + 0.125), Color(0.80, 0.77, 0.66))
	_write("OFFICE", 44, 0.0030, Vector3(2.62, 1.98, WALL + 0.10), WORDS)
	if ResourceLoader.exists("res://assets/props/tire.glb"):
		for at in [Vector3(-2.35, 0.0, -0.22), Vector3(-2.75, 0.0, -0.20), Vector3(-2.52, 0.0, 0.08)]:
			var tire: Node3D = (load("res://assets/props/tire.glb") as PackedScene).instantiate()
			tire.position = at
			tire.rotation.y = at.x * 7.0
			for m in tire.find_children("*", "MeshInstance3D", true, false):
				m.material_override = load("res://scripts/world/dressing.gd")._look(0)
				m.visibility_range_end = 70.0
			add_child(tire)

func _write(text: String, size: int, pixel: float, at: Vector3, color: Color) -> void:
	var l := Label3D.new()
	l.text = text
	var f: Font = load("res://scripts/art.gd").display_font()
	if f:
		l.font = f
	l.font_size = size
	l.pixel_size = pixel
	l.outline_size = 0
	l.modulate = color
	l.shaded = true
	l.double_sided = false
	l.position = at
	l.visibility_range_end = 90.0
	add_child(l)

## All of it but the lettering in one mesh, its colors in the vertices.
static func _build() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 88
	# The roll-up door: slats that stand out in the middle, each a little different, rust at the foot.
	var n := int(DOOR_H / SLAT)
	for i in n:
		var y := i * SLAT
		var c := STEEL * rng.randf_range(0.86, 1.08)
		if i < 5:
			c = c.lerp(Color(0.21, 0.13, 0.08), rng.randf_range(0.1, 0.55) * (1.0 - i / 5.0))
		var w := DOOR_W * 0.5
		var back := WALL + 0.05
		_quad(st, Vector3(-w, y, back), Vector3(w, y, back), Vector3(w, y + SLAT * 0.5, back + 0.045), Vector3(-w, y + SLAT * 0.5, back + 0.045), c * 0.8)
		_quad(st, Vector3(-w, y + SLAT * 0.5, back + 0.045), Vector3(w, y + SLAT * 0.5, back + 0.045), Vector3(w, y + SLAT, back), Vector3(-w, y + SLAT, back), c)
	_box(st, Vector3(DOOR_W, 0.13, 0.12), Vector3(0, 0.065, WALL + 0.07), Color(0.13, 0.13, 0.13))
	for x in [-0.55, 0.55]:  # handles
		_box(st, Vector3(0.16, 0.035, 0.05), Vector3(x, 0.24, WALL + 0.12), Color(0.5, 0.5, 0.48))
	# The posts, striped as high as a bumper reaches.
	for side in [-1.0, 1.0]:
		var x: float = side * (DOOR_W * 0.5 + 0.13)
		_box(st, Vector3(0.26, DOOR_H, 0.2), Vector3(x, DOOR_H * 0.5, WALL + 0.10), Color(0.17, 0.165, 0.16))
		for i in 6:
			_box(st, Vector3(0.27, 0.17, 0.21), Vector3(x, 0.09 + i * 0.175, WALL + 0.10), (YELLOW if i % 2 == 0 else Color(0.05, 0.05, 0.05)) * rng.randf_range(0.8, 1.0))
	# The board, over the door and the office.
	_box(st, Vector3(5.0, 0.95, 0.2), Vector3(0.45, DOOR_H + 0.52, WALL + 0.10), BOARD)
	for y in [DOOR_H + 0.05, DOOR_H + 0.99]:
		_box(st, Vector3(5.1, 0.06, 0.24), Vector3(0.45, y, WALL + 0.12), YELLOW * 0.75)
	# The office door, with a pane of glass and a mail slot.
	_box(st, Vector3(1.0, 2.75, 0.08), Vector3(2.45, 1.375, WALL + 0.04), Color(0.15, 0.145, 0.14))
	_box(st, Vector3(0.84, 2.1, 0.06), Vector3(2.45, 1.05, WALL + 0.08), Color(0.10, 0.17, 0.15))
	_box(st, Vector3(0.56, 0.7, 0.03), Vector3(2.45, 1.45, WALL + 0.115), Color(0.03, 0.04, 0.045))
	_box(st, Vector3(0.30, 0.05, 0.02), Vector3(2.45, 0.92, WALL + 0.115), Color(0.45, 0.38, 0.2))
	_box(st, Vector3(0.05, 0.05, 0.08), Vector3(2.13, 1.02, WALL + 0.13), Color(0.55, 0.5, 0.35))
	# A lamp on an arm over the middle.
	_box(st, Vector3(0.05, 0.05, 0.62), Vector3(0.45, DOOR_H + 1.045, WALL + 0.31), Color(0.08, 0.08, 0.08))
	_box(st, Vector3(0.62, 0.10, 0.20), Vector3(0.45, DOOR_H + 1.02, WALL + 0.62), Color(0.08, 0.11, 0.09))
	st.generate_normals()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.62
	m.metallic_specular = 0.35
	st.set_material(m)
	return st.commit()

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	st.set_color(Color(color.r, color.g, color.b))
	st.set_smooth_group(-1)
	for p in [a, c, b, a, d, c]:
		st.add_vertex(p)

static func _box(st: SurfaceTool, size: Vector3, mid: Vector3, color: Color) -> void:
	var h := size * 0.5
	for f in [[Vector3.RIGHT, Vector3.UP, Vector3.BACK], [Vector3.LEFT, Vector3.UP, Vector3.FORWARD], [Vector3.FORWARD, Vector3.UP, Vector3.RIGHT],
			[Vector3.BACK, Vector3.UP, Vector3.LEFT], [Vector3.RIGHT, Vector3.FORWARD, Vector3.UP], [Vector3.RIGHT, Vector3.BACK, Vector3.DOWN]]:
		var u: Vector3 = f[0] * h
		var v: Vector3 = f[1] * h
		var o: Vector3 = mid + f[2] * h
		_quad(st, o - u - v, o + u - v, o + u + v, o - u + v, color)
