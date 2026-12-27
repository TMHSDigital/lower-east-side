extends RefCounted
## Street-corner name signs and the shop names on storefront sign bands. Where they all are is
## worked out once, as plain data; world/tiles.gd has the ones near the player put up.

const SHOP_NAMES := ["DELI", "LAUNDROMAT", "NAIL SALON", "99c STORE", "CHECK CASHING", "PIZZA",
	"TAILOR", "LIQUORS", "PHARMACY", "HARDWARE", "BARBER", "DUMPLINGS", "CHINESE FOOD",
	"BAGELS", "BEEPERS", "LOCKSMITH", "TATTOO", "DRY CLEANING", "BAKERY", "RECORDS",
	"THRIFT", "FISH MARKET", "BOTANICA", "DISCOUNT", "CANDY & NUTS", "TAQUERIA", "OPTICAL",
	"SHOE REPAIR", "WINES", "COFFEE SHOP", "TRAVEL AGENCY", "FURNITURE", "PAWN", "GROCERY"]

## What is in the window under each name (shaders/shop.gdshaderinc, goods; facade.gdshader): 1 cleaners
## and cans, 2 bottles, 3 clothes, 4 pizza, 5 washers, 6 mirrors, 7 secondhand things, 8 records, 9 sofas,
## 10 bread, 11 tools, 12 shoes, 13 dumplings and noodles, 14 tacos, 15 coffee and donuts, 16 fish on
## ice, 17 groceries, 18 medicine, 19 candles and herbs, 20 jars of candy and nuts, 21 glasses, 22 beepers,
## 23 locks and keys, 24 nail polish. Nothing in the window: 25 posters of far places, 26 tattoos,
## 27 tellers' windows.
const KINDS := {"DELI": 17, "LAUNDROMAT": 5, "NAIL SALON": 24, "99c STORE": 1, "CHECK CASHING": 27, "PIZZA": 4,
	"TAILOR": 3, "LIQUORS": 2, "PHARMACY": 18, "HARDWARE": 11, "BARBER": 6, "DUMPLINGS": 13, "CHINESE FOOD": 13,
	"BAGELS": 10, "BEEPERS": 22, "LOCKSMITH": 23, "TATTOO": 26, "DRY CLEANING": 3, "BAKERY": 10, "RECORDS": 8,
	"THRIFT": 3, "FISH MARKET": 16, "BOTANICA": 19, "DISCOUNT": 1, "CANDY & NUTS": 20, "TAQUERIA": 14, "OPTICAL": 21,
	"SHOE REPAIR": 12, "WINES": 2, "COFFEE SHOP": 15, "TRAVEL AGENCY": 25, "FURNITURE": 9, "PAWN": 7, "GROCERY": 17, "BAR": 2}
const Looks := preload("res://scripts/catalog/shop_looks.gd")
const Houses := preload("res://scripts/world/houses.gd")
const Rules := preload("res://scripts/catalog/shop_rules.gd")
const Shops := preload("res://scripts/catalog/shops.gd")
const ShopFront := preload("res://scripts/world/shop_front.gd")
const KIND_CELL := 2.0  # metres to a pixel of kinds_map, as in the shader
const FRONT := 6.0  # metres, the width of a storefront
const STAND := [0.2, 0.4, 0.8, 1.2]  # metres before a front that have to be free for somebody to look at it
const CLEAR := 5.0  # metres from a place of the game's own to the next shop's sign
const OPEN := 128  # added to a kind: always open, as in the shader
const EMPTY := 64  # and this: nobody to be seen in it

const SHUT := 32  # and this: its gate is down
const NAMED := SHUT + EMPTY  # its gate is down with a name painted on it: no big piece goes there
const NARROW := 3.3  # meters: the least a building has of a front it shares for a shop there
const GATES := 0.52  # the share of the fronts whose gate is up, as in the shader

const PLATE := Color(0.05, 0.4, 0.22)
## Far-off signs are a few pixels tall but still cost a draw call each (two for an
## outlined shop name), and a long view down a street sees hundreds of them through the
## blocks: past these distances they fade out over FADE metres (#91).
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

