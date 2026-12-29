extends RefCounted
## The city's walls, roofs and shops (scripts/world/fuller.gd): a low wall round every flat roof and
## nothing floating or hanging over it, and on the walls nothing in the way of a sign, a gate to tag, a
## lit window or anybody on the street. The walls are looked at in some parts of the city (PARTS).

const GROUP := "fuller"
const Fuller := preload("res://scripts/world/fuller.gd")
const Dressing := preload("res://scripts/world/dressing.gd")
const StreetKit := preload("res://scripts/world/street_kit.gd")
const Signs := preload("res://scripts/signs.gd")
const Houses := preload("res://scripts/world/houses.gd")
const ShopFront := preload("res://scripts/world/shop_front.gd")
const Tiles := preload("res://scripts/world/tiles.gd")
const PARTS: Array[Vector2] = [Vector2(-86, -43), Vector2(-200, -150), Vector2(330, -300)]  # what takes long only in the first
const NEAR := 80.0  # meters from the middle of a part to what is looked at of it
const PIECES := ["shirt", "trousers", "sheet", "sheet2", "towel", "socks", "wire", "windowbox", "ac2", "boxfan", "duct", "ductfoot", "ducthead", "ventbox", "hood", "downspout",
	"spouthead", "rug", "winpoles", "vine", "openwin", "openwin2", "shutwin", "pillow", "aerial", "bigvent", "tubplant", "bigdish", "fruitstand", "vegstand", "rack", "shoetable", "fishbox", "brooms",
	"bargain", "recordbin", "rugs", "herbs", "luggage", "flowers", "dinette", "junction", "meterstack", "geranium", "snake", "can", "coop", "rooffan", "roofduct", "skylight", "condenser", "pipes", "linepost", "tarstuff", "folding"]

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
	_kinds(t)
	_shops(t)
	_meters(t)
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
	var by := {}  # the roofs by squares, to find them
	for r in b.full_roofs:
		for c in Fuller._squares(Fuller.box_of(r.pts)):
			by.get_or_add(c, []).append(r)
	var near := func(p: Vector2) -> Array: return by.get(Vector2i((p / Fuller.SQUARE).floor()), [])
	var low := 0
	var walls := 0
	for w in b.upper_walls:
		if w.h >= Fuller.LOWEST and w.h <= Fuller.HIGHEST and w.l > 2.5:
			walls += 1
			var mid: Vector2 = w.a + w.along * w.l * 0.5 - w.n * 0.8
			low += 0 if near.call(mid).any(func(r): return is_equal_approx(r.y, w.h - Fuller.DEEP) and Fuller.clear(mid, 0.0, r.pts)) else 1
	t._check(b.full_roofs.size() >= 1500 and low < walls * 0.03, "the houses of the city have a wall round their roofs (%d, %d walls of %d without)" % [b.full_roofs.size(), low, walls])
	var out := []
	for r in b.roof_things + b.tanks:
		var p := Vector2(r.p.x, r.p.z)
		for f in near.call(p):
			# Where the map has a house in another, it stands on the higher one.
			if Geometry2D.is_point_in_polygon(p, f.pts) and r.p.y > f.y + 0.01 and r.p.y < f.y + 1.2 and not near.call(p).any(func(o): return absf(o.y - r.p.y) < 0.01 and Geometry2D.is_point_in_polygon(p, o.pts)):
				out.append(r)
	t._check(out.is_empty(), "what was on the roofs stands on them still (%d: %s)" % [out.size(), out.slice(0, 3)])
	var bad := []
	var kinds := {}
	for i in range(0, b.full_roofs.size(), 9):
		var r: Dictionary = b.full_roofs[i]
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
	var mid := PARTS[0]
	# As main.gd has the shops, near enough.
	var fronts: Array = Signs.shop_fronts(b.roads, b.shop_edges, [], b.in_building)
	var d: Node3D = Dressing.new()
	d.setup(b, fronts, [])
	t.root.add_child(d)
	d.set_process(false)
	d.finish(mid)
	Fuller._sorted(d)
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
			if b.ground.to_curb(p) <= 0.0 or b.in_building(p):
				continue
			var by := Rect2(p, Vector2.ZERO).grow(1.0)
			var flat: bool = Fuller._near_walls(d, by).any(func(w): return absf((p - w.a).dot(w.n)) < 0.3 and (p - w.a).dot(w.along) > 0.0 and (p - w.a).dot(w.along) < w.l)
			# Nor what is on a fire escape there.
			var on_escape: bool = Fuller._near(d, "escapes", by.grow(3.0)).any(func(e): return e.p.distance_to(p) < e.w * 0.5 + 1.3)
			if not flat and not on_escape:
				road.append([kind, p.round()])
	t._check(kinds.size() >= 14, "the walls of the city have all sorts on them (%s)" % [kinds])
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
	_uneven(t, b)
	_sidewalk(t, b, d, fronts)
	# In the windows, as the shader has them.
	var code := FileAccess.get_file_as_string("res://shaders/facade.gdshader")
	t._check(code.contains("float seed2 = hash(vec2(seed * 91.0, 4.2));") and code.contains("min(mix(0.44, 0.60, seed2), bay_w * 0.36)"), "the shader has windows as wide as fuller.gd takes them to be")
	t._check(code.contains("float home = hash(vec2(bay * 5.7, fl * 1.9) + seed * 110.0);") and code.contains("home < 0.27") and code.contains("float r = hash(vec2(bay, fl) + seed * 170.0);") and code.contains("r > 0.94"), "and lights and boards up the same ones")
	var dark := 0
	var all := 0
	for w in _of(b.upper_walls, mid, NEAR):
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
	# What is left behind goes little by little.
	d.finish(mid + Vector2(900, 0))
	var there := d._gone.reduce(func(n, tile): return n + tile.get_child_count(), 0) as int
	d._clear_away()
	var after := d._gone.reduce(func(n, tile): return n + tile.get_child_count(), 0) as int
	for i in there:
		d._clear_away()
	t._check(there > 500 and there - after == Dressing.AWAY and d._gone.is_empty(), "the tiles left behind are taken down a few things at a time (%d, %d after a frame)" % [there, after])
	d.free()

	# A yard between two houses: lines over it from wall to wall, and none through a house.
	var near: Array = b.upper_walls.filter(func(o): return o.a.distance_to(mid) < 150.0)
	var strung := 0
	var through := 0
	d = Dressing.new()
	d.setup(b, [], [])
	for w in _of(near, mid, NEAR):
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
			if Vector2(p.x, p.z).distance_to(PARTS[0]) < NEAR:
				all.append([kind, p])
	for i in all.size():
		for j in range(i + 1, all.size()):
			if all[i][1].distance_to(all[j][1]) < 0.5:
				twice.append([all[i], all[j][0]])
	t._check(all.size() > 150 and twice.is_empty(), "one thing to a window (%d; %s)" % [all.size(), twice.slice(0, 4)])
	var cooled := 0
	var walls := _of(b.upper_walls, PARTS[0], NEAR)
	for w in walls:
		cooled += w.get("cooled", {}).size()
	var there := 0
	for name in ["Coolers*", "Dishes*"]:
		for mi: MultiMeshInstance3D in d.find_children(name, "MultiMeshInstance3D", true, false):
			there += mi.get_meta("at").filter(func(at): return walls.any(func(w): return absf((Vector2(at.origin.x, at.origin.z) - w.a).dot(w.n)) < 0.02 and (Vector2(at.origin.x, at.origin.z) - w.a).dot(w.along) > 0.0 and (Vector2(at.origin.x, at.origin.z) - w.a).dot(w.along) < w.l + 0.02)).size()
	t._check(cooled > 40 and there >= cooled, "the air conditioners toward the street are all still there (%d picked, %d hung)" % [cooled, there])

