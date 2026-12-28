extends RefCounted
## The block with fuller walls, roofs and shops (scripts/world/fuller.gd): a low wall round every flat
## roof and nothing floating or hanging over it, and on the walls nothing in the way of a sign, a gate
## to tag, a lit window or anybody on the street.

const GROUP := "fuller"
const Fuller := preload("res://scripts/world/fuller.gd")
const Dressing := preload("res://scripts/world/dressing.gd")
const StreetKit := preload("res://scripts/world/street_kit.gd")
const Signs := preload("res://scripts/signs.gd")
const Tiles := preload("res://scripts/world/tiles.gd")
const PIECES := ["shirt", "trousers", "sheet", "sheet2", "towel", "socks", "wire", "windowbox", "ac2", "boxfan", "duct", "ductfoot", "ducthead", "ventbox", "hood", "downspout",
	"spouthead", "rug", "winpoles", "vine", "openwin", "openwin2", "shutwin", "pillow", "aerial", "bigvent", "tubplant", "bigdish", "fruitstand", "vegstand", "rack", "shoetable", "fishbox", "brooms",
	"bargain", "recordbin", "rugs", "herbs", "luggage", "flowers", "dinette", "junction", "geranium", "snake", "can", "coop", "rooffan", "roofduct", "skylight", "condenser", "pipes", "linepost", "tarstuff", "folding"]

static func run(t: SceneTree) -> void:
	for id in PIECES:
		var m := StreetKit.mesh(id)
		t._check(m != null and m.surface_get_material(0) == StreetKit.look(), "%s is in the file and shares its material" % id)
	for i in Fuller.LEANERS:
		var m := StreetKit.mesh("leaner%d" % i)
		t._check(m != null and m.surface_get_material(0) == StreetKit.people() and m.get_aabb().position.z > -0.6, "there is somebody to lean out (%d)" % i)
	_tops(t)
	_roofs(t)
	_walls(t)
	_shops(t)
	t._finished.append(GROUP)

## Roofs of odd shapes: the wall goes all the way round, and there is no hole between it and the roof.
static func _tops(t: SceneTree) -> void:
	var shapes := {
		"a square": [Vector2(0, 0), Vector2(12, 0), Vector2(12, 9), Vector2(0, 9)],
		"the other way round": [Vector2(0, 9), Vector2(12, 9), Vector2(12, 0), Vector2(0, 0)],
		"an L": [Vector2(0, 0), Vector2(20, 0), Vector2(20, 8), Vector2(9, 8), Vector2(9, 21), Vector2(0, 21)],
		"a U with a shaft": [Vector2(0, 0), Vector2(20, 0), Vector2(20, 18), Vector2(12, 18), Vector2(12, 6), Vector2(8, 6), Vector2(8, 18), Vector2(0, 18)],
		"a sharp corner": [Vector2(0, 0), Vector2(22, 0), Vector2(3, 9)],
		"a tiny step": [Vector2(0, 0), Vector2(10, 0), Vector2(10, 5), Vector2(10.12, 5), Vector2(10.12, 11), Vector2(0, 11)],
	}
	for of in shapes:
		var pts := PackedVector2Array(shapes[of])
		var top := Fuller.roof_of(pts, 15.0)
		t._check(not top.is_empty() and absf(_sum(top.floor) + _sum(top.ring) - Fuller.area(pts)) < 0.2, "%s has a wall all round its roof" % of)
	t._check(Fuller.roof_of(PackedVector2Array(shapes["a square"]), 4.0).is_empty() and Fuller.roof_of(PackedVector2Array(shapes["a square"]), 60.0).is_empty(), "a shed and a tower have none")

