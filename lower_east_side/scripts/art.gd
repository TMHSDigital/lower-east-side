class_name Art
extends RefCounted
## Loads the optional art, sound and font files under res://assets.
## Every lookup falls back to plain colours or silence, so the game runs without them.

const Things := preload("res://scripts/world/things.gd")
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
	var g := first([TEX + "graffiti.webp"])
	if g:
		m.set_shader_parameter("graffiti_tex", g)
		m.set_shader_parameter("has_graffiti", true)
	m.set_shader_parameter("goods_tex", first([TEX + "shop_goods.webp"]))
	m.set_shader_parameter("goods_more", first([TEX + "shop_goods2.webp"]))
	m.set_shader_parameter("people_tex", first([TEX + "shop_people.webp"]))
	m.set_shader_parameter("people_deep", first([TEX + "shop_people_deep.webp"]))
	return m

## The material of the roadway ("street"), the sidewalk or the paint on the road ("road_paint"),
## from the shader of that name.
static func ground_material(of: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/%s.gdshader" % of)
	for kind in ["asphalt", "concrete"]:
		var t := first([TEX + kind + "_color.jpg", TEX + kind + "_color.png"])
		if t:
			m.set_shader_parameter(kind + "_tex", t)
			m.set_shader_parameter("has_" + kind, true)
	return m

## A mesh laid on its side, along z.
static func laid(mesh: Mesh) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.append_from(mesh, 0, Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3.ZERO))
	var out := st.commit()
	out.surface_set_material(0, mesh.surface_get_material(0))
	return out

static func apply_sky(env: Environment) -> bool:
	var t := first(["res://assets/sky/sky.hdr", "res://assets/sky/sky.exr", "res://assets/sky/sky.jpg"])
	if t == null:
		return false
	var pm := PanoramaSkyMaterial.new()
	pm.panorama = t
	pm.energy_multiplier = 1.0
	# Keep the clouds: fog should haze buildings, not wash out the sky.
	env.fog_sky_affect = 0.4
	env.sky.sky_material = pm
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.6
	env.ambient_light_energy = 0.9
	return true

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
		if c.name == &"Under":  # the dark under a car (cars.gd) isn't part of it
			continue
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

## Somebody whose file is missing: a plain capsule the size of a person, with no moves. Whoever
## asks for one of the moves of a holder without an AnimationPlayer gets nothing, not an error.
static func stand_in(height := 1.8) -> Node3D:
	var holder := Node3D.new()
	var mi := MeshInstance3D.new()
	var m := CapsuleMesh.new()
	m.radius = 0.3
	m.height = height
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.25, 0.27)
	m.material = mat
	mi.mesh = m
	mi.position.y = height * 0.5
	holder.add_child(mi)
	holder.add_child(contact_shadow())
	return holder

## The player in the look they chose (look.gd), or stand_in() if the figure can't be built.
static func player(look: Dictionary) -> Node3D:
	var Look := load("res://scripts/look.gd")
	var figure: Node3D = Look.person(look)
	if figure == null:
		push_warning("Art.player: no figure for this look; showing a stand-in")
		figure = stand_in()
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
	blob.position.y = 0.05  # over the footpaths, which lie 4 cm up
	blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	blob.name = "ContactShadow"
	return blob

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

# ---------------------------------------------------------------- where the player works
# Local +Z faces the street. The pieces are world/things.gd's.

static func card_table() -> Node3D:
	var n := Node3D.new()
	# A folding table, three cards face down, a milk crate and a stool, and what was won so far.
	Things.put(n, "table", Vector3.ZERO)
	for i in 3:
		var c := Things.put(n, "card_queen" if i == 1 else "card_ten", Vector3(-0.17 + i * 0.17, 0.742, 0.05), (i - 1) * 9.0, 25.0)
		c.rotation.z = PI
		c.scale = Vector3.ONE * 1.35  # large for cards, or nobody would see them from the camera
	Things.put(n, "cash", Vector3(0.33, 0.739, -0.14), 20.0, 25.0)
	Things.put(n, "crate", Vector3(-0.8, 0, -0.4), 12.0, 60.0, Things.CRATE_BLUE)
	Things.put(n, "stool", Vector3(0.82, 0, -0.32), -14.0)
	return n

static func stoop_dice() -> Node3D:
	var n := Node3D.new()
	# Brownstone steps down from a door in the wall 2 m behind (catalog/places.gd's gap),
	# flattened cardboard to throw on and a milk crate. The dice are street_dice.gd's.
	var steps: Node3D = load("res://scripts/world/stoop.gd").narrow_steps(Color(0.44, 0.27, 0.2), Color(0.05, 0.1, 0.075))
	steps.position.z = -2.0
	n.add_child(steps)
	Things.put(n, "mat", Vector3(0, 0, 0.52), 3.0, 40.0)
	Things.put(n, "cash", Vector3(0.36, 0.004, 0.34), -30.0, 25.0)
	Things.put(n, "crate", Vector3(-1.15, 0, -0.35), 17.0, 60.0, Things.CRATE_GREEN)
	Things.put(n, "brown_bag", Vector3(0.5, 0.4, -0.32), 40.0, 30.0)
	return n

## A folding A-frame board for the sidewalk, chalk lettering on both faces.
static func sidewalk_board(text: String) -> Node3D:
	var n := Node3D.new()
	Things.put(n, "board", Vector3.ZERO)
	for side in [1.0, -1.0]:
		var l := Label3D.new()
		l.text = text
		l.width = 165  # a word a line
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.font = display_font()
		l.font_size = 80
		l.pixel_size = 0.003
		l.line_spacing = -8.0
		l.modulate = Color(0.95, 0.93, 0.85)
		l.shaded = true
		l.outline_size = 0
		l.double_sided = false
		l.position = Vector3(0, 0.56, 0.116 * side)
		l.rotation = Vector3(-0.2034 * side, 0.0 if side > 0 else PI, 0)
		l.visibility_range_end = 60.0
		n.add_child(l)
	return n

static func bodega_front(title: String, awning := Color(0.85, 0.65, 0.1), board := Color(0.45, 0.06, 0.06), stand := true, kind := 1) -> Node3D:
	var n := Node3D.new()
	# A cloth awning on its frame, a sign board with lamps over it, a glass door, and a fruit
	# stand on the sidewalk. The wall is 10 cm behind.
	# `kind`: what is to be seen through the door (signs.gd, KINDS).
	n.add_to_group("door_lamps")  # main.gd: its light falls on the sidewalk
	var wall := Vector3(0, 0, -0.09)
	for part in [["awning", 160.0, awning, true, 2], ["awning_frame", 60.0, Color.WHITE, true, 0], ["sign_board", 200.0, board, false, 2],
			["sign_frame", 80.0, Color.WHITE, false, 2], ["door", 120.0, Color.WHITE, false, 1]]:
		var mi := Things.piece(part[0], part[1])
		mi.material_override = Things.look(part[2], part[3], part[4], kind if part[4] == 1 else 1)
		mi.position = wall + (Vector3(-0.8, 0, 0) if part[0] == "door" else Vector3.ZERO)
		n.add_child(mi)
	var l := Label3D.new()
	l.text = title
	l.font = display_font()
	l.font_size = 96
	l.pixel_size = 0.0045
	l.modulate = Color(1, 0.95, 0.8)
	l.outline_size = 0
	l.position = Vector3(0, 3.3, -0.02)
	n.add_child(l)
	if stand:
		Things.put(n, "fruit_stand", Vector3(0.8, 0, 0.41), 0.0, 90.0)
	return n