## The walls within `far` meters of p.
static func _of(walls: Array, p: Vector2, far: float) -> Array:
	return walls.filter(func(w): return (w.a + w.along * w.l * 0.5).distance_to(p) < far)

## Some houses are crowded and some nearly bare, and so are some blocks.
static func _uneven(t: SceneTree, b) -> void:
	var lives: Array = b.full_roofs.map(func(r): return Fuller.life(r))
	t._check(lives.any(func(l): return l < 0.2) and lives.any(func(l): return l > 1.2), "houses differ in how much hangs out of them (%.2f to %.2f)" % [lives.min(), lives.max()])
	var blocks := {}
	for i in lives.size():
		blocks.get_or_add(Vector2i((b.full_roofs[i].pts[0] / 100.0).floor()), []).append(lives[i])
	var means: Array = blocks.values().filter(func(l): return l.size() >= 8).map(func(l): return l.reduce(func(x, y): return x + y) / l.size())
	means.sort()
	t._check(means.size() > 20 and means[int(means.size() * 0.9)] > means[int(means.size() * 0.1)] * 1.4, "and blocks from one another (%.2f to %.2f)" % [means[int(means.size() * 0.1)], means[int(means.size() * 0.9)]])

## In several parts of the city: no wash and no cable on a tower or a school, no cable across a window, and
## a room behind every open one.
static func _kinds(t: SceneTree) -> void:
	var b = t.les().builder
	var d: Node3D = Dressing.new()
	d.setup(b, Signs.shop_fronts(b.roads, b.shop_edges, [], b.in_building), [])
	var walls := []
	for p in PARTS:
		walls.append_array(_of(b.upper_walls, p, NEAR))
	for what in [Fuller.TOWER, Fuller.CIVIC]:  # wherever they are
		walls.append_array(b.upper_walls.filter(func(w): return w.house.what == what).slice(0, 120))
	var count := [0, 0, 0]
	var wrong := []
	var across := []
	var holes := []
	var cables := 0
	for w in walls:
		var out := {}
		Fuller._one_wall(out, w, d)
		var what: int = w.house.what
		count[what] += 1
		if what != Fuller.TENEMENT:
			for kind in out:
				if kind in ["sheet", "winpoles", "junction"] or what == Fuller.CIVIC and kind in ["windowbox", "rug", "leaner0", "leaner1", "leaner2", "leaner3", "openwin", "openwin2", "shutwin"]:
					wrong.append([kind, w.a.round()])
		var rooms: Array = out.get("room", [[]])[0]
		for kind in ["openwin", "openwin2", "shutwin"]:
			for at: Transform3D in out.get(kind, [[]])[0]:
				if not rooms.any(func(r): return r.origin.distance_to(at.origin) < 0.3):
					holes.append(at.origin.round())
		var win := Fuller.windows(w)
		if out.has("wire"):
			for i in out.wire[0].size():
				var at: Transform3D = out.wire[0][i]
				var to: Vector2 = Vector2(at.origin.x, at.origin.z) - w.a
				if out.wire[1][i] != Fuller.CABLE or to.dot(w.n) > 0.25:  # a clothesline, or what goes to another house
					continue
				cables += 1
				for k in 5:  # along the piece
					var q: Vector3 = at * Vector3(k * 0.25 - 0.5, 0, 0)
					var x: float = (Vector2(q.x, q.z) - w.a).dot(w.along)
					var y := fposmod(q.y, Fuller.FLOOR)
					if q.y > Fuller.FLOOR and x > 0.0 and x < w.l and absf(fposmod(x, win.wide) - win.wide * 0.5) < win.half - 0.02 and y > 0.95 and y < 2.6:
						across.append(q.round())
						break
	d.free()
	t._check(count.min() >= 40 and wrong.is_empty(), "no wash and no cables on a tower or a school (%s walls; %s)" % [count, wrong.slice(0, 5)])
	t._check(cables > 100 and across.is_empty(), "no cable runs across a window (%d pieces, %d do: %s)" % [cables, across.size(), across.slice(0, 4)])
	t._check(holes.is_empty(), "there is a room behind every open window (%s)" % [holes.slice(0, 4)])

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
	t._check(more != null and more.get_size() == Vector2(1024, 1024) and b.facade_material.get_shader_parameter("goods_more") == more, "there are more goods for the shops")
	var code := FileAccess.get_file_as_string("res://shaders/facade.gdshader")
	t._check(code.contains("vec4 candles(") and code.contains("trade_light(kind"), "a botanica has its candles, and each trade a light of its own")