static func _roofs(t: SceneTree) -> void:
	var b = t.les().builder
	var low := 0
	for w in b.upper_walls:
		if w.has("full") and w.h <= Fuller.HIGHEST:
			var mid: Vector2 = w.a + w.along * w.l * 0.5 - w.n * 0.8
			low += 0 if b.full_roofs.any(func(r): return is_equal_approx(r.y, w.h - Fuller.DEEP) and Fuller.clear(mid, 0.0, r.pts)) else 1
	t._check(b.full_roofs.size() >= 12 and low <= 2, "every house of the block has a wall round its roof (%d, %d walls without)" % [b.full_roofs.size(), low])
	var out := []
	for r in b.roof_things + b.tanks:
		var p := Vector2(r.p.x, r.p.z)
		for f in b.full_roofs:
			if Geometry2D.is_point_in_polygon(p, f.pts) and r.p.y > f.y + 0.01 and r.p.y < f.y + 1.2:
				out.append(r)
	t._check(out.is_empty(), "what was on the roofs stands on them still (%s)" % [out.slice(0, 3)])
	var bad := []
	var kinds := {}
	for r in b.full_roofs:
		var had := {}
		Fuller._one_roof(had, r, 1)
		for kind in had:
			kinds[kind] = kinds.get(kind, 0) + had[kind][0].size()
			var box := StreetKit.mesh(kind).get_aabb()
			for at: Transform3D in had[kind][0]:
				for c in 8:
					var p: Vector3 = at * box.get_endpoint(c)
					if not Geometry2D.is_point_in_polygon(Vector2(p.x, p.z), r.pts):
						bad.append([kind, p.round()])
				if not (kind in Fuller.CLOTHS or kind == "wire") and absf(at.origin.y - r.y) > 0.01:
					bad.append([kind, "floats"])
	t._check(bad.is_empty(), "nothing on a roof floats or reaches over its wall (%s)" % [bad.slice(0, 5)])
	t._check(kinds.size() >= 12, "and there is a good deal on them (%s)" % [kinds])

static func _sum(tris: PackedVector2Array) -> float:
	var s := 0.0
	for i in range(0, tris.size(), 3):
		s += Fuller.area(tris.slice(i, i + 3))
	return s

