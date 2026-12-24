extends RefCounted
## Puts a person together from fitted parts that share one skeleton: a body, clothes, hair,
## eyes, lashes and brows (assets/people/player, made from MakeHuman's CC0 parts). What each
## part covers and which pictures it wears is in data/people.json.
##
## For now only the debug switch --look=test (debug_tools.gd) shows one, on the player, and
## --look=crowd also puts trial people on the pedestrians. Without it nothing here runs.
##
## A look is a plain dictionary:
##   base     "m": which skeleton and set of fitted parts
##   height   meters, 1.55 to 1.95: the whole person is scaled evenly
##   skin, tone, eyes, hair, hair_color, brow
##   sliders  {name: 0..1}, the blend shapes, which have the same names on every part
##   wear     {slot: [part, color]}; an empty color means the garment's own picture

const Art := preload("res://scripts/art.gd")
const DIR := "res://assets/people/player/"
const CLIPS := "res://assets/anims/actions_player_%s.res"
const DATA := "res://data/people.json"

const TEST := {"base": "m", "height": 1.8, "skin": 2, "tone": "ffffff", "eyes": "brown", "hair": "short04",
	"hair_color": "2a1c15", "brow": "01", "sliders": {"nose-wide": 0.3, "body-strong": 0.4, "jaw-wide": 0.3},
	"wear": {"top": ["jacket", ""], "bot": ["jeans", ""], "shoe": ["boots", ""]}}

## People to try the crowd's speed with (Microsoft Rocketbox). The files are for testing only
## and not part of the game yet, so none may be there: then the pedestrians stay as they are.
const TRIAL := "res://assets/people/trial/"

static var _data := {}
static var _trial: Array = []
static var _trial_read := false
static var _asked := "?"

## What the debug switch --look asks for: "" (nothing), "test" or "crowd".
static func asked() -> String:
	if _asked == "?":
		_asked = str(load("res://scripts/debug/debug_tools.gd").read_switches().get("--look", ""))
	return _asked

## The person, facing +z with the soles on the floor, in the same kind of holder as
## Art.person(): the model, a "ContactShadow" and an AnimationPlayer with the same clip names.
## Null if the body isn't there. A part that isn't there is left out, with a warning.
static func person(look: Dictionary) -> Node3D:
	if _data.is_empty():
		var read: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA))
		_data = read if read is Dictionary else {}
	var base := String(look.get("base", "m"))
	var info: Dictionary = _data.get(base, {})
	var model := _scene(DIR + base + "/body.glb")
	if model == null or info.is_empty():
		push_warning("Look: no body '%s'" % base)
		return null
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var body: MeshInstance3D = sk.find_children("*", "MeshInstance3D", true, false)[0]
	var names: Array[String] = []
	var wear: Dictionary = look.get("wear", {})
	for slot in wear:
		names.append("%s_%s" % [slot, wear[slot][0]])
	if look.get("hair", "") != "":
		names.append("hair_" + look.hair)
	names.append_array(["face_eyes", "face_lashes", "brow_" + look.get("brow", "01")])
	var sole := 0.0
	var hidden := {}  # the body's points that clothes lie over
	for n in names:
		var part: Variant = info.parts.get(n)
		var mi := _part(DIR + base + "/" + n + ".glb") if part != null else null
		if mi == null:
			push_warning("Look: no part '%s'" % n)
			continue
		mi.name = n
		mi.material_override = _material(n, part, look)
		sk.add_child(mi)  # every part has the same bones in the same order, so its skin fits
		mi.skeleton = NodePath("..")
		sole = maxf(sole, part.get("sole", 0.0))
		var under := Marshalls.base64_to_raw(part.get("hides", ""))
		for i in under.size() * 8:
			if under[i >> 3] >> (i & 7) & 1:
				hidden[i] = true
	for mi: MeshInstance3D in sk.find_children("*", "MeshInstance3D", true, false):
		for s in look.get("sliders", {}):
			var i := mi.find_blend_shape_by_name(s)
			if i >= 0:
				mi.set_blend_shape_value(i, look.sliders[s])
	body.material_override = _skin(base, look)
	settle(sk, body, hidden)
	var k: float = clampf(look.get("height", info.height), 1.55, 1.95) / info.height
	model.scale = Vector3.ONE * k
	model.position.y = sole * k
	return _holder(model, CLIPS % base)

## Melts the sliders into the meshes and joins the body's regions into one surface, without
## what lies under clothes, so skin never pokes through them. There is no mesh to read back
## with --headless: there the sliders stay live.
static func settle(sk: Skeleton3D, body: MeshInstance3D, hidden: Dictionary) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for mi: MeshInstance3D in sk.find_children("*", "MeshInstance3D", true, false):
		var src := mi.mesh
		var flat: ArrayMesh = mi.bake_mesh_from_current_blend_shape_mix() if mi.get_blend_shape_count() > 0 else src
		if flat == null or flat.get_surface_count() != src.get_surface_count():
			push_warning("Look: could not bake '%s', its sliders stay live" % mi.name)
			continue
		mi.mesh = join(flat, hidden if mi == body else {})

