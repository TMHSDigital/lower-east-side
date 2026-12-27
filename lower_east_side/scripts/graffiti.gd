extends Interactable
## Graffiti tags: a street crew wants its name up around the neighborhood. Every
## ground floor in this city is a storefront, so there are no bare walls at street
## level; the crew's spots are shut shops instead, a storefront with no sign and its
## roll-down gate down, the way tagged gates line real LES blocks. A faint chalk
## outline on the gate and a spray can at its foot mark an untagged spot. Press E
## to spray: the player steps up to it and goes along it with the can, which takes SPRAY_TIME seconds, cancelled if you walk off or a cop comes
## close, then pays the crew's fee (more on a wider, busier street), draws a little
## heat (more with a witness) and leaves the tag on the gate for the rest of the run.
## Tagging every spot pays a bonus. Tagged spots live in GameState.tags, so they save.

const Controls := preload("res://scripts/controls.gd")
const Pedestrian := preload("res://scripts/pedestrian.gd")
const StreetRules := preload("res://scripts/street_rules.gd")
const Held := preload("res://scripts/held.gd")
const SHADER := preload("res://shaders/graffiti.gdshader")

const CREW := "KRUMB"
const SPOTS := 10  # spots a run gets, if the map has room for them
const PAY_MIN := 40  # on the narrowest street with samples (9 m)...
const PAY_MAX := 80  # ...up to a 16 m avenue like Delancey, where everybody sees it
const NARROW := 9.0
const WIDE := 16.0
const SAMPLE_REACH := 25.0  # a front counts as on a street if a street sample is this close to where you stand
const HEAT := 7.0  # a quick bit of vandalism: a touch more than a lifted wallet (4, or about 6 counting the times they notice)
const SPRAY_TIME := 2.5
const STEP_UP := 4.0  # seconds to get to the gate before giving up
const AT_GATE := 0.62  # meters from the gate the player stands...
const HAND_OFF := 0.24  # ...and the can is held
const FROM := -2.25  # they go along the gate from here, in meters from its middle...
const TILL := 1.6  # ...to here; the arm does the rest
const REACH := 3.0  # metres from the spot; walk farther and the spraying stops
const COP_STOP := StreetRules.SPRAY_COP_DIST  # a cop this close and you stop spraying
const BONUS := 150  # for putting the crew's name on every spot
# Where the gate goes, from the facade shader: storefronts are FRONT metres wide along
# the wall, and the opening runs from 7.5% to 98.5% of one, 0.1 to 0.72 of a 3.3 m floor.
const FRONT := 6.0
const GATE_W := 5.46
const GATE_LO := 0.33
const GATE_HI := 2.376
const GATE_SHIFT := 0.18  # the opening's middle, past the front's middle along the wall
const STAND := 1.4  # metres out from the wall to the spot's centre, on the sidewalk
const SPACING := 25.0  # metres between spots
const MIN_D := 20.0  # metres from the start
const MAX_D := 230.0
const SIGN_CLEAR := 3.0  # a shop sign or street sign this close: not a bare front
const GAMEPLAY_CLEAR := 7.0  # a business, hustle or parked car this close: leave it be
const MAX_SEGS := 32  # the shader's stroke arrays

