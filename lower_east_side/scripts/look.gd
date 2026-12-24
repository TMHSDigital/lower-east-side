extends RefCounted
## Puts a person together from fitted parts that share one skeleton: a body, clothes, hair,
## eyes, lashes and brows (assets/people/player, made from MakeHuman's CC0 parts). What each
## part covers and which pictures it wears is in data/people.json.
##
## Art.player() uses it for the player. All other people are still mannequins; the debug
## switch --look=crowd (debug_tools.gd) puts trial people on the pedestrians.
##
## A look is a plain dictionary:
##   base     "m": which skeleton and set of fitted parts
##   height   meters, 1.55 to 1.95: the whole person is scaled evenly
##   skin, tone, eyes, hair, hair_color, brow
##   sliders  {name: 0..1}, the blend shapes, which have the same names on every part
##   wear     {slot: [part, color]}; an empty color means the garment's own picture

const Art := preload("res://scripts/art.gd")
const FigureShadow := preload("res://scripts/figure_shadow.gd")
const DIR := "res://assets/people/player/"
const CLIPS := "res://assets/anims/actions_player_%s.res"
const DATA := "res://data/people.json"

## The look of a player who never chose one.
const DEFAULT := {"base": "m", "height": 1.8, "skin": 2, "tone": "ffffff", "eyes": "brown", "hair": "short04",
	"hair_color": "2a1c15", "brow": "01", "sliders": {"nose-wide": 0.3, "body-strong": 0.4, "jaw-wide": 0.3},
	"wear": {"top": ["jacket", ""], "bot": ["jeans", ""], "shoe": ["boots", ""]}}

## How fast each gait goes over the ground without sliding, in m/s, for a figure of the size
## it was made in (1.73 m), and the speed from which the next one takes over.
const GAITS := [[&"walk", 1.2, 2.2], [&"run", 5.9, 6.6], [&"sprint", 8.2, INF]]
const STILL := 0.5  # m/s below which somebody stands
## A seated person: the cab's floor above the road and its height inside (every car is the same
## make, 4.4 m long), and how low and how high the sitting clip reaches, for a size of 1.
const CAB_FLOOR := 0.62
const CAB_ROOM := 1.32
const SIT_LOW := -0.05
const SIT_HIGH := 1.4

## People to try the crowd's speed with (Microsoft Rocketbox). The files are for testing only
## and not part of the game yet, so none may be there: then the pedestrians stay as they are.
const TRIAL := "res://assets/people/trial/"

static var _data := {}
static var _trial: Array = []
static var _trial_read := false
static var _asked := "?"

## The hairstyles that fit under a hat; any other is drawn as the first of them with one on.
const UNDER_HAT: Array[String] = ["short04"]
const SKINS := 9  # for each body: 1 to 3 young, 4 to 6 middle-aged, 7 to 9 old
const EYES: Array[String] = ["brown", "brownlight", "green", "bluegreen", "blue", "lightblue", "deepblue", "ice", "grey"]
const LOW := 1.55  # meters: the shortest and...
const HIGH := 1.95  # ...the tallest somebody can be
## Every slider, 0 to 1. The first eight pairs are two ends of one slider on screen.
const SLIDERS: Array[String] = ["body-lean", "body-heavy", "nose-narrow", "nose-wide", "jaw-narrow", "jaw-wide",
	"eyes-small", "eyes-big", "brow-down", "brow-up", "body-strong", "body-belly", "body-shoulders",
	"features-1", "features-2", "features-3", "face-age", "face-round", "face-square", "nose-long", "nose-hump",
	"chin-long", "cheeks-full", "cheekbones", "lips-full", "mouth-wide", "ears-big"]

## What the debug switch --look asks for: "" (nothing) or "crowd".
static func asked() -> String:
	if _asked == "?":
		_asked = str(load("res://scripts/debug/debug_tools.gd").read_switches().get("--look", ""))
	return _asked

## data/people.json, read once: for each body its height and its parts.
static func data() -> Dictionary:
	if _data.is_empty():
		var read: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA))
		_data = read if read is Dictionary else {}
	return _data

# ---------------------------------------------------------------- saved looks