## Electric meters by the front doors of the houses: on the pier beside the door, flat on the wall, off
## every sign, door, tag gate and prompt, and where nobody walks.
static func _meters(t: SceneTree) -> void:
	var box := StreetKit.mesh("meterstack").get_aabb()
	t._check(box.size.x < 0.36 and box.position.z > -0.01 and box.end.z < Fuller.METERS.z and box.size.y > 0.9, "two meters fit the pier beside a door (%s)" % box)
	var b = t.les().builder
	var bare := []
	var fronts: Array = Signs.shop_fronts(b.roads, b.shop_edges, [], b.in_building, [], bare)
	var spot: Dictionary = bare[bare.size() / 2]  # as if there were a gate to tag, or a job
	var all: Array = Houses.lay(bare, b.street_samples, [])
	var d: Node3D = Dressing.new()
	d.setup(b, fronts + all, [], [spot.xz])
	var out := {}
	Fuller._meters(out, all, d)
	var bad := []
	for at: Transform3D in out.meterstack[0]:
		var p := Vector2(at.origin.x, at.origin.z)
		var n := Vector2(at.basis.z.x, at.basis.z.z)
		var by_door := false
		for h in all:
			var side := Vector2(h.n.y, -h.n.x)
			if h.xz.distance_to(p) > 9.0 or h.n.dot(n) < 0.9 or absf((p - h.xz).dot(h.n)) > 0.5:
				continue
			var off := absf((p - h.xz).dot(side) - h.house.x) - ShopFront.HOUSE.x * 0.5 - box.size.x * 0.5
			by_door = by_door or off < 0.5
			if off < 0.0:
				bad.append(["on a door", p.round()])
		if not by_door:
			bad.append(["by no door", p.round()])
		if at.origin.y + box.end.y > 2.0:
			bad.append(["up at the signs", p.round()])
		if fronts.any(func(f): return f.n.dot(n) > 0.9 and absf((p - f.xz).dot(f.n)) < 0.5 and absf((p - f.xz).dot(f.n.orthogonal())) < 2.6):
			bad.append(["before a shop", p.round()])
		if not d._off_lines(p + n * Fuller.METERS.z, 0.1) or not d._off_ways(p) or spot.xz.distance_to(p) < 0.7:
			bad.append(["in the way", p.round()])
	t._check(out.meterstack[0].size() > 60 and bad.is_empty(), "there are meters by the doors of houses, in nobody's way (%d of %d; %s)" % [out.meterstack[0].size(), all.size(), bad.slice(0, 5)])
	d.free()
