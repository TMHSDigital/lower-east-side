class_name Art
extends RefCounted
## Loads the optional art, sound and font files under res://assets.
## Every lookup falls back to plain colours or silence, so the game runs without them.

const TEX := "res://assets/tex/"
const SFX := "res://assets/sfx/"

static func res(path: String) -> Resource:
	if ResourceLoader.exists(path):
		return load(path)
	return null

static func first(paths: Array) -> Resource:
	for p in paths:
		var r := res(p)
		if r:
			return r
	return null

static func facade_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/facade.gdshader")
	var b := first([TEX + "brick_color.jpg", TEX + "brick_color.png"])
	if b:
		m.set_shader_parameter("brick_tex", b)
		m.set_shader_parameter("has_brick", true)
	var n := first([TEX + "brick_normal.jpg", TEX + "brick_normal.png"])
	if n:
		m.set_shader_parameter("brick_nrm", n)
		m.set_shader_parameter("has_brick_nrm", true)
	return m

static func street_material(vertex_color: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/street.gdshader")
	m.set_shader_parameter("use_vertex_color", vertex_color)
	var a := first([TEX + "asphalt_color.jpg", TEX + "asphalt_color.png"])
	if a:
		m.set_shader_parameter("asphalt_tex", a)
		m.set_shader_parameter("has_asphalt", true)
	var c := first([TEX + "concrete_color.jpg", TEX + "concrete_color.png"])
	if c:
		m.set_shader_parameter("concrete_tex", c)
		m.set_shader_parameter("has_concrete", true)
	return m

static func apply_sky(env: Environment) -> bool:
	var t := first(["res://assets/sky/sky.hdr", "res://assets/sky/sky.exr", "res://assets/sky/sky.jpg"])
	if t == null:
		return false
	var pm := PanoramaSkyMaterial.new()
	pm.panorama = t
	pm.energy_multiplier = 0.85
	# Keep the clouds: fog should haze buildings, not wash out the sky.
	env.fog_sky_affect = 0.25
	env.sky.sky_material = pm
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.6
	env.ambient_light_energy = 0.45
	return true

static func car_model() -> Node3D:
	# Any .glb dropped in assets/cars is used, picked at random.
	var dir := DirAccess.open("res://assets/cars")
	if dir == null:
		return null
	var files: Array = []
	for f in dir.get_files():
		var f2 := f.trim_suffix(".import").trim_suffix(".remap")
		if f2.ends_with(".glb") or f2.ends_with(".gltf"):
			if not files.has(f2):
				files.append(f2)
	if files.is_empty():
		return null
	var scene: PackedScene = res("res://assets/cars/" + files[randi() % files.size()])
	return scene.instantiate() if scene else null

static func fit(node: Node3D, length: float) -> void:
	# Scale a model so its longest horizontal side is `length` metres and it sits on y 0.
	var box := _aabb(node, Transform3D.IDENTITY)
	if box.size == Vector3.ZERO:
		return
	var long: float = max(box.size.x, box.size.z)
	var s: float = length / long
	node.scale = Vector3.ONE * s
	if box.size.x > box.size.z:
		node.rotation.y = PI / 2  # put the long side on local Z
	node.position.y = -box.position.y * s

static func _aabb(n: Node, xf: Transform3D) -> AABB:
	var out := AABB()
	var first_box := true
	var here := xf
	if n is Node3D:
		here = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var b: AABB = here * (n as MeshInstance3D).mesh.get_aabb()
		out = b
		first_box = false
	for c in n.get_children():
		var cb := _aabb(c, here)
		if cb.size != Vector3.ZERO:
			out = cb if first_box else out.merge(cb)
			first_box = false
	return out

## Plays assets/sfx/<name>.ogg (or .wav) once, if the file is there.
static func sfx(tree: SceneTree, name: String, volume_db := 0.0) -> void:
	var stream: AudioStream = first([SFX + name + ".ogg", SFX + name + ".wav"])
	if stream == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = volume_db
	tree.root.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)