## A look that person() can build out of anything a save may hold: each value that makes no
## sense becomes the default's, and the others stay.
static func clean(raw: Variant) -> Dictionary:
	var d: Dictionary = raw if raw is Dictionary else {}
	var out := DEFAULT.duplicate(true)
	if d.get("base") is String and data().has(d.base):
		out.base = d.base
	if _number(d.get("height")):
		out.height = hundredth(clampf(float(d.height), LOW, HIGH))
	if _number(d.get("skin")) and d.skin >= 1 and d.skin <= SKINS:
		out.skin = int(d.skin)
	for key in ["tone", "hair_color"]:
		if _color(d.get(key)):
			out[key] = d[key]
	if d.get("eyes") is String and d.eyes in EYES:
		out.eyes = d.eyes
	if d.get("hair") is String and (d.hair == "" or has_part(out.base, "hair_" + d.hair)):
		out.hair = d.hair
	if d.get("brow") is String and has_part(out.base, "brow_" + d.brow):
		out.brow = d.brow
	if d.get("sliders") is Dictionary:
		out.sliders = {}
		for s in d.sliders:
			if s in SLIDERS and _number(d.sliders[s]) and d.sliders[s] >= 0.005:
				out.sliders[s] = hundredth(minf(float(d.sliders[s]), 1.0))
	if d.get("wear") is Dictionary:
		var wear := {}
		for slot in ["top", "bot", "all", "shoe", "hat"]:
			var on: Variant = d.wear.get(slot)
			if on is Array and on.size() == 2 and on[0] is String and has_part(out.base, "%s_%s" % [slot, on[0]]):
				wear[slot] = [on[0], on[1] if _color(on[1]) else ""]
		if wear.has("all"):  # one piece instead of a top and pants
			wear.erase("top")
			wear.erase("bot")
		for slot in ["shoe"] if wear.has("all") else ["top", "bot", "shoe"]:
			if not wear.has(slot):
				wear[slot] = DEFAULT.wear[slot].duplicate()
		out.wear = wear
	return out

## The clothes owned, from a save: part -> the colors of it ("" is its own picture). What the
## person wears is always among them.
static func clean_closet(raw: Variant, look: Dictionary) -> Dictionary:
	var out := {}
	if raw is Dictionary:
		for part in raw:
			if part is String and part.get_slice("_", 0) in ["top", "bot", "all", "shoe", "hat"] and has_part("m", part) and raw[part] is Array:
				var colors: Array = []
				for c in raw[part]:
					if (c is String and c == "" or _color(c)) and not c in colors:
						colors.append(c)
				if not colors.is_empty():
					out[part] = colors
	for slot in look.wear:
		var part := "%s_%s" % [slot, look.wear[slot][0]]
		if not out.has(part):
			out[part] = []
		if not look.wear[slot][1] in out[part]:
			out[part].append(look.wear[slot][1])
	return out

static func has_part(base: String, part: String) -> bool:
	return data().get(base, {}).get("parts", {}).has(part)

## Heights and sliders are whole hundredths, rounded so that a save gives back the same number
## (snappedf() can be off in the last digit).
static func hundredth(v: float) -> float:
	return roundf(v * 100.0) / 100.0

static func _number(v: Variant) -> bool:
	return typeof(v) in [TYPE_INT, TYPE_FLOAT] and is_finite(v)

static func _color(v: Variant) -> bool:
	return v is String and v.length() == 6 and v.is_valid_hex_number()

# ---------------------------------------------------------------- building