## One surface out of all of a mesh's, which wear the same material, without the triangles
## whose three points are all hidden. A point's number is in its second UV (0..4095).
static func join(mesh: ArrayMesh, hidden := {}) -> ArrayMesh:
	var all := []
	all.resize(Mesh.ARRAY_MAX)
	var index := PackedInt32Array()
	var count := 0
	for s in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(s)
		var tris: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var out_of_sight := PackedByteArray()
		out_of_sight.resize(a[Mesh.ARRAY_VERTEX].size())
		if not hidden.is_empty() and a[Mesh.ARRAY_TEX_UV2] != null:
			for v in out_of_sight.size():
				out_of_sight[v] = int(hidden.has(int(a[Mesh.ARRAY_TEX_UV2][v].x * 4096.0)))
		for i in range(0, tris.size(), 3):
			if not (out_of_sight[tris[i]] and out_of_sight[tris[i + 1]] and out_of_sight[tris[i + 2]]):
				for k in 3:
					index.append(tris[i + k] + count)
		count += a[Mesh.ARRAY_VERTEX].size()
		for kind in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
			if a[kind] == null:
				continue
			if all[kind] == null:
				all[kind] = a[kind]
			else:
				all[kind].append_array(a[kind])
	all[Mesh.ARRAY_INDEX] = index
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, all)
	return out

# ---------------------------------------------------------------- the trial crowd

## Whether --look=crowd is on and there is somebody to show.
static func has_trial() -> bool:
	if not _trial_read:
		_trial_read = true
		if DirAccess.dir_exists_absolute(TRIAL):
			for f in DirAccess.get_files_at(TRIAL):
				if f.ends_with(".glb.import"):
					_trial.append(f.trim_suffix(".import"))
	return not _trial.is_empty()

## The trial person number `i`, going round, of a height in meters.
static func trial(i: int, height: float) -> Node3D:
	var file: String = _trial[i % _trial.size()]
	var model := _scene(TRIAL + file)
	if model == null:
		return null
	var high: float = model.find_children("*", "MeshInstance3D", true, false)[0].mesh.get_aabb().size.y
	model.scale = Vector3.ONE * height / high
	return _holder(model, TRIAL + ("rb_f.res" if file.begins_with("Female") else "rb_m.res"))

# ---------------------------------------------------------------- pieces

static func _scene(path: String) -> Node3D:
	var s := load(path) as PackedScene if ResourceLoader.exists(path) else null
	return s.instantiate() as Node3D if s else null

static func _part(path: String) -> MeshInstance3D:
	var scene := _scene(path)
	if scene == null:
		return null
	var mi: MeshInstance3D = scene.find_children("*", "MeshInstance3D", true, false)[0]
	mi.owner = null
	mi.get_parent().remove_child(mi)
	scene.free()
	return mi

static func _holder(model: Node3D, clips: String) -> Node3D:
	var holder := Node3D.new()
	holder.add_child(model)
	holder.add_child(Art.contact_shadow())
	var ap := AnimationPlayer.new()
	model.add_child(ap)
	ap.root_node = NodePath("..")
	var lib := load(clips) as AnimationLibrary if ResourceLoader.exists(clips) else null
	if lib:
		ap.add_animation_library("", lib)
	return holder

static func _pic(n: String) -> Texture2D:
	for ext in [".jpg", ".png"]:
		if ResourceLoader.exists(DIR + "tex/" + n + ext):
			return load(DIR + "tex/" + n + ext)
	push_warning("Look: no picture '%s'" % n)
	return null

static func _skin(base: String, look: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/skin.gdshader")
	m.set_shader_parameter("skin", _pic("skin_%s_%d" % [base, look.get("skin", 2)]))
	m.set_shader_parameter("scalp", _pic("scalp_" + base))
	m.set_shader_parameter("tone", Color(look.get("tone", "ffffff")))
	m.set_shader_parameter("hair", Color(look.get("hair_color", "2a1c15")))
	m.set_shader_parameter("roots", 0.9 if look.get("hair", "") != "" else 0.0)
	return m

static func _material(n: String, part: Dictionary, look: Dictionary) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.roughness = 0.9
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var slot := n.get_slice("_", 0)
	if n == "face_eyes":
		m.albedo_texture = _pic("eye_" + look.get("eyes", "brown"))
		m.roughness = 0.15
	elif slot == "hair":
		m.albedo_texture = _pic(part.own)
		# A little gray in the color: pure dye times shaded strands looks far too bright and red.
		var dye := Color(look.get("hair_color", "2a1c15"))
		var gray := dye.get_luminance()
		m.albedo_color = dye.lerp(Color(gray, gray, gray).linear_to_srgb(), 0.25)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.6
	elif slot == "brow" or n == "face_lashes":
		m.albedo_texture = _pic(part.own)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	else:
		var color := String(look.wear[slot][1])
		if color == "" and part.has("own"):
			m.albedo_texture = _pic(part.own)
		else:
			m.albedo_texture = _pic(part.tint) if part.has("tint") else null
			m.albedo_color = Color(color if color != "" else "9a9a9a")
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		if slot == "shoe":
			m.roughness = 0.6
	if part.has("bumps"):
		m.normal_enabled = true
		m.normal_texture = _pic(part.bumps)
	return m
