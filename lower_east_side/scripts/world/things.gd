extends RefCounted
## The things that stand where the player works, buys and talks: the fruit stand, a shop's door,
## its awning and sign board, the card table, the hand truck, milk crates, a chair, the radio,
## the coffee urn. All of them come from one file (assets/places/places.glb, a mesh for each)
## and share one sheet of pictures and one material, so a street corner costs few draws.
##
## Every piece stands on the ground at 0 and faces +z, the street. The door, the awning and the
## sign board have their backs to the wall at z 0.

const DIR := "res://assets/places/"
const FADE_FROM := 1.8  # meters: an awning this near the camera is gone, as dressing.gdshader's are
const FADE_TO := 3.6
const CRATE_GREEN := Color(0.12, 0.36, 0.2)
const CRATE_BLUE := Color(0.13, 0.26, 0.55)

static var _meshes := {}  # name -> Mesh
static var _looks := {}

## One piece, colored over with `tint`, drawn up to `seen` meters away. `fades`: dissolves right
## in front of the camera. Without the file it is an empty instance, not an error.
static func piece(of: String, seen := 60.0, tint := Color.WHITE, fades := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = of.to_pascal_case()
	mi.mesh = mesh(of)
	mi.material_override = look(tint, fades)
	mi.visibility_range_end = seen
	return mi

## A piece put somewhere, turned by `turn` degrees.
static func put(parent: Node3D, of: String, at: Vector3, turn := 0.0, seen := 60.0, tint := Color.WHITE) -> MeshInstance3D:
	var mi := piece(of, seen, tint)
	mi.position = at
	mi.rotation.y = deg_to_rad(turn)
	parent.add_child(mi)
	return mi

static func mesh(of: String) -> Mesh:
	if _meshes.is_empty() and ResourceLoader.exists(DIR + "places.glb"):
		var all: Node = load(DIR + "places.glb").instantiate()
		for mi: MeshInstance3D in all.find_children("*", "MeshInstance3D", true, false):
			_meshes[String(mi.name)] = mi.mesh
		all.free()
	return _meshes.get(of)

static func look(tint := Color.WHITE, fades := false) -> StandardMaterial3D:
	var key := "%s %s" % [tint.to_html(), fades]
	if not _looks.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_texture = Art.res(DIR + "places.webp")
		m.albedo_color = tint
		m.vertex_color_use_as_albedo = true
		var n := Art.res(DIR + "places_n.webp")
		m.normal_enabled = n != null
		m.normal_texture = n
		var arm := Art.res(DIR + "places_arm.webp")  # roughness in green, metal in blue
		m.roughness_texture = arm
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		m.metallic = 0.45 if arm else 0.0  # more, and it is black at night, with nothing to mirror
		m.metallic_texture = arm
		m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
		if fades:
			m.cull_mode = BaseMaterial3D.CULL_DISABLED  # cloth: seen from below too
			m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
			m.distance_fade_min_distance = FADE_FROM
			m.distance_fade_max_distance = FADE_TO
		_looks[key] = m
	return _looks[key]

## A taped cardboard box, the one packages come in (carrying.gd), `size` times as large, standing at `at`.
static func box(parent: Node3D, at: Vector3, size: float, turn := 0.0) -> void:
	var b: Node3D = load("res://scripts/carrying.gd").piece("parcel")
	if b == null:
		return
	b.scale = Vector3.ONE * size
	b.rotation.y = deg_to_rad(turn)
	b.position = at + Vector3(0, 0.119 * size, 0)
	for mi: MeshInstance3D in b.find_children("*", "MeshInstance3D", true, false) + ([b] if b is MeshInstance3D else []):
		mi.visibility_range_end = 60.0
	parent.add_child(b)