## The person, facing +z with the soles on the floor, in the same kind of holder as
## Art.person(): the model, a "ContactShadow" and an AnimationPlayer with the same clip names.
## Null if the body isn't there. A part that isn't there is left out, with a warning.
## With `live` the sliders can still be moved (the creator); otherwise they are baked in.
static func person(look: Dictionary, live := false) -> Node3D:
	var ahead := _coming.map(func(file): return ResourceLoader.load_threaded_get(file))  # held until the end
	_coming.clear()
	var base := String(look.get("base", "m"))
	var info: Dictionary = data().get(base, {})
	var model := _scene(DIR + base + "/body.glb")
	if model == null or info.is_empty():
		push_warning("Look: no body '%s'" % base)
		return null
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var body: MeshInstance3D = sk.find_children("*", "MeshInstance3D", true, false)[0]
	var sole := 0.0
	for n in parts_of(look):
		var part: Variant = info.parts.get(n)
		var mi := _part(DIR + base + "/" + n + ".glb") if part != null else null
		if mi == null:
			push_warning("Look: no part '%s'" % n)
			continue
		mi.name = n
		sk.add_child(mi)  # every part has the same bones in the same order, so its skin fits
		mi.skeleton = NodePath("..")
		sole = maxf(sole, part.get("sole", 0.0))
	body.name = "body"
	_paint(sk, look, live)
	_shape(sk, look)
	if not live:
		settle(sk, body, _hidden(look))
	model.set_meta("sole", sole)
	_scale(model, look)
	var holder := _holder(model, CLIPS % base)
	if live:
		holder.set_meta("look", look.duplicate(true))
	return holder

## Changes a live person() in place, which is quick enough for a slider being dragged. False
## if the new look has other parts: then it takes a new person().
static func restyle(holder: Node3D, look: Dictionary) -> bool:
	var was: Dictionary = holder.get_meta("look", {})
	if was.is_empty() or was.base != look.base or parts_of(was) != parts_of(look):
		return false
	var model: Node3D = holder.get_child(0)
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	if ["skin", "tone", "eyes", "hair_color", "wear"].any(func(key): return was[key] != look[key]):
		_paint(sk, look, true)
	_shape(sk, look)
	_scale(model, look)
	holder.set_meta("look", look.duplicate(true))
	return true

## The parts a look is made of, besides the body.
static func parts_of(look: Dictionary) -> Array[String]:
	var names: Array[String] = []
	var wear: Dictionary = look.get("wear", {})
	for slot in ["top", "bot", "all", "shoe", "hat"]:
		if wear.has(slot):
			names.append("%s_%s" % [slot, wear[slot][0]])
	var hair := String(look.get("hair", ""))
	if hair != "" and wear.has("hat") and not hair in UNDER_HAT:
		hair = UNDER_HAT[0]
	if hair != "":
		names.append("hair_" + hair)
	names.append_array(["face_eyes", "face_lashes", "brow_" + String(look.get("brow", "01"))])
	return names

static var _coming: Array[String] = []  # files being read ahead

## Starts reading a look's files in the background, for a person() of it that comes soon.
static func fetch(look: Dictionary) -> void:
	var info: Dictionary = data().get(look.base, {})
	if info.is_empty():
		return
	var files: Array[String] = [DIR + look.base + "/body.glb", CLIPS % look.base]
	var pics: Array = ["skin_%s_%d" % [look.base, look.skin], "scalp_" + look.base, "eye_" + look.eyes]
	for n in parts_of(look):
		if not info.parts.has(n):
			continue
		var part: Dictionary = info.parts[n]
		files.append(DIR + look.base + "/" + n + ".glb")
		var dyed: bool = n.get_slice("_", 0) in look.wear and look.wear[n.get_slice("_", 0)][1] != ""
		for key in ["tint" if dyed else "own", "bumps"]:
			if part.has(key):
				pics.append(part[key])
	for pic in pics:
		for ext in [".jpg", ".png"]:
			if ResourceLoader.exists(DIR + "tex/" + pic + ext):
				files.append(DIR + "tex/" + pic + ext)
	for file in files:
		if not file in _coming and ResourceLoader.exists(file) and ResourceLoader.load_threaded_request(file) == OK:
			_coming.append(file)

## The numbers of the body's points that the clothes lie over.
static func _hidden(look: Dictionary) -> Dictionary:
	var hidden := {}
	var parts: Dictionary = data().get(look.get("base", "m"), {}).get("parts", {})
	for n in parts_of(look):
		var under := Marshalls.base64_to_raw(parts.get(n, {}).get("hides", ""))
		for i in under.size() * 8:
			if under[i >> 3] >> (i & 7) & 1:
				hidden[i] = true
	return hidden

