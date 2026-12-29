extends RefCounted
## The street's own furniture and what is thrown out beside it: pay phones, mailboxes, newspaper
## boxes, parking meters, litter baskets, benches, a sofa on the curb, crates, broken chairs, dumpsters,
## and what hangs on the walls and stands on the roofs. All of it is in three files (street.glb,
## clutter.glb and upstairs.glb in assets/street, a mesh for each) with one sheet of pictures and one material, to be
## drawn many at once (dressing.gd). The people who lean out of windows are in leaners.glb, with a sheet of their own.
##
## Every piece stands on the ground at 0 and faces +z. What hangs on a wall has its back at z 0.

const Solid := preload("res://scripts/world/solid.gd")
const StreetGlow := preload("res://scripts/world/street_glow.gd")
const DIR := "res://assets/street/"

## How big the pieces are that the player can't walk through. A car knocks them over
## (knocks.gd): they aren't solid to it, so none of it can stop one dead.
const SOLID := {
	"phone": Vector3(0.75, 2.15, 0.5), "mailbox": Vector3(0.58, 1.23, 0.52), "news0": Vector3(0.48, 1.1, 0.44),
	"news1": Vector3(0.48, 1.1, 0.44), "news2": Vector3(0.48, 1.1, 0.44), "meter": Vector3(0.14, 1.48, 0.14),
	"basket": Vector3(0.56, 0.9, 0.56), "bench": Vector3(1.85, 0.8, 0.56), "sofa": Vector3(1.8, 0.8, 0.72),
	"armchair": Vector3(0.8, 0.95, 0.7), "cabinet": Vector3(1.0, 1.0, 0.5), "mattress": Vector3(1.86, 1.25, 0.5),
	"tv": Vector3(0.6, 0.46, 0.45), "suitcase": Vector3(0.68, 0.56, 0.22),
	"fruitbox": Vector3(0.56, 0.3, 0.38), "fruitboxes": Vector3(0.64, 0.9, 0.44), "milk": Vector3(0.95, 0.79, 0.4),
	"woodchair": Vector3(0.92, 0.43, 0.58), "plasticchair": Vector3(0.74, 0.92, 0.62), "schoolchair": Vector3(0.5, 0.61, 0.88),
	"bedframe": Vector3(1.02, 1.19, 0.4), "microwave": Vector3(0.64, 0.32, 0.45), "dresser": Vector3(1.03, 0.87, 0.6),
	"flats": Vector3(0.97, 0.24, 0.69), "papers": Vector3(0.8, 0.47, 0.38), "dumpster": Vector3(2.0, 1.5, 1.38),
	# What shops put out on the sidewalk (fuller.gd).
	"fruitstand": Vector3(2.1, 1.08, 0.83), "vegstand": Vector3(2.1, 1.15, 0.83), "rack": Vector3(1.7, 1.56, 0.6), "shoetable": Vector3(1.3, 1.0, 0.62),
	"fishbox": Vector3(1.64, 1.0, 0.8), "brooms": Vector3(1.45, 1.4, 0.6), "bargain": Vector3(1.6, 1.0, 0.74), "recordbin": Vector3(1.3, 0.98, 0.42),
	"rugs": Vector3(0.75, 1.6, 0.55), "herbs": Vector3(1.36, 1.15, 0.8), "luggage": Vector3(1.57, 0.78, 0.24), "flowers": Vector3(1.22, 0.55, 0.56), "dinette": Vector3(1.26, 1.5, 0.46),
}

## What lies flat on the ground: nothing for the player or a car to run into.
const FLAT := ["litter"]
const DUMPSTER := "dumpster"

## The colors that pieces come in, one for each by where it stands; the others are as in their picture.
const COLORS := {
	"sofa": [Color.WHITE, Color(0.75, 0.95, 1.35), Color(1.35, 0.78, 0.6)], "armchair": [Color.WHITE, Color(0.8, 1.1, 0.85), Color(1.3, 0.75, 0.6)],
	"mattress": [Color.WHITE, Color(1.05, 0.88, 0.85), Color(0.82, 0.92, 1.05)], "cabinet": [Color.WHITE, Color(0.72, 0.9, 0.8), Color(1.0, 0.86, 0.62)],
	"dresser": [Color.WHITE, Color(0.7, 0.62, 0.58), Color(1.25, 1.35, 1.4)], "milk": [Color(0.75, 0.1, 0.07), Color(0.08, 0.2, 0.55), Color(0.12, 0.13, 0.14), Color(0.8, 0.5, 0.07), Color(0.1, 0.35, 0.16)],
	"woodchair": [Color.WHITE, Color(0.45, 0.28, 0.17), Color(0.5, 0.68, 0.6)], "plasticchair": [Color.WHITE, Color(0.35, 0.55, 0.42), Color(0.95, 0.85, 0.68)],
	"dumpster": [Color(0.1, 0.26, 0.15), Color(0.1, 0.18, 0.36), Color(0.36, 0.14, 0.08), Color(0.3, 0.31, 0.3)],
}