## The letters of the crew's name as strokes in a 1 x 1 box, y up.
const GLYPHS := {
	"K": [[0, 0, 0, 1], [0, 0.42, 1, 1], [0.32, 0.6, 1, 0]],
	"R": [[0, 0, 0, 1], [0, 1, 0.65, 1], [0.65, 1, 0.95, 0.76], [0.95, 0.76, 0.65, 0.5], [0.65, 0.5, 0, 0.5], [0.5, 0.5, 1, 0]],
	"U": [[0, 1, 0, 0.3], [0, 0.3, 0.3, 0], [0.3, 0, 0.7, 0], [0.7, 0, 1, 0.3], [1, 0.3, 1, 1]],
	"M": [[0, 0, 0, 1], [0, 1, 0.5, 0.35], [0.5, 0.35, 1, 1], [1, 1, 1, 0]],
	"B": [[0, 0, 0, 1], [0, 1, 0.65, 1], [0.65, 1, 0.92, 0.77], [0.92, 0.77, 0.65, 0.53], [0, 0.53, 0.65, 0.53],
		[0.65, 0.53, 1, 0.27], [1, 0.27, 0.65, 0], [0.65, 0, 0, 0]],
}
## The crew's styles: stroke radius, slant, how much the letters bounce, drips, colours.
const STYLES := [
	{"name": "bubble", "r": 0.17, "slant": 0.0, "bounce": 0.06, "drips": 0, "top": Color(1.0, 0.35, 0.7),
		"bottom": Color(1.0, 0.6, 0.1), "line": Color(0.05, 0.03, 0.08), "shadow": Color(0.25, 0.05, 0.35)},
	{"name": "wild", "r": 0.12, "slant": 0.3, "bounce": 0.14, "drips": 0, "top": Color(0.55, 1.0, 0.2),
		"bottom": Color(0.1, 0.8, 0.95), "line": Color(0.35, 0.05, 0.5), "shadow": Color(0.05, 0.05, 0.1)},
	{"name": "block", "r": 0.15, "slant": -0.1, "bounce": 0.0, "drips": 0, "top": Color(1.0, 0.9, 0.1),
		"bottom": Color(0.95, 0.2, 0.1), "line": Color(1.0, 1.0, 1.0), "shadow": Color(0.05, 0.05, 0.25)},
	{"name": "chrome", "r": 0.09, "slant": 0.35, "bounce": 0.1, "drips": 5, "top": Color(0.95, 0.95, 1.0),
		"bottom": Color(0.6, 0.65, 0.75), "line": Color(0.02, 0.02, 0.02), "shadow": Color(0.1, 0.3, 0.95)},
]

var pay := 50
var style := 0
var tagged := false
var progress := -1.0  # how far the spraying has got, 0 to 1; below 0 when not spraying
var gate: MeshInstance3D
var can: Node3D  # the spray can marking an untagged spot
var _mat: ShaderMaterial
var _sprayer: Node3D  # the player, while spraying
var _errand = null  # their steps along the gate (errand.gd), for a player who has feet
var _at_it := false  # they have got there, and the can is going
var _held_can: Node3D
var _hiss_player: AudioStreamPlayer3D  # made the first time this spot is sprayed
static var _hiss: AudioStreamWAV
const HISS_RATE := 22050

## The crew's fee for a spot on a street this many metres wide, in steps of $5.
static func pay_for(width: float) -> int:
	var t := clampf((width - NARROW) / (WIDE - NARROW), 0.0, 1.0)
	return roundi(lerpf(PAY_MIN, PAY_MAX, t) / 5.0) * 5

## A style for a spot, the same every time for the same place.
static func style_for(p: Vector2) -> int:
	return absi(hash(Vector2i(roundi(p.x), roundi(p.y)))) % STYLES.size()

## Shut storefronts a crew could tag: [{"stand", "wall", "n", "w"}], where stand is
## the spot on the sidewalk, wall the gate's middle at the building line, n the
## wall's outward normal and w the width of the street it faces. shop_edges are
## city_builder.gd's ground-floor walls; the fronts are cut the same way the facade
## shader and signs.gd cut them. on_road(p, margin) and is_open(p) are placement.gd's
## checks; samples the street samples ({p, w}); avoid holds Vector3(x, z, radius)
## for shop signs, street signs and gameplay to keep clear of.
## Points bucketed in a square grid of `cell` metres, by index into `points`, so a
## lookup only looks at the 3x3 cells round a spot (#90). get_pos turns an entry into
## its Vector2 position.
static func grid_of(points: Array, cell: float, get_pos: Callable) -> Dictionary:
	var g := {}
	for i in points.size():
		var p: Vector2 = get_pos.call(points[i])
		var k := Vector2i(floori(p.x / cell), floori(p.y / cell))
		if not g.has(k):
			g[k] = PackedInt32Array()
		g[k].append(i)
	return g

## Indexes of the points in the 3x3 cells round p, in their original order, so a
## search over them gives the same answer, ties included, as one over every point.
static func grid_near(g: Dictionary, cell: float, p: Vector2) -> PackedInt32Array:
	var out := PackedInt32Array()
	var c := Vector2i(floori(p.x / cell), floori(p.y / cell))
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			var k := c + Vector2i(dx, dy)
			if g.has(k):
				out.append_array(g[k])
	out.sort()
	return out