static func _paint(sk: Skeleton3D, look: Dictionary, live: bool) -> void:
	var base := String(look.get("base", "m"))
	for mi: MeshInstance3D in sk.find_children("*", "MeshInstance3D", true, false):
		if mi.name != &"body":
			mi.material_override = _material(mi.name, data()[base].parts[String(mi.name)], look)
			continue
		var skin := _skin(base, look)
		if live:  # settle() takes these points out of the mesh; here the shader leaves them out
			var dots := PackedByteArray()
			dots.resize(4096)
			for i in _hidden(look):
				dots[i] = 255
			skin.set_shader_parameter("hidden", ImageTexture.create_from_image(Image.create_from_data(4096, 1, false, Image.FORMAT_R8, dots)))
		mi.material_override = skin

static func _shape(sk: Skeleton3D, look: Dictionary) -> void:
	var on: Dictionary = look.get("sliders", {})
	for mi: MeshInstance3D in sk.find_children("*", "MeshInstance3D", true, false):
		for i in mi.get_blend_shape_count():
			mi.set_blend_shape_value(i, on.get(String(mi.mesh.get_blend_shape_name(i)), 0.0))

static func _scale(model: Node3D, look: Dictionary) -> void:
	var tall: float = data()[look.get("base", "m")].height
	var k: float = clampf(look.get("height", tall), LOW, HIGH) / tall
	model.scale = Vector3.ONE * k
	model.position.y = model.get_meta("sole") * k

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

# ---------------------------------------------------------------- moving

## Stands, walks, runs or sprints by how fast the person goes (m/s), the feet keeping up with
## the ground. `ready_to_fight` picks the stance for standing still. Leaves a punch or a fall
## that is still playing alone, as Art.animate() does, which takes over for a mannequin.
static func move(holder: Node, speed: float, ready_to_fight := false) -> void:
	var ap := Art.anim_player(holder)
	if ap == null:
		return
	if not ap.has_animation(&"idle_fight"):
		Art.animate(holder, speed > STILL, clampf(speed / 6.0, 0.7, 1.4) if speed > STILL else 1.0)
		return
	var now := ap.current_animation
	if ap.is_playing() and now != "" and ap.get_animation(now).loop_mode == Animation.LOOP_NONE:
		return
	var want: StringName = &"idle_fight" if ready_to_fight else &"idle"
	var rate := 1.0
	if speed > STILL:
		for gait in GAITS:
			want = gait[0]
			rate = clampf(speed / (gait[1] * size_of(holder)), 0.5, 2.0)
			if speed < gait[2]:
				break
	if now != want:
		var in_step := now in ["walk", "run", "sprint"] and speed > STILL
		var phase := ap.current_animation_position / ap.current_animation_length if in_step else 0.0
		ap.play(want, 0.2)
		if in_step:
			ap.seek(phase * ap.current_animation_length)  # the same foot goes on
	ap.speed_scale = rate

## How large the person is drawn against the size they were made in.
static func size_of(holder: Node) -> float:
	return (holder.get_child(0) as Node3D).scale.y

## Puts the person behind the wheel: feet on the cab's floor, head under its roof, whoever they
## are. `seat` is the height of the car's seat point, where the holder is.
static func sit(holder: Node3D, seat: float) -> void:
	var size := size_of(holder)
	var k := minf(1.0, CAB_ROOM / ((SIT_HIGH - SIT_LOW) * size))
	holder.scale = Vector3.ONE * k
	holder.position.y = CAB_FLOOR - seat - SIT_LOW * size * k
	Art.play(holder, &"sit_drive", 1.0, 0.0)

static func stand(holder: Node3D) -> void:
	holder.scale = Vector3.ONE
	holder.position.y = 0.0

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
	var shadow := Art.contact_shadow()
	shadow.set_script(FigureShadow)
	shadow.setup(model.find_children("*", "Skeleton3D", true, false)[0])
	holder.add_child(shadow)
	var ap := AnimationPlayer.new()
	model.add_child(ap)
	ap.root_node = NodePath("..")
	var lib := load(clips) as AnimationLibrary if ResourceLoader.exists(clips) else null
	if lib:
		ap.add_animation_library("", lib)
		ap.play(&"idle")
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