static func _walls(t: SceneTree) -> void:
	var b = t.les().builder
	var mid := Vector2(-86, -43)
	# As main.gd has the shops, near enough.
	var fronts: Array = Signs.shop_fronts(b.roads, b.shop_edges, [], b.in_building)
	var d: Node3D = Dressing.new()
	d.setup(b, fronts, [])
	t.root.add_child(d)
	d.set_process(false)
	d.finish(mid)
	var kinds := {}
	var low := []
	var road := []
	for mi: MultiMeshInstance3D in d.find_children("Up_*", "MultiMeshInstance3D", true, false):
		var kind := String(mi.name).trim_prefix("Up_").get_slice("_", 0)
		var box := mi.multimesh.mesh.get_aabb()
		for at: Transform3D in mi.get_meta("at"):
			kinds[kind] = kinds.get(kind, 0) + 1
			var under: float = (at * box).position.y
			if under < 3.4:
				low.append([kind, at.origin.round(), under])
			var p := Vector2(at.origin.x, at.origin.z)
			# Two houses on Essex stand past the curb line of the map themselves: what sits in their
			# windows cannot do better, but nothing may reach out from them.
			var flat: bool = b.upper_walls.any(func(w): return w.has("full") and absf((p - w.a).dot(w.n)) < 0.1 and (p - w.a).dot(w.along) > 0.0 and (p - w.a).dot(w.along) < w.l)
			if b.ground.to_curb(p) > 0.0 and not flat:
				road.append([kind, p.round()])
	t._check(kinds.size() >= 14, "the walls of the block have all sorts on them (%s)" % [kinds])
	t._check(low.is_empty(), "all of it over the signs, the doors, the gates and everybody's head (%s)" % [low.slice(0, 5)])
	t._check(road.is_empty(), "and none hangs out over the roadway (%s)" % [road.slice(0, 5)])
	t._check(d.find_children("Up_*", "StaticBody3D", true, false).is_empty(), "nor is any of it solid")
	for kind in ["rug", "vine", "winpoles", "windowbox", "openwin", "shutwin", "aerial", "bigvent", "ducthead", "leaner0"]:
		t._check(kinds.get(kind, 0) > 0, "there is some %s" % kind)
	var over := []  # what hangs down before a shop's sign
	for kind in ["rug", "vine", "shirt", "sheet", "sheet2", "trousers", "towel", "bigvent", "duct", "ductfoot"]:
		for mi: MultiMeshInstance3D in d.find_children("Up_%s_*" % kind, "MultiMeshInstance3D", true, false):
			for at: Transform3D in mi.get_meta("at"):
				if (at * mi.multimesh.mesh.get_aabb()).position.y < 3.9:
					over.append([kind, at.origin])
	t._check(over.is_empty(), "nothing hangs over a sign (%s)" % [over.slice(0, 5)])
	_windows(t, b, d)
	_uneven(t, b, d)
	_sidewalk(t, b, d, fronts)
	# In the windows, as the shader has them.
	var code := FileAccess.get_file_as_string("res://shaders/facade.gdshader")
	t._check(code.contains("float seed2 = hash(vec2(seed * 91.0, 4.2));") and code.contains("min(mix(0.44, 0.60, seed2), bay_w * 0.36)"), "the shader has windows as wide as fuller.gd takes them to be")
	t._check(code.contains("float home = hash(vec2(bay * 5.7, fl * 1.9) + seed * 110.0);") and code.contains("home < 0.27") and code.contains("float r = hash(vec2(bay, fl) + seed * 170.0);") and code.contains("r > 0.94"), "and lights and boards up the same ones")
	var dark := 0
	var all := 0
	for w in b.upper_walls.filter(func(o): return o.has("full")):
		var win := Fuller.windows(w)
		for kind in ["ac", "ac2", "boxfan"]:
			for mi: MultiMeshInstance3D in d.find_children("Up_%s_*" % kind, "MultiMeshInstance3D", true, false):
				for at: Transform3D in mi.get_meta("at"):
					var to: Vector2 = Vector2(at.origin.x, at.origin.z) - w.a
					var x: float = to.dot(w.along)
					if absf(to.dot(w.n)) < 0.02 and x > 0.0 and x < w.l and at.basis.z.normalized().dot(Vector3(w.n.x, 0, w.n.y)) > 0.99 and at.origin.y < w.h:
						all += 1
						dark += 0 if Fuller.lit(w, int(x / win.wide), int(at.origin.y / 3.3)) else 1
	t._check(all > 40 and dark == all, "no machine stands in a window with the light on (%d of %d)" % [all - dark, all])
	d.free()

	# A yard between two houses: lines over it from wall to wall, and none through a house.
	var near: Array = b.upper_walls.filter(func(o): return o.a.distance_to(mid) < 150.0)
	var strung := 0
	var through := 0
	d = Dressing.new()
	d.setup(b, [], [])
	for w in near.filter(func(o): return o.has("full")):
		var had := {}
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		Fuller._lines(had, w, near, rng, d)
		for at: Transform3D in had.get("wire", [[]])[0]:
			strung += 1
			through += 1 if at.origin.y < Fuller.LINE_FROM - 0.6 or near.any(func(o): return o.h > at.origin.y + 1.0 and Geometry2D.segment_intersects_segment(Vector2(at.origin.x - at.basis.x.x * 0.3, at.origin.z - at.basis.x.z * 0.3), Vector2(at.origin.x + at.basis.x.x * 0.3, at.origin.z + at.basis.x.z * 0.3), o.a, o.a + o.along * o.l) != null) else 0
	t._check(strung > 20 and through == 0, "clotheslines cross the yards and no wall (%d pieces, %d in one)" % [strung, through])
	d.free()

## Each window has one thing at most, and those with an air conditioner before still have it.
static func _windows(t: SceneTree, b, d: Node3D) -> void:
	var places := {}
	for kind in ["ac", "ac2", "windowbox", "openwin", "openwin2", "shutwin", "rug", "winpoles", "boxfan", "bigvent"]:
		for name in ["Up_%s_*" % kind] + (["Coolers*"] if kind == "ac" else []):
			for mi: MultiMeshInstance3D in d.find_children(name, "MultiMeshInstance3D", true, false):
				for at: Transform3D in mi.get_meta("at"):
					var x := Vector2(at.origin.x, at.origin.z) + Vector2(at.basis.z.x, at.basis.z.z).normalized() * 0.5
					places[kind] = places.get(kind, []) + [Vector3(x.x, floorf(at.origin.y / Fuller.FLOOR), x.y)]
	var twice := []
	var all := []
	for kind in places:
		for p: Vector3 in places[kind]:
			if Fuller.has(Vector2(p.x, p.z)):
				all.append([kind, p])
	for i in all.size():
		for j in range(i + 1, all.size()):
			if all[i][1].distance_to(all[j][1]) < 0.5:
				twice.append([all[i], all[j][0]])
	t._check(all.size() > 150 and twice.is_empty(), "one thing to a window (%d; %s)" % [all.size(), twice.slice(0, 4)])
	var cooled := 0
	for w in b.upper_walls.filter(func(o): return o.has("full")):
		cooled += w.get("cooled", {}).size()
	var there := 0
	for name in ["Coolers*", "Dishes*"]:
		for mi: MultiMeshInstance3D in d.find_children(name, "MultiMeshInstance3D", true, false):
			there += mi.get_meta("at").filter(func(at): return b.upper_walls.any(func(w): return w.has("full") and absf((Vector2(at.origin.x, at.origin.z) - w.a).dot(w.n)) < 0.02 and (Vector2(at.origin.x, at.origin.z) - w.a).dot(w.along) > 0.0 and (Vector2(at.origin.x, at.origin.z) - w.a).dot(w.along) < w.l + 0.02)).size()
	t._check(cooled > 40 and there >= cooled, "the air conditioners toward the street are all still there (%d picked, %d hung)" % [cooled, there])