static func candidate_fronts(shop_edges: Array, on_road: Callable, is_open: Callable, samples: Array, avoid: Array) -> Array:
	var out := []
	# Every front used to be checked against every avoid point and street sample;
	# with grids each looks only at its neighborhood (#90). Cells are at least as big
	# as the largest reach, so nothing in range is missed.
	var avoid_cell := 1.0
	for q in avoid:
		avoid_cell = maxf(avoid_cell, q.z + STAND + 0.01)
	var avoid_grid := grid_of(avoid, avoid_cell, func(q): return Vector2(q.x, q.y))
	var sample_grid := grid_of(samples, SAMPLE_REACH, func(s): return s.p)
	for e in shop_edges:
		var a: Vector2 = e[0]
		var b: Vector2 = e[1]
		var n2: Vector2 = e[2]
		var t := Vector2(-n2.y, n2.x)
		var ua := a.dot(t)
		var ub := b.dot(t)
		if absf(ub - ua) < 0.01:
			continue
		var lo := minf(ua, ub)
		var hi := maxf(ua, ub)
		for k in range(int(ceil(lo / FRONT)), int(floor(hi / FRONT))):
			var uc := (k + 0.5) * FRONT
			var p := a + (b - a) * ((uc - ua) / (ub - ua))
			var faces_street := false
			for d in [4.0, 6.0, 8.0, 10.0, 12.0]:
				if on_road.call(p + n2 * d, 0.5):
					faces_street = true
					break
			if not faces_street:
				continue
			var stand := p + n2 * STAND
			if not is_open.call(stand) or on_road.call(stand, 0.3):
				continue
			var clear := true
			for i in grid_near(avoid_grid, avoid_cell, p):
				var q: Vector3 = avoid[i]
				if Vector2(q.x, q.y).distance_to(p) < q.z or Vector2(q.x, q.y).distance_to(stand) < q.z:
					clear = false
					break
			if not clear:
				continue
			var w := 0.0
			var best := SAMPLE_REACH
			for i in grid_near(sample_grid, SAMPLE_REACH, stand):
				var s = samples[i]
				var sd: float = (s.p as Vector2).distance_to(stand)
				if sd < best:
					best = sd
					w = s.w
			if w <= 0.0:
				continue  # not on a main street: nobody would see it
			out.append({"stand": stand, "wall": p + t * GATE_SHIFT, "n": n2, "w": w})
	return out

## Up to count fronts MIN_D to MAX_D from origin and SPACING apart, in an order
## drawn from rng (main.gd passes the fixed world's "tags" generator).
static func choose(cands: Array, origin: Vector2, count: int, rng: RandomNumberGenerator) -> Array:
	var pool := cands.filter(func(c): return c.stand.distance_to(origin) >= MIN_D and c.stand.distance_to(origin) <= MAX_D)
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	var out := []
	for c in pool:
		if out.size() >= count:
			break
		var ok := true
		for o in out:
			if c.stand.distance_to(o.stand) < SPACING:
				ok = false
				break
		if ok:
			out.append(c)
	return out

## The crew's name in one style, laid out on the gate: {"segs": PackedVector4Array,
## "radii": PackedFloat32Array} in metres from the gate's bottom middle. variant
## varies the bounce and drips from spot to spot.
static func layout(style_index: int, variant: int) -> Dictionary:
	var st: Dictionary = STYLES[style_index % STYLES.size()]
	var rng := RandomNumberGenerator.new()
	rng.seed = variant
	var lw := 0.73  # letter width
	var lh := 1.15
	var gap := 0.22
	var base := 0.45
	var total := CREW.length() * lw + (CREW.length() - 1) * gap
	var segs := PackedVector4Array()
	var radii := PackedFloat32Array()
	var r: float = st.r * 0.85
	var bounce: float = st.bounce
	var slant: float = st.slant
	for i in CREW.length():
		var x0 := -total * 0.5 + i * (lw + gap)
		var y0 := base + rng.randf_range(-1.0, 1.0) * bounce
		var put := func(x: float, y: float) -> Vector2:
			var py := y0 + y * lh
			return Vector2(x0 + x * lw + (py - base - lh * 0.5) * slant, py)
		for s in GLYPHS.get(CREW[i], []):
			var pa: Vector2 = put.call(s[0], s[1])
			var pb: Vector2 = put.call(s[2], s[3])
			segs.append(Vector4(pa.x, pa.y, pb.x, pb.y))
			radii.append(r)
	for i in st.drips:
		if segs.size() >= MAX_SEGS:
			break
		var x := rng.randf_range(-total * 0.45, total * 0.45)
		var top := base + 0.05
		segs.append(Vector4(x, top, x, top - rng.randf_range(0.12, 0.3)))
		radii.append(0.022)
	return {"segs": segs, "radii": radii}