static func font(bold := false) -> Font:
	return res("res://assets/fonts/AtkinsonHyperlegible-Bold.ttf" if bold else "res://assets/fonts/AtkinsonHyperlegible-Regular.ttf")

static func display_font() -> Font:
	return res("res://assets/fonts/LeagueGothic.ttf")

# ---------------------------------------------------------------- characters

static func person(tints: Dictionary, height := 1.8) -> Node3D:
	## Rigged humanoid from assets/chars/mannequiny.glb (GDQuest Open 3D Mannequin, CC-BY 4.0),
	## recoloured per role. tints maps the model's material names (Blanco, Azul, Negro) to colours.
	var scene: PackedScene = res("res://assets/chars/mannequiny.glb")
	if scene == null:
		return null
	var model := scene.instantiate() as Node3D
	var holder := Node3D.new()
	holder.add_child(model)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		for i in m.mesh.get_surface_count():
			var src := m.mesh.surface_get_material(i)
			var key := src.resource_name if src else ""
			if tints.has(key):
				var mat := StandardMaterial3D.new()
				mat.albedo_color = tints[key]
				mat.roughness = 0.8
				m.set_surface_override_material(i, mat)
	var box := _aabb(holder, Transform3D.IDENTITY)
	if box.size.y > 0.01:
		var s := height / box.size.y
		model.scale = Vector3.ONE * s
		model.position.y = -box.position.y * s
	holder.add_child(contact_shadow())
	var ap := anim_player(holder)
	if ap:
		_add_actions(ap)
		for n in ap.get_animation_list():
			if n.ends_with("idle") or n.ends_with("run"):
				ap.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	return holder

## The player in the look they chose (look.gd): the same kind of holder as person(), with the
## same clip names. If the figure can't be built, the mannequin stands in for it.
static func player(look: Dictionary) -> Node3D:
	var Look := load("res://scripts/look.gd")
	var figure: Node3D = Look.person(look)
	if figure == null:
		push_warning("Art.player: no figure for this look; showing the mannequin")
		figure = person({"Azul": Color(0.42, 0.38, 0.3), "Blanco": Color(0.85, 0.45, 0.12), "Negro": Color(0.1, 0.1, 0.11)})
	return figure

## A soft contact shadow to go under a person's feet, so characters stay grounded even where
## the directional shadow map is too coarse to show a thin figure.
static func contact_shadow() -> MeshInstance3D:
	# A flat, unlit quad rather than a Decal: decals were too faint on the PC renderer.
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.95))
	g.set_color(1, Color(0, 0, 0, 0))
	g.add_point(0.45, Color(0, 0, 0, 0.85))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 64
	gt.height = 64
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.albedo_texture = gt
	bm.albedo_color = Color(1, 1, 1, 1)
	bm.render_priority = -1
	var pm := PlaneMesh.new()
	pm.size = Vector2(0.7, 0.7)
	pm.material = bm
	var blob := MeshInstance3D.new()
	blob.mesh = pm
	blob.position.y = 0.025
	blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	blob.name = "ContactShadow"
	return blob

## The fighting, gun, fall and car animations (assets/anims/actions.res, retargeted from
## Quaternius' Universal Animation Library by assets/anims/retarget_anims.gd), added to
## the mannequin's own library. Every person shares that library, so this runs once.
## punch_3 is the mannequin's own fight_punch, so a three-hit combo ends on a different swing.
static func _add_actions(ap: AnimationPlayer) -> void:
	if not ap.has_animation_library(""):
		return
	var lib := ap.get_animation_library("")
	if lib.has_animation("punch_1"):
		return
	var actions := res("res://assets/anims/actions.res") as AnimationLibrary
	if actions:
		for n in actions.get_animation_list():
			lib.add_animation(n, actions.get_animation(n))
	if lib.has_animation("fight_punch") and not lib.has_animation("punch_3"):
		lib.add_animation("punch_3", lib.get_animation("fight_punch"))