static var _meshes := {}  # name -> Mesh
## The pieces without an open edge, whose insides needn't be drawn.
const CLOSED := ["phone", "mailbox", "news0", "news1", "news2", "meter", "bench", "mattress", "hut", "chimney"]

static var _looks := {}

## A piece's mesh with its material on it, or null without the file.
static func mesh(of: String) -> Mesh:
	for file in ["street.glb", "clutter.glb", "upstairs.glb", "leaners.glb"] if _meshes.is_empty() else []:
		if not ResourceLoader.exists(DIR + file):
			continue
		var all: Node = load(DIR + file).instantiate()
		for mi: MeshInstance3D in all.find_children("*", "MeshInstance3D", true, false):
			var m: Mesh = mi.mesh.duplicate()
			for i in m.get_surface_count():
				m.surface_set_material(i, look(String(mi.name) in CLOSED) if file != "leaners.glb" else people())
			_meshes[String(mi.name)] = m
		all.free()
	if not _meshes.has("room"):
		_meshes["room"] = _room()
		if _meshes.has("meters"):
			_meshes["meterstack"] = _stacked(_meshes["meters"])
	return _meshes.get(of)

## Two of the four electric meters on their board, one over the other: as wide as the brick pier
## beside a house's door (facade.gdshader). Made of the same corners, so it takes no file of its own.
static func _stacked(meters: Mesh) -> Mesh:
	var a := meters.surface_get_arrays(0)
	var at: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var tangents: PackedFloat32Array = a[Mesh.ARRAY_TANGENT] if a[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
	var colors: PackedColorArray = a[Mesh.ARRAY_COLOR] if a[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	var index: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(at.size()))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, index.size(), 3):
		var corners := [index[i], index[i + 1], index[i + 2]]
		var board: bool = corners.all(func(k): return absf(at[k].x) > 0.52)
		if not board and not corners.all(func(k): return absf(at[k].x + 0.12) < 0.11):  # the second from the left
			continue
		for up: float in [0.0] if board else [0.0, 0.46]:
			for k: int in corners:
				st.set_normal(normals[k])
				st.set_uv(uvs[k])
				if not tangents.is_empty():
					st.set_tangent(Plane(tangents[k * 4], tangents[k * 4 + 1], tangents[k * 4 + 2], tangents[k * 4 + 3]))
				if not colors.is_empty():
					st.set_color(colors[k])
				st.add_vertex(at[k] * Vector3(0.31, 1.62, 1.0) if board else at[k] + Vector3(0.12, up, 0))
	var m := st.commit()
	m.surface_set_material(0, meters.surface_get_material(0))
	return m

## The pane of an open window, a meter wide and high at most, with the room behind it.
static func _room() -> Mesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.92, 0.92)
	quad.center_offset = Vector3(0, 0.5, 0.022)
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, quad.get_mesh_arrays())
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/room.gdshader")
	StreetGlow.join(mat)
	m.surface_set_material(0, mat)
	return m

static func look(closed := false) -> ShaderMaterial:
	if not _looks.has(closed):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/%s.gdshader" % ("thing_closed" if closed else "thing"))
		m.set_shader_parameter("sheet", Art.res(DIR + "street.webp"))
		m.set_shader_parameter("sheet_n", Art.res(DIR + "street_n.webp"))
		m.set_shader_parameter("sheet_arm", Art.res(DIR + "street_arm.webp"))
		StreetGlow.join(m)
		_looks[closed] = m
	return _looks[closed]

## The look of the people at the windows, who have pictures of their own.
static func people() -> ShaderMaterial:
	if not _looks.has("people"):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/thing.gdshader")
		m.set_shader_parameter("sheet", Art.res(DIR + "leaners.webp"))
		StreetGlow.join(m)
		_looks["people"] = m
	return _looks["people"]

static func color(of: String, p: Vector2) -> Color:
	var some: Array = COLORS.get(of, [Color.WHITE])
	return some[absi(hash(Vector2i((p * 10.0).round()))) % some.size()]

## What stops the player at a piece that stands at `at`.
static func body(of: String, at: Transform3D) -> StaticBody3D:
	var b := Solid.new()
	b.block(Vector3.ZERO, SOLID[of])
	b.transform = at.orthonormalized()
	return b