## Some houses are crowded and some nearly bare.
static func _uneven(t: SceneTree, b, _d: Node3D) -> void:
	var lives: Array = b.upper_walls.filter(func(o): return o.has("full")).map(func(w): return Fuller.life(w))
	t._check(lives.any(func(l): return l < 0.2) and lives.any(func(l): return l > 1.2), "houses differ in how much hangs out of them (%.2f to %.2f)" % [lives.min(), lives.max()])

## What the shops put out is against the wall and leaves everybody room.
static func _sidewalk(t: SceneTree, b, d: Node3D, fronts: Array) -> void:
	var out := {}
	for l in Fuller.OUT.values():
		for kind in l:
			out[kind] = true
	var n := 0
	var bad := []
	for kind: String in out:
		var size: Vector3 = Dressing.StreetKit.SOLID[kind]
		for mi: MultiMeshInstance3D in d.find_children("Kit_%s_*" % kind, "MultiMeshInstance3D", true, false):
			for at: Transform3D in mi.get_meta("at"):
				n += 1
				var p := Vector2(at.origin.x, at.origin.z)
				var face := Vector2(at.basis.z.x, at.basis.z.z).normalized()
				if -b.ground.to_curb(p + face * size.z * 0.5) < Dressing.CURB_STRIP + Fuller.PASS - 0.1:
					bad.append([kind, p.round(), "too narrow"])
				if not b.in_building(p - face * (size.z * 0.5 + 0.4)):
					bad.append([kind, p.round(), "off the wall"])
				if not d._off_doors(p, size.x * 0.5) or not d._off_ways(p) or not d._off_lines(p, size.z * 0.5):
					bad.append([kind, p.round(), "in the way"])
				if not fronts.any(func(f): return f.xz.distance_to(p) < 3.2 and kind in Fuller.OUT.get(f.text, [])):
					bad.append([kind, p.round(), "not that shop's"])
	t._check(n > 2 and bad.is_empty(), "shops put their goods out where there is room (%d; %s)" % [n, bad.slice(0, 5)])

static func _shops(t: SceneTree) -> void:
	var b = t.les().builder
	var more: Texture2D = load("res://assets/tex/shop_goods2.webp")
	t._check(more != null and more.get_size() == Vector2(1024, 1024) and b.facade_material.get_shader_parameter("goods_more") == more, "there are more goods for the shops of the block")
	var plain := 0
	var marked := 0
	var off := []
	for tile in b.tiles:
		var mi: MeshInstance3D = b.tiles[tile].get_node_or_null("Buildings")
		if mi == null:
			continue
		var a := mi.mesh.surface_get_arrays(0)
		for i in range(0, a[Mesh.ARRAY_COLOR].size(), 3):
			if a[Mesh.ARRAY_COLOR][i].a > 0.75:
				plain += 1
				continue
			marked += 1
			var p: Vector3 = a[Mesh.ARRAY_VERTEX][i]
			if not Geometry2D.is_point_in_polygon(Vector2(p.x, p.z), PackedVector2Array(Fuller.BLOCK)):
				off.append(p.round())
	var code := FileAccess.get_file_as_string("res://shaders/facade.gdshader")
	t._check(code.contains("vec4 candles(") and code.contains("trade_light(kind"), "a botanica has its candles, and each trade a light of its own")
	t._check(marked > 200 and plain > marked * 20 and off.is_empty(), "only the houses of the block are drawn that way (%d triangles, %d not)" % [marked, plain])