static func anim_player(n: Node) -> AnimationPlayer:
	var found := n.find_children("*", "AnimationPlayer", true, false)
	return found[0] if not found.is_empty() else null

## Plays one of a person's animations by name (idle, walk, run, punch_1..3, swing_1..2,
## block, hit, fall_ko, get_up, fall_dead, pistol_idle/aim/fire/reload, car_enter,
## car_exit, sit_drive), blending from the current one over `blend` seconds.
## A one-shot asked for again while it plays starts over, so repeated punches land.
## An unknown name is a warning, not a crash, so a missing clip never stops the game.
static func play(holder: Node, anim: StringName, speed := 1.0, blend := 0.15) -> void:
	var ap := anim_player(holder)
	if ap == null:
		return
	if not ap.has_animation(anim):
		push_warning("Art.play: no animation '%s'" % anim)
		return
	ap.speed_scale = 1.0
	var again := ap.current_animation == String(anim) and ap.get_animation(anim).loop_mode == Animation.LOOP_NONE
	ap.play(anim, blend, speed)
	if again:
		ap.seek(0.0, true)

## Idle or run by whether the person moves. Leaves a one-shot (a punch, a fall) that is
## still playing alone, so movement code can call this every frame without cutting it off.
static func animate(holder: Node, moving: bool, speed_scale := 1.0) -> void:
	var ap := anim_player(holder)
	if ap == null:
		return
	if ap.is_playing() and ap.current_animation != "" and ap.get_animation(ap.current_animation).loop_mode == Animation.LOOP_NONE:
		return
	var want := "run" if moving else "idle"
	if not ap.has_animation(want):
		return
	if ap.current_animation != want:
		ap.play(want, 0.2)
	ap.speed_scale = speed_scale

# ---------------------------------------------------------------- simple props
# Built from primitives so they need no downloads. Local +Z faces the street.

static func _box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, rough := 0.8, metal := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	b.material = m
	mi.mesh = b
	mi.position = pos
	parent.add_child(mi)
	return mi

static func card_table() -> Node3D:
	var n := Node3D.new()
	# Folding table on a milk crate, three cards face down, a cardboard box for a seat.
	_box(n, Vector3(0.9, 0.035, 0.55), Vector3(0, 0.72, 0), Color(0.12, 0.3, 0.16))
	for x in [-0.4, 0.4]:
		for z in [-0.23, 0.23]:
			_box(n, Vector3(0.03, 0.72, 0.03), Vector3(x, 0.36, z), Color(0.2, 0.2, 0.2), 0.4, 0.6)
	for i in 3:
		var c := _box(n, Vector3(0.09, 0.005, 0.13), Vector3(-0.15 + i * 0.15, 0.742, 0.05), Color(0.85, 0.15, 0.15) if i == 1 else Color(0.9, 0.9, 0.88))
		c.rotation.y = (i - 1) * 0.15
	_box(n, Vector3(0.42, 0.32, 0.42), Vector3(-0.8, 0.16, -0.4), Color(0.15, 0.3, 0.6), 0.6)
	_box(n, Vector3(0.5, 0.45, 0.4), Vector3(0.75, 0.225, -0.3), Color(0.55, 0.42, 0.26), 0.95)
	return n

static func stoop_dice() -> Node3D:
	var n := Node3D.new()
	# A brownstone stoop of three steps, two dice on the sidewalk in front of it,
	# and a milk crate to lean on.
	for i in 3:
		var depth := 1.2 - i * 0.35
		_box(n, Vector3(1.6, 0.18, depth), Vector3(0, 0.09 + i * 0.18, -0.4 - (1.2 - depth) * 0.5), Color(0.42, 0.27, 0.2), 0.95)
	for d in [[Vector3(-0.15, 0.06, 0.55), 0.3], [Vector3(0.12, 0.06, 0.65), -0.5]]:
		var die := _box(n, Vector3(0.12, 0.12, 0.12), d[0], Color(0.95, 0.94, 0.9), 0.4)
		die.rotation.y = d[1]
	_box(n, Vector3(0.4, 0.3, 0.4), Vector3(-0.75, 0.15, 0.35), Color(0.2, 0.45, 0.25), 0.6)
	return n

