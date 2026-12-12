extends RefCounted
## Street-corner name signs and the shop names on storefront sign bands.

const SHOP_NAMES := ["DELI", "LAUNDROMAT", "NAIL SALON", "99c STORE", "CHECK CASHING", "PIZZA",
	"TAILOR", "LIQUORS", "PHARMACY", "HARDWARE", "BARBER", "DUMPLINGS", "CHINESE FOOD",
	"BAGELS", "CELL PHONES", "LOCKSMITH", "TATTOO", "DRY CLEANING", "BAKERY", "RECORDS",
	"THRIFT", "FISH MARKET", "BOTANICA", "DISCOUNT", "CANDY & NUTS", "TAQUERIA", "OPTICAL",
	"SHOE REPAIR", "WINES", "COFFEE SHOP", "TRAVEL AGENCY", "FURNITURE", "PAWN", "GROCERY"]

static func add_street_signs(city: Node3D, places, sign_spots: Array) -> void:
	# One green name plate per street end, on the sidewalk at the corner.
	var done := {}
	var count := 0
	var sign_used: Array = []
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
		for other in sign_used:
			if other.distance_to(spot) < 6.0:
				spot = other
				lift += 0.85
		sign_used.append(spot)
		var pole := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.05
		cyl.bottom_radius = 0.05
		cyl.height = 3.6 + lift
		var pm := StandardMaterial3D.new()
		pm.albedo_color = Color(0.25, 0.3, 0.28)
		cyl.material = pm
		pole.mesh = cyl
		pole.position = Vector3(spot.x, (3.6 + lift) * 0.5, spot.y)
		city.add_child(pole)
		var l := Label3D.new()
		l.text = plate_text
		l.font_size = 72
		l.pixel_size = 0.009
		l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		l.outline_size = 0
		l.modulate = Color(1, 1, 1)
		l.position = Vector3(spot.x, 3.75 + lift, spot.y)
		var bg := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(plate_w, 0.75)
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Color(0.05, 0.4, 0.22)
		bm.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bm.render_priority = 0
		q.material = bm
		bg.mesh = q
		bg.position = Vector3(spot.x, 3.75 + lift, spot.y)
		city.add_child(bg)
		l.render_priority = 2
		var df := Art.display_font()
		if df:
			l.font = df
		city.add_child(l)
		done[key] = done.get(key, []) + [sp.p]
		count += 1
	print("SIGNS placed=%d" % count)

static func add_shop_signs(city: Node3D, roads, shop_edges: Array) -> Node3D:
	# Real names on the painted sign bands of street-facing storefronts. The facade shader
	# splits ground floors into 6 m fronts along the same world-space axis used here.
	# Returns the node holding the labels.
	var holder := Node3D.new()
	holder.name = "ShopSigns"
	city.add_child(holder)
	var avoid: Array = []
	for n in city.get_children():
		if n is Interactable:
			avoid.append(Vector2(n.global_position.x, n.global_position.z))
	var font := Art.display_font()
	var count := 0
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
			var l := Label3D.new()
			l.text = SHOP_NAMES[h % SHOP_NAMES.size()]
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
			holder.add_child(l)
			l.global_position = Vector3(p.x, 2.84, p.y) + Vector3(n2.x, 0, n2.y) * 0.05
			l.rotation.y = atan2(n2.x, n2.y)
			count += 1
	print("SHOP_SIGNS placed=%d edges=%d" % [count, shop_edges.size()])
	return holder