## Whether a storefront's gate is down: the k-th along its wall, of the building with this number. The
## same sum as in shaders/facade.gdshader, which does it only for the fronts nobody told it about.
static func gate_down(k: int, own: float) -> bool:
	var p := Vector3(k, own * 13.0, k) * 0.1031
	p -= p.floor()
	p += Vector3.ONE * p.dot(Vector3(p.y, p.z, p.x) + Vector3.ONE * 33.33)
	return fposmod((p.x + p.y) * p.z, 1.0) >= GATES

## The shops in the street-facing storefronts, as data: [{xz, n: the wall's outward normal, text: the
## kind of shop, shut: whether its gate is down, look: whose it is, its sign and posters (catalog/shop_looks.gd
## and shop_rules.gd)}], none within 5 m of a point in `avoid`, nor where the next house stands
## against the wall or over it (`in_building`), so that nobody could ever stand before it. The facade shader
## splits ground floors into 6 m fronts along the same world-space axis used here. `own`: [[Vector2, trade]] the
## game's own places. Where two buildings share a front, the longer piece has the shop: `part` says from
## where to where it goes, in meters to the right of the front's middle. `bare` gets the fronts that have no shop, `left` those beside `avoid`.
static func shop_fronts(roads, shop_edges: Array, avoid := [], in_building := Callable(), own := [], bare := [], left := []) -> Array:
	var t0 := Time.get_ticks_msec()
	var all := []
	var shared := {}  # [front, way it faces] -> the longest piece of it, where two buildings share one
	var sealed := 0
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
			var shut: bool = e.size() > 3 and gate_down(k, e[3])
			var f := {"xz": p + n2 * 0.05, "n": n2, "text": SHOP_NAMES[h % SHOP_NAMES.size()], "shut": shut}
			if h % 10 < 1:  # a few fronts stay blank
				f.text = ""
			all.append(f)
		for k in range(floori(lo / 6.0), ceili(hi / 6.0)):
			var from := maxf(lo, k * 6.0)
			var to := minf(hi, (k + 1) * 6.0)
			if to - from > 5.99:
				continue
			var uc := (k + 0.5) * 6.0
			var p: Vector2 = a + t * (uc - ua)
			var key := [Vector2i(p.round()), Vector2i((n2 * 4.0).round())]
			if shared.has(key) and shared[key].part.y - shared[key].part.x >= to - from:
				continue
			var h := absi(hash(Vector2i(k, int(p.x * 3.0 + p.y * 7.0) + 5)))
			shared[key] = {"xz": p + n2 * 0.05, "n": n2, "text": SHOP_NAMES[h % SHOP_NAMES.size()], "part": Vector2(uc - to, uc - from),
				"shut": to - from < NARROW or e.size() > 3 and gate_down(k, e[3])}
	# Who is where is settled before any is left out, so that it doesn't hang on what else is in the street.
	var shops := all.filter(func(f): return f.text != "")
	for shop in Shops.OPEN:
		for f in shops:
			if f.text == shop.sign and f.xz.distance_to(shop.xz) < 1.0:
				f.keeps = true
				f.shut = false
				break
	Looks.dress(shops)
	Rules.spread(shops, own)
	Rules.dress(shops)
	# The pieces come after the whole ones, which stay who they are.
	var whole := {}
	for f in all:
		whole[Vector2i(f.xz.round())] = true
	var pieces := shared.values().filter(func(f): return not whole.has(Vector2i(f.xz.round())))
	for f in pieces:
		f.shut = f.shut or Houses.FIXED.any(func(h): return h[0].distance_to(f.xz) < 2.0)
	left.append_array(pieces.filter(func(f): return f.shut))
	pieces = pieces.filter(func(f): return not f.shut)
	Rules.spread(pieces, own + shops.map(func(f): return [f.xz, Rules.trade_of(f.text)]))
	left.append_array(pieces.filter(func(f): return f.has("full")))
	pieces = pieces.filter(func(f): return not f.has("full"))
	Rules.dress(shops + pieces)
	all.append_array(pieces)
	var out := []
	for f in all:
		var mid: Vector2 = f.xz
		if f.has("part"):
			mid += Vector2(f.n.y, -f.n.x) * (f.part.x + f.part.y) * 0.5
		if avoid.any(func(q): return q.distance_to(mid) < CLEAR):
			left.append(f)
			continue
		if in_building.is_valid() and STAND.any(func(d): return in_building.call(mid + f.n * (d - 0.05))):
			sealed += 1
			continue
		(bare if f.text == "" else out).append(f)
	print("SHOP_SIGNS placed=%d sealed=%d edges=%d in %d ms" % [out.size(), sealed, shop_edges.size(), Time.get_ticks_msec() - t0])
	return out

