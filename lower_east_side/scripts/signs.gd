extends RefCounted
## Street-corner name signs and the shop names on storefront sign bands. Where they all are is
## worked out once, as plain data; world/tiles.gd has the ones near the player put up.

const SHOP_NAMES := ["DELI", "LAUNDROMAT", "NAIL SALON", "99c STORE", "CHECK CASHING", "PIZZA",
	"TAILOR", "LIQUORS", "PHARMACY", "HARDWARE", "BARBER", "DUMPLINGS", "CHINESE FOOD",
	"BAGELS", "CELL PHONES", "LOCKSMITH", "TATTOO", "DRY CLEANING", "BAKERY", "RECORDS",
	"THRIFT", "FISH MARKET", "BOTANICA", "DISCOUNT", "CANDY & NUTS", "TAQUERIA", "OPTICAL",
	"SHOE REPAIR", "WINES", "COFFEE SHOP", "TRAVEL AGENCY", "FURNITURE", "PAWN", "GROCERY"]

const PLATE := Color(0.05, 0.4, 0.22)
## Far-off signs are a few pixels tall but still cost a draw call each (two for an
## outlined shop name), and a long view down a street sees hundreds of them through the
## blocks: past these distances they fade out over FADE metres (#91).
const SHOP_SIGN_RANGE := 90.0
const STREET_SIGN_RANGE := 160.0
const FADE := 20.0
const NIGHT_PLATE := 0.3  # the plates are unshaded, so day_night.gd dims them by hand
const PLATE_TALL := 0.75  # metres
const STACK := 0.85  # from one plate to the next above it on the same pole
## One material for every street name plate, so night can dim them all at once.
static var plate_mat: StandardMaterial3D
static var _dim := 1.0  # how bright the plates' lettering is now
static var _poles := {}  # height -> the pole's mesh

static func plate_material() -> StandardMaterial3D:
	if plate_mat == null:
		plate_mat = StandardMaterial3D.new()
		plate_mat.albedo_color = PLATE
		plate_mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		plate_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		plate_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		plate_mat.render_priority = 0
	return plate_mat

## Hides a far sign: fades it out between `dist` and `dist` + FADE metres from the camera.
static func fade_beyond(g: GeometryInstance3D, dist: float) -> void:
	g.visibility_range_end = dist
	g.visibility_range_end_margin = FADE
	g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

## Dims the street name plates and their lettering for a darkness from 0 (day) to 1 (night).
## They are unshaded, so without this they glow full bright all night.
static func night(tree: SceneTree, d: float) -> void:
	var k := lerpf(1.0, NIGHT_PLATE, d)
	plate_material().albedo_color = Color(PLATE.r * k, PLATE.g * k, PLATE.b * k)
	_dim = k
	for l in tree.get_nodes_in_group("street_sign_text"):
		l.modulate = Color(k, k, k)

## Where the green street name plates go, one per street end on the sidewalk at the corner, as
## data: [{xz, text, w: metres wide, lift: metres above the usual height}]. put_up() makes one.
static func corner_signs(places, sign_spots: Array) -> Array:
	var out := []
	var done := {}
	for sp in sign_spots:
		var key: String = sp.name
		var placed_here := false
		for prev in done.get(key, []):
			if prev.distance_to(sp.p) < 40.0:
				placed_here = true
		if placed_here:
			continue
		# Corner: back from the street end a little, out to the sidewalk.
		var perp := Vector2(-sp.dir.y, sp.dir.x)
		# The plate turns to face the camera, so it needs open air all round at plate height.
		var plate_text := key.to_upper().replace(" STREET", " ST").replace(" AVENUE", " AV")
		var plate_w := plate_text.length() * (0.24 if Art.display_font() else 0.36) + 0.4
		var half_plate := plate_w * 0.5 + 0.35
		var spot = null
		for sgn in [1.0, -1.0]:
			var cand: Vector2 = sp.p - sp.dir * (sp.w * 0.5 + 2.0) + perp * sgn * (sp.w * 0.5 + 1.2)
			if places.is_open(cand) and places.clearance(cand, 0.6) >= 6 and not places.on_road(cand, 0.4) and places.plate_clear(cand, half_plate):
				spot = cand
				break
		if spot == null:
			continue
		# NYC corners carry both street names on one pole: stack onto a nearby pole if there is one.
		var lift := 0.0
		for other in out:
			if other.xz.distance_to(spot) < 6.0:
				spot = other.xz
				lift += STACK
		out.append({"xz": spot, "text": plate_text, "w": plate_w, "lift": lift})
		done[key] = done.get(key, []) + [sp.p]
	print("SIGNS placed=%d" % out.size())
	return out

