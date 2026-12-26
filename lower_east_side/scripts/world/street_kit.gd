extends RefCounted
## The street's own furniture and what is thrown out beside it: pay phones, mailboxes, newspaper
## boxes, parking meters, litter baskets, benches, a sofa on the curb, and what hangs on the walls
## and stands on the roofs. All of it is one file (assets/street/street.glb, a mesh for each) with
## one sheet of pictures and one material, to be drawn many at once (dressing.gd).
##
## Every piece stands on the ground at 0 and faces +z. What hangs on a wall has its back at z 0.

const Solid := preload("res://scripts/world/solid.gd")
const StreetGlow := preload("res://scripts/world/street_glow.gd")
const DIR := "res://assets/street/"

## How big the pieces are that the player can't walk through. A car goes over them, as over all that
## only the player looks at (solid.gd): none of it may stop one dead.
const SOLID := {
	"phone": Vector3(0.75, 2.15, 0.5), "mailbox": Vector3(0.58, 1.23, 0.52), "news0": Vector3(0.48, 1.1, 0.44),
	"news1": Vector3(0.48, 1.1, 0.44), "news2": Vector3(0.48, 1.1, 0.44), "meter": Vector3(0.14, 1.48, 0.14),
	"basket": Vector3(0.56, 0.9, 0.56), "bench": Vector3(1.85, 0.8, 0.56), "sofa": Vector3(1.8, 0.8, 0.72),
	"armchair": Vector3(0.8, 0.95, 0.7), "cabinet": Vector3(1.0, 1.0, 0.5), "mattress": Vector3(1.86, 1.25, 0.5),
	"tv": Vector3(0.6, 0.46, 0.45), "suitcase": Vector3(0.68, 0.56, 0.22),
}

static var _meshes := {}  # name -> Mesh
## The pieces without an open edge, whose insides needn't be drawn.
const CLOSED := ["phone", "mailbox", "news0", "news1", "news2", "meter", "bench", "mattress", "hut", "chimney"]

static var _looks := {}

## A piece's mesh with its material on it, or null without the file.
static func mesh(of: String) -> Mesh:
	if _meshes.is_empty() and ResourceLoader.exists(DIR + "street.glb"):
		var all: Node = load(DIR + "street.glb").instantiate()
		for mi: MeshInstance3D in all.find_children("*", "MeshInstance3D", true, false):
			var m: Mesh = mi.mesh.duplicate()
			for i in m.get_surface_count():
				m.surface_set_material(i, look(String(mi.name) in CLOSED))
			_meshes[String(mi.name)] = m
		all.free()
	return _meshes.get(of)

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

## What stops the player at a piece that stands at `at`.
static func body(of: String, at: Transform3D) -> StaticBody3D:
	var b := Solid.new()
	b.block(Vector3.ZERO, SOLID[of])
	b.transform = at.orthonormalized()
	return b