## The storefronts behind each of `own`, the places with a front of their own over the wall
## ([[Vector2, kind, the way it faces]]): [[a storefront's middle, kind]]. All of those that
## shop_fronts() gives no sign because of the place, so that nobody else's goods stand beside
## its door.
static func own_fronts(shop_edges: Array, own: Array) -> Array:
	var out := []
	for o in own:
		for e in shop_edges:
			if e[2].dot(o[2]) < 0.7 or Geometry2D.get_closest_point_to_segment(o[0], e[0], e[1]).distance_to(o[0]) > FRONT:
				continue
			var t := Vector2(-e[2].y, e[2].x)
			var ua: float = e[0].dot(t)
			var ub: float = e[1].dot(t)
			for k in range(floori(minf(ua, ub) / FRONT), ceili(maxf(ua, ub) / FRONT)):
				var p: Vector2 = e[0] + t * ((k + 0.5) * FRONT - ua)
				if p.distance_to(o[0]) < CLEAR:
					out.append([p, o[1]])
	return out

## Tells the storefronts' material what is sold where: under each of `fronts` (shop_fronts) what
## its sign says, and behind each of `own` (own_fronts) what that place sells, open and lit. Several
## fronts behind one place are one shop: whoever works there is in the one nearest to its door.
## Those of `empty` have nothing in them and their gates down: the ones without a shop, and those
## beside a house's door (houses.gd).
static func stock(material: ShaderMaterial, fronts: Array, shop_edges: Array, own := [], empty := []) -> void:
	var at := []
	for h in empty:
		at.append([h.xz, SHUT])
	for f in fronts:
		at.append([f.xz, int(KINDS.get(f.text, 0)) + (0 if not f.get("shut", false) else NAMED if f.look.how == "paint" else SHUT)])
	for o in own:
		var mine := own_fronts(shop_edges, [o])
		mine.sort_custom(func(a, b): return a[0].distance_squared_to(o[0]) < b[0].distance_squared_to(o[0]))
		for f in mine:  # walls lie on each other: the same front can be in it twice
			at.append([f[0], f[1] + OPEN + (0 if f[0].distance_to(mine[0][0]) < 1.0 else EMPTY)])
	if at.is_empty():
		return
	var box := Rect2(at[0][0], Vector2.ZERO)
	for a in at:
		box = box.expand(a[0])
	box = box.grow(KIND_CELL * 2.0)
	var img := Image.create(ceili(box.size.x / KIND_CELL), ceili(box.size.y / KIND_CELL), false, Image.FORMAT_R8)
	for a in at:
		for d in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:  # on a pixel's edge: both
			img.set_pixelv(Vector2i(((a[0] + d * 0.1 - box.position) / KIND_CELL).floor()), Color8(a[1], 0, 0))
	material.set_shader_parameter("shop_kinds", ImageTexture.create_from_image(img))
	material.set_shader_parameter("kinds_from", box.position)

## Makes one sign from corner_signs(), shop_fronts() or houses.gd's lay() under `parent`, as one child.
static func put_up(parent: Node3D, d: Dictionary) -> void:
	if d.has("look") or d.has("house"):
		var front := ShopFront.make(d)
		fade_beyond(front, ShopFront.RANGE)
		parent.add_child(front)
	else:
		parent.add_child(_corner_sign(d))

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