## The middle of a model's roof, in relative_to's space: the average of its highest
## vertices (within 5 cm of the top).
static func roof_point(model: Node3D, relative_to: Node3D) -> Vector3:
	var pts: Array[Vector3] = []
	var to_local := relative_to.global_transform.affine_inverse()
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var xf: Transform3D = to_local * mi.global_transform
		for s in mi.mesh.get_surface_count():
			for v in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
				pts.append(xf * v)
	if pts.is_empty():
		return Vector3.ZERO
	var top := -INF
	for p in pts:
		top = maxf(top, p.y)
	var sum := Vector3.ZERO
	var n := 0
	for p in pts:
		if p.y > top - 0.05:
			sum += p
			n += 1
	return sum / n

## A folding A-frame board for the sidewalk, chalk lettering on both faces.
static func sidewalk_board(text: String) -> Node3D:
	var n := Node3D.new()
	for side in [1.0, -1.0]:
		var face := _box(n, Vector3(0.6, 0.9, 0.03), Vector3(0, 0.44, 0.12 * side), Color(0.08, 0.08, 0.08), 0.8)
		face.rotation.x = -0.25 * side
		var l := Label3D.new()
		l.text = text
		l.font = display_font()
		l.font_size = 64
		l.pixel_size = 0.004
		l.modulate = Color(0.95, 0.93, 0.85)
		l.outline_size = 0
		l.double_sided = false
		l.position = Vector3(0, 0.5, 0.135 * side + 0.0)
		l.rotation = Vector3(-0.25 * side, 0.0 if side > 0 else PI, 0)
		n.add_child(l)
	return n

static func bodega_front(title: String, awning := Color(0.85, 0.65, 0.1), board := Color(0.45, 0.06, 0.06), stand := true) -> Node3D:
	var n := Node3D.new()
	# Awning, a lit sign board, a glass door, and a fruit stand on the sidewalk.
	# One sloped canopy from the wall out over the sidewalk, with a valance hanging
	# from its front edge so the two pieces meet.
	var slope := 0.32
	var depth := 1.3
	var back := Vector3(0, 2.95, 0.0)
	var front := back + Vector3(0, -sin(slope), cos(slope)) * depth
	var aw := _box(n, Vector3(3.2, 0.05, depth), (back + front) * 0.5, awning, 0.9)
	aw.rotation.x = slope
	_box(n, Vector3(3.2, 0.26, 0.03), front + Vector3(0, -0.13, 0), awning, 0.9)
	_box(n, Vector3(3.0, 0.6, 0.08), Vector3(0, 3.3, 0.02), board, 0.5)
	var l := Label3D.new()
	l.text = title
	l.font = display_font()
	l.font_size = 96
	l.pixel_size = 0.0045
	l.modulate = Color(1, 0.95, 0.8)
	l.outline_size = 0
	l.position = Vector3(0, 3.3, 0.07)
	n.add_child(l)
	_box(n, Vector3(1.0, 2.1, 0.05), Vector3(-0.8, 1.05, 0.02), Color(0.03, 0.04, 0.05), 0.05, 0.6)
	if not stand:
		return n
	_box(n, Vector3(1.4, 0.7, 0.6), Vector3(0.8, 0.35, 0.45), Color(0.4, 0.3, 0.2), 0.9)
	var fruit := [Color(0.9, 0.5, 0.1), Color(0.75, 0.1, 0.1), Color(0.9, 0.8, 0.2), Color(0.35, 0.6, 0.15)]
	for i in 4:
		_box(n, Vector3(0.3, 0.1, 0.5), Vector3(0.35 + i * 0.31, 0.75, 0.45), fruit[i], 0.7)
	return n