func _ready() -> void:
	add_to_group("tag_spots")
	setup("TAG SPOT\n%s crew  $%d" % [CREW, pay], Color(0.8, 0.2, 0.6), Vector3(0.3, 0.3, 0.3))
	marker.visible = false
	label.position = Vector3(-GATE_SHIFT, 2.75, -STAND + 0.4)
	label.visibility_range_end = 30.0
	var st: Dictionary = STYLES[style % STYLES.size()]
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter("size", Vector2(GATE_W, GATE_HI - GATE_LO))
	_mat.set_shader_parameter("fill_top", st.top)
	_mat.set_shader_parameter("fill_bottom", st.bottom)
	_mat.set_shader_parameter("line_col", st.line)
	_mat.set_shader_parameter("shadow_col", st.shadow)
	gate = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(GATE_W, GATE_HI - GATE_LO)
	q.material = _mat
	gate.mesh = q
	gate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The node faces the street (+Z out of the wall); the wall's u runs along -X here.
	gate.position = Vector3(-GATE_SHIFT, (GATE_LO + GATE_HI) * 0.5, -STAND + 0.03)
	add_child(gate)
	# A spray can left at the foot of the gate, to find the spot by.
	can = Node3D.new()
	can.position = Vector3(0.9, 0.0, -STAND + 0.45)
	add_child(can)
	_cylinder(can, 0.065, 0.22, 0.11, st.bottom)
	_cylinder(can, 0.05, 0.05, 0.245, Color(0.92, 0.92, 0.9))
	GameState.player_downed.connect(_on_downed)
	_paint()
	_show()

static func _cylinder(parent: Node3D, radius: float, height: float, y: float, color: Color) -> void:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.4
	mat.metallic = 0.3
	c.material = mat
	m.mesh = c
	m.position.y = y
	parent.add_child(m)

## The spray can's hiss, a second of bright noise that loops while you spray, with a
## slow flutter like a can being shaken across the gate. Made once, in code.
static func hiss_stream() -> AudioStreamWAV:
	if _hiss == null:
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var n := HISS_RATE  # one second
		var data := PackedByteArray()
		data.resize(n * 2)
		var prev := 0.0
		for i in n:
			var white := rng.randf_range(-1.0, 1.0)
			var bright := white - prev * 0.85  # tilt towards the highs: a hiss, not a rumble
			prev = white
			# A whole number of flutters a second, so the loop has no seam.
			var flutter := 0.75 + 0.25 * sin(TAU * 6.0 * float(i) / n)
			data.encode_s16(i * 2, int(clampf(bright * 0.3 * flutter, -1.0, 1.0) * 32000.0))
		_hiss = AudioStreamWAV.new()
		_hiss.format = AudioStreamWAV.FORMAT_16_BITS
		_hiss.mix_rate = HISS_RATE
		_hiss.stereo = false
		_hiss.data = data
		_hiss.loop_mode = AudioStreamWAV.LOOP_FORWARD
		_hiss.loop_begin = 0
		_hiss.loop_end = n
	return _hiss

## Starts or stops the hiss. Headless runs (tests, the autotest) have nothing to hear.
func _hiss_on(on: bool) -> void:
	if not on:
		if _hiss_player:
			_hiss_player.stop()
		return
	if DisplayServer.get_name() == "headless" or not is_inside_tree():
		return
	if _hiss_player == null:
		_hiss_player = AudioStreamPlayer3D.new()
		_hiss_player.stream = hiss_stream()
		_hiss_player.unit_size = 4.0
		_hiss_player.max_distance = 30.0
		_hiss_player.volume_db = -10.0
		_hiss_player.position = Vector3(-GATE_SHIFT, 1.3, -STAND + 0.3)
		add_child(_hiss_player)
	_hiss_player.play()

## How the crew's spots stand: Vector2i(tagged, total), from the tag spots in tree.
static func tally(tree: SceneTree) -> Vector2i:
	if tree == null:
		return Vector2i.ZERO
	var spots := tree.get_nodes_in_group("tag_spots")
	return Vector2i(spots.filter(func(s): return s.tagged).size(), spots.size())