## The brows go with the hair: a little darker than light hair, and brown under dyed hair.
static func brow_color(hair: Color) -> Color:
	if hair.s > 0.3 and hair.h > 0.45 and hair.h < 0.95:
		return Color("2a1c15")
	return hair.lerp(Color("3a2a20"), clampf(hair.get_luminance() * 1.2, 0.0, 0.55))

static func _material(n: String, part: Dictionary, look: Dictionary) -> Material:
	var slot := n.get_slice("_", 0)
	if look.get("wear", {}).has(slot):
		return _cloth(slot, part, String(look.wear[slot][1]))
	if slot == "brow":
		var brow := ShaderMaterial.new()
		brow.shader = load("res://shaders/brow.gdshader")
		brow.set_shader_parameter("pic", _pic(part.own))
		brow.set_shader_parameter("color", brow_color(Color(look.get("hair_color", "2a1c15"))))
		return brow
	var m := StandardMaterial3D.new()
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if n == "face_eyes":
		m.albedo_texture = _pic("eye_" + look.get("eyes", "brown"))
		m.albedo_color = Color(0.74, 0.73, 0.72)  # no lids shade them, so they would glow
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
	else:  # lashes
		m.albedo_texture = _pic(part.own)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if part.has("bumps"):
		m.normal_enabled = true
		m.normal_texture = _pic(part.bumps)
	return m

## A garment in a color, or in its own picture when the color is empty.
static func _cloth(slot: String, part: Dictionary, color: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/cloth.gdshader")
	if color == "" and part.has("own"):
		m.set_shader_parameter("pic", _pic(part.own))
	else:
		m.set_shader_parameter("pic", _pic(part.tint) if part.has("tint") else null)
		m.set_shader_parameter("color", Color(color if color != "" else "9a9a9a"))
	if part.has("bumps"):
		m.set_shader_parameter("bumps", _pic(part.bumps))
	m.set_shader_parameter("rough", 0.6 if slot == "shoe" else 0.9)
	if slot == "hat":
		m.set_shader_parameter("push", 0.004)  # or the hair comes through it
	return m

## One part on its own, in a color ("" for its own picture), for a picture of it.
static func alone(base: String, part: String, color: String) -> MeshInstance3D:
	if not has_part(base, part):
		return null
	var mi := _part(DIR + base + "/" + part + ".glb")
	if mi == null:
		return null
	var slot := part.get_slice("_", 0)
	mi.material_override = _material(part, data()[base].parts[part], {"wear": {slot: [part, color]} if not slot in ["hair", "brow"] else {}, "hair_color": "6b4226"})
	return mi

static var _points := {}  # base -> {point's number: [where it is, {slider: how far it moves it}]}

## Where one of the body's points is in the world now, on the head of a live person().
static func point_of(holder: Node3D, look: Dictionary, id: int) -> Vector3:
	var sk: Skeleton3D = holder.get_child(0).find_children("*", "Skeleton3D", true, false)[0]
	var key := "%s%d" % [look.base, id]
	if not _points.has(key):
		_points[key] = _read_point(sk.get_node("body"), id)
	var at: Vector3 = _points[key][0]
	for s in look.sliders:
		at += _points[key][1].get(s, Vector3.ZERO) * look.sliders[s]
	var head := sk.find_bone("head")
	return sk.global_transform * (sk.get_bone_global_pose(head) * (sk.get_bone_global_rest(head).affine_inverse() * at))

static func _read_point(body: MeshInstance3D, id: int) -> Array:
	var mesh: ArrayMesh = body.mesh
	for s in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(s)
		for v in a[Mesh.ARRAY_VERTEX].size():
			if int(a[Mesh.ARRAY_TEX_UV2][v].x * 4096.0) != id:
				continue
			var at: Vector3 = a[Mesh.ARRAY_VERTEX][v]
			var moves := {}
			var shapes := mesh.surface_get_blend_shape_arrays(s)
			for i in shapes.size():
				# Imported meshes keep where a point goes, not how far it moves.
				var to: Vector3 = shapes[i][Mesh.ARRAY_VERTEX][v]
				moves[String(mesh.get_blend_shape_name(i))] = to - at if mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED else to
			return [at, moves]
	return [Vector3(0, 1.6, 0.13), {}]