## The names on the painted sign bands of street-facing storefronts, as data: [{xz, n: the
## wall's outward normal, text}], none within 5 m of a point in `avoid`. The facade shader
## splits ground floors into 6 m fronts along the same world-space axis used here.
static func shop_fronts(roads, shop_edges: Array, avoid := []) -> Array:
	var out := []
	for e in shop_edges:
		var a: Vector2 = e[0]
		var b: Vector2 = e[1]
		var n2: Vector2 = e[2]
		var mid := (a + b) * 0.5
		var faces_street := false
		for d in [4.0, 6.0, 8.0, 10.0, 12.0]:
			if roads.on_road(mid + n2 * d, 0.5):
				faces_street = true
				break
		if not faces_street:
			continue
		var t := Vector2(-n2.y, n2.x)
		var ua := a.dot(t)
		var ub := b.dot(t)
		if absf(ub - ua) < 0.01:
			continue
		var lo := minf(ua, ub)
		var hi := maxf(ua, ub)
		for k in range(int(ceil(lo / 6.0)), int(floor(hi / 6.0))):
			var uc := (k + 0.5) * 6.0
			var p := a + (b - a) * ((uc - ua) / (ub - ua))
			var h := absi(hash(Vector2i(k, int(p.x * 3.0 + p.y * 7.0))))
			if h % 10 < 1:
				continue  # a few fronts stay blank
			var near := false
			for q in avoid:
				if q.distance_to(p) < 5.0:
					near = true
					break
			if near:
				continue
			out.append({"xz": p + n2 * 0.05, "n": n2, "text": SHOP_NAMES[h % SHOP_NAMES.size()]})
	print("SHOP_SIGNS placed=%d edges=%d" % [out.size(), shop_edges.size()])
	return out

## Makes one sign from corner_signs() or shop_fronts() under `parent`, as one child.
static func put_up(parent: Node3D, d: Dictionary) -> void:
	parent.add_child(_shop_sign(d) if d.has("n") else _corner_sign(d))

static func _corner_sign(d: Dictionary) -> Node3D:
	var pole := MeshInstance3D.new()
	var tall: float = 3.6 + d.lift
	# The pole ends under the plate, and one for a second plate goes on above the first: the
	# plates turn to the camera, so a pole behind one would stand in front of its letters.
	var from: float = 0.0 if d.lift < 0.01 else tall - STACK + 0.15 + PLATE_TALL * 0.5
	var to: float = tall + 0.15 - PLATE_TALL * 0.5
	if not _poles.has(tall):
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.05
		cyl.bottom_radius = 0.05
		cyl.height = to - from
		var pm := StandardMaterial3D.new()
		pm.albedo_color = Color(0.25, 0.3, 0.28)
		cyl.material = pm
		_poles[tall] = cyl
	pole.mesh = _poles[tall]
	pole.position = Vector3(d.xz.x, (from + to) * 0.5, d.xz.y)
	fade_beyond(pole, STREET_SIGN_RANGE)
	var top := Vector3(0, tall + 0.15 - pole.position.y, 0)
	var bg := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(d.w, PLATE_TALL)
	q.material = plate_material()
	bg.mesh = q
	bg.position = top
	fade_beyond(bg, STREET_SIGN_RANGE)
	pole.add_child(bg)
	var l := Label3D.new()
	l.text = d.text
	l.font_size = 72
	l.pixel_size = 0.009
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	l.outline_size = 0
	l.modulate = Color(_dim, _dim, _dim)  # signs go up at night too
	l.add_to_group("street_sign_text")
	l.position = top
	fade_beyond(l, STREET_SIGN_RANGE)
	l.render_priority = 2
	var df := Art.display_font()
	if df:
		l.font = df
	pole.add_child(l)
	return pole

static func _shop_sign(d: Dictionary) -> Label3D:
	var l := Label3D.new()
	l.text = d.text
	var font := Art.display_font()
	if font:
		l.font = font
	l.font_size = 96
	# Fill ~60% of the band height; long names shrink to fit the 6 m front.
	l.pixel_size = 0.0072 * minf(1.0, 11.0 / float(l.text.length()))
	l.modulate = Color(0.97, 0.94, 0.84)
	# Dark outline keeps the lettering readable on light bands (mustard, cream).
	l.outline_size = 14
	l.outline_modulate = Color(0.06, 0.05, 0.04)
	l.double_sided = false
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fade_beyond(l, SHOP_SIGN_RANGE)
	l.add_to_group("shop_sign")
	l.position = Vector3(d.xz.x, 2.84, d.xz.y)
	l.rotation.y = atan2(d.n.x, d.n.y)
	return l