## Words for the gates still to tag: "7 gates left", "1 gate left".
static func left_text(left: int) -> String:
	return "%d gate%s left" % [left, "" if left == 1 else "s"]

## Where the spot is, as GameState.tags keeps it.
func spot_xz() -> Vector2:
	return Vector2(global_position.x, global_position.z)

## Lays out the letters for this spot; each place gets its own bounce and drips.
func _paint() -> void:
	var p := spot_xz() if is_inside_tree() else Vector2(position.x, position.z)
	var art := layout(style, absi(hash(Vector2i(roundi(p.x * 10.0), roundi(p.y * 10.0)))))
	_mat.set_shader_parameter("segs", art.segs)
	_mat.set_shader_parameter("radii", art.radii)
	_mat.set_shader_parameter("seg_count", art.segs.size())

## Picks up a tag from a continued run, and lays out the letters for this place.
## Call once the spot is in place.
func apply_saved() -> void:
	_paint()
	tagged = GameState.tagged_at(spot_xz())
	_show()

func spraying() -> bool:
	return progress >= 0.0

func prompt(_player) -> String:
	if tagged:
		return ""
	if spraying():
		return "Spraying the %s tag... stay at the gate." % CREW
	if cop_near():
		return "Not with a cop this close."
	return "%s: Tag the gate for the %s crew ($%d)" % [Controls.use_key(), CREW, pay]

func use(player) -> void:
	if tagged or spraying() or cop_near():
		return
	_sprayer = player
	progress = 0.0
	Art.sfx(get_tree(), "click")
	_at_it = not player.has_method("send")
	if _at_it:
		_hiss_on(true)
	else:
		_errand = player.send(_stand_at, _paint_at, 2.6)
	_show()

## How far along the gate the paint has got, in the spot's own meters.
func _front() -> float:
	return -GATE_SHIFT + clampf(-0.5 * GATE_W - 0.3 + progress * (GATE_W + 0.6), -0.5 * GATE_W, 0.5 * GATE_W)

## Where the painter stands for that, a little to the left so that the right arm is free.
func _stand_at() -> Vector3:
	return to_global(Vector3(-GATE_SHIFT - 0.2 + lerpf(FROM, TILL, maxf(progress, 0.0)), 0.0, -STAND + AT_GATE))

## Where they look, straight at the gate and a little ahead of themselves.
func _paint_at() -> Vector3:
	return to_global(Vector3(to_local(_sprayer.global_position).x + 0.12, 1.2, -STAND))

## The hand with the can: up and down over the letters, along with the paint.
func _hand_at() -> Vector3:
	var body := to_local(_sprayer.global_position).x
	var x := clampf(_front(), body + 0.05, body + 0.65)
	return to_global(Vector3(x, 1.28 + 0.42 * sin(maxf(progress, 0.0) * 18.0), -STAND + HAND_OFF))

## The can leaves the ground for the player's hand, with a little cloud in front of it.
func _take_can() -> void:
	_at_it = true
	_hiss_on(true)
	_sprayer.reach(_hand_at, true)
	var st: Dictionary = STYLES[style % STYLES.size()]
	_held_can = Node3D.new()
	_cylinder(_held_can, 0.034, 0.15, 0.0, st.bottom)
	_cylinder(_held_can, 0.02, 0.03, 0.09, Color(0.92, 0.92, 0.9))
	var fog := CPUParticles3D.new()
	fog.amount = 48
	fog.lifetime = 0.22
	fog.local_coords = false
	fog.position = Vector3(0, 0.09, 0)
	fog.direction = Vector3(0, 0, -1)
	fog.spread = 13.0
	fog.gravity = Vector3.ZERO
	fog.initial_velocity_min = 0.8
	fog.initial_velocity_max = 1.1
	fog.scale_amount_min = 0.5
	fog.scale_amount_max = 1.4
	var puff := QuadMesh.new()
	puff.size = Vector2(0.06, 0.06)
	var m := StandardMaterial3D.new()
	m.albedo_texture = _soft_dot()
	m.albedo_color = Color((st.top as Color).lerp(st.bottom, 0.5), 0.12)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	puff.material = m
	fog.mesh = puff
	_held_can.add_child(fog)
	if not Held.carry(_sprayer.figure(), _held_can):
		_held_can.free()
		_held_can = null

static var _dot: GradientTexture2D
static func _soft_dot() -> Texture2D:
	if _dot == null:
		_dot = GradientTexture2D.new()
		_dot.gradient = Gradient.new()
		_dot.gradient.set_color(0, Color.WHITE)
		_dot.gradient.set_color(1, Color(1, 1, 1, 0))
		_dot.fill = GradientTexture2D.FILL_RADIAL
		_dot.fill_from = Vector2(0.5, 0.5)
		_dot.fill_to = Vector2(1.0, 0.5)
		_dot.width = 32
		_dot.height = 32
	return _dot

## The player has their hands and feet back.
func _put_down() -> void:
	if _held_can != null and is_instance_valid(_held_can):
		_held_can.queue_free()
	_held_can = null
	if _errand != null and _sprayer != null and is_instance_valid(_sprayer) and _sprayer.errand == _errand:
		_sprayer.let_go()
	_errand = null
	_at_it = false
	_sprayer = null

## Finishes the tag: the decal stays, the crew pays, and heat goes up.
func finish() -> void:
	if tagged:
		return
	tagged = true
	progress = -1.0
	_put_down()
	_hiss_on(false)
	_set_bar(-1.0)
	_show()
	GameState.tags.append(spot_xz())
	GameState.add_rep_for(&"hustle")
	var seen := StreetRules.crime(get_tree(), global_position, HEAT, Pedestrian.WITNESS_HEAT, Pedestrian.WITNESS_DIST)
	var n := tally(get_tree())
	var left := n.y - n.x
	var more := " %s." % left_text(left) if left > 0 else ""
	GameState.add_cash(pay, "Tagged for the %s crew.%s%s" % [CREW, " Someone saw you!" if seen else "", more])
	if left == 0:
		GameState.add_cash(BONUS, "The %s name is up on every spot. Crew bonus!" % CREW)

func _on_downed(outcome: StringName) -> void:
	if spraying():
		_stop("Busted. The tag isn't finished." if outcome == &"busted" else "You went down. The tag isn't finished.")

func _stop(why: String) -> void:
	progress = -1.0
	_put_down()
	_hiss_on(false)
	_set_bar(-1.0)
	_show()
	GameState.toast.emit(why)

## How much of the tag the gate shows, 0 to 1 (the shader's own value), so the autotest
## and the continue check needn't read the material.
func paint_progress() -> float:
	return float(_mat.get_shader_parameter("progress"))

## 1 while the gate still shows its chalk outline, 0 once it is tagged.
func chalk_level() -> float:
	return float(_mat.get_shader_parameter("chalk"))

func cop_near() -> bool:
	if not is_inside_tree():
		return false
	return StreetRules.cop_within(global_position, COP_STOP, get_tree().get_nodes_in_group("cops"))

func _set_bar(frac: float) -> void:
	var hud = get_tree().get_first_node_in_group("hud") if is_inside_tree() else null
	if hud and hud.has_method("set_spray"):
		hud.set_spray(frac)

func _show() -> void:
	if _mat == null:
		return
	_mat.set_shader_parameter("progress", 1.0 if tagged else maxf(progress, 0.0))
	_mat.set_shader_parameter("chalk", 0.0 if tagged else 1.0)
	can.visible = not tagged and _held_can == null
	label.visible = not tagged

func _process(delta: float) -> void:
	if not spraying():
		return
	if _sprayer == null or not is_instance_valid(_sprayer):
		_stop("The tag isn't finished.")
		return
	var off := _sprayer.global_position - global_position
	if Vector2(off.x, off.z).length() > REACH:
		_stop("You walked off. The tag isn't finished.")
		return
	if cop_near():
		_stop("A cop's coming. You stop spraying.")
		return
	if _errand != null:
		if _errand.over:
			_stop("You let go of the can. The tag isn't finished.")
			return
		var there: bool = _errand.there(_sprayer.global_position)
		if not _at_it:
			_set_bar(0.0)
			if there:
				_take_can()
			elif _errand.secs > STEP_UP:
				_stop("You can't get at the gate from here.")
			return
		if _held_can != null:
			_held_can.global_basis = global_basis  # upright, the nozzle to the gate
		if not _errand.close(_sprayer.global_position):
			return  # no paint from over there
	progress = minf(progress + delta / SPRAY_TIME, 1.0)
	_set_bar(progress)
	_show()
	if progress >= 1.0:
		finish()
