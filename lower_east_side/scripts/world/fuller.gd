extends RefCounted
## What makes a block look lived in: roofs with a low wall round them and tar paper, ducts and wash
## lines on them (#122); pots, window boxes, fans, downspouts, cables, vents and clotheslines on the
## walls (#123); and shops that differ from the next one of their kind (#120, in facade.gdshader).
## For now one block has it, the one the game starts at: BLOCK.
##
## city_builder.gd asks covers() for each building and roof_of() for its roof; dressing.gd calls
## roofs() once and walls() for each tile. The pieces are in assets/street/upstairs.glb.

const StreetKit := preload("res://scripts/world/street_kit.gd")
const Tiles := preload("res://scripts/world/tiles.gd")

## Between Ludlow and Essex Street, Rivington and Delancey, in map meters.
const BLOCK: Array[Vector2] = [Vector2(-90, -112), Vector2(-36, -91), Vector2(-81.5, 26.5), Vector2(-136, 5)]

const DEEP := 0.95  # meters from the top of a parapet down to the roof
const THICK := 0.3  # how thick it is
const LOWEST := 6.0  # buildings this high have one, up to HIGHEST
const HIGHEST := 45.0
const FLOOR := 3.3  # meters from one story to the next (facade.gdshader)
const OVER_SHOPS := 4.02  # the lowest anything hangs on a wall, but for the cables: over the signs and the course above them
const LINE_FROM := 7.5  # and a clothesline
const REACH := Vector2(3.5, 16.0)  # from wall to wall, for one
const FRIED := ["PIZZA", "DUMPLINGS", "CHINESE FOOD", "TAQUERIA", "COFFEE SHOP", "BAGELS", "BAKERY"]  # shops with a kitchen
const CLOTHS := ["shirt", "trousers", "sheet", "sheet2", "towel", "socks"]
const WIDTH := {"shirt": 0.95, "trousers": 0.5, "sheet": 1.65, "sheet2": 1.4, "towel": 0.6, "socks": 0.7}  # on a line
const DYES: Array[Color] = [Color(1, 1, 1), Color(0.95, 0.9, 0.78), Color(0.5, 0.62, 0.85), Color(0.75, 0.25, 0.22), Color(0.3, 0.34, 0.45),
	Color(0.85, 0.72, 0.35), Color(0.45, 0.62, 0.5), Color(0.85, 0.6, 0.62), Color(0.28, 0.27, 0.27), Color(0.9, 0.9, 0.95)]
const SEEN := {"wire": 80.0, "socks": 60.0, "geranium": 60.0, "snake": 55.0, "can": 55.0, "hood": 60.0, "ventbox": 70.0, "junction": 50.0, "boxfan": 65.0,
	"windowbox": 70.0, "ac": 110.0, "ac2": 110.0, "downspout": 110.0, "spouthead": 70.0, "duct": 150.0, "ductfoot": 110.0, "ducthead": 150.0,
	"coop": 200.0, "roofduct": 170.0, "rooffan": 170.0, "skylight": 170.0, "condenser": 130.0}
const CABLE := Color(0.05, 0.05, 0.05, 0.0)
const ROPE := Color(0.75, 0.72, 0.66, 0.0)

## Whether the building with this outline is on the block.
static func covers(pts: PackedVector2Array) -> bool:
	var block := PackedVector2Array(BLOCK)
	for p in pts:
		if not Geometry2D.is_point_in_polygon(p, block):
			return false
	return true

# ---------------------------------------------------------------- roofs

## The top of a building `h` meters high with a low wall round its roof: {inner, y, floor, ring}: the
## outline inside that wall, how high the roof is, its triangles, and those of the wall's top. Empty
## where it has none.
static func roof_of(pts: PackedVector2Array, h: float) -> Dictionary:
	if h < LOWEST or h > HIGHEST:
		return {}
	for thick in [THICK, THICK * 0.6, THICK * 0.3]:  # a narrow part may have no room for a thick one
		var inside := Geometry2D.offset_polygon(pts, -thick, Geometry2D.JOIN_MITER)
		if inside.size() != 1 or inside[0].size() < 3:
			continue
		var inner: PackedVector2Array = inside[0]
		var flat := _triangles(inner)
		var ring := _ring(pts, inner)
		if not flat.is_empty() and not ring.is_empty():
			return {"inner": inner, "y": h - DEEP, "floor": flat, "ring": ring}
	return {}

static func area(pts: PackedVector2Array) -> float:
	var s := 0.0
	for i in pts.size():
		s += pts[i].cross(pts[(i + 1) % pts.size()])
	return absf(s) * 0.5

static func _triangles(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in Geometry2D.triangulate_polygon(pts):
		out.append(pts[i])
	return out

## What is between two outlines, one in the other: cut open where they are closest, so that it is one.
static func _ring(outer: PackedVector2Array, inner: PackedVector2Array) -> PackedVector2Array:
	var pairs := []
	for i in outer.size():
		for j in inner.size():
			pairs.append(Vector3(outer[i].distance_to(inner[j]), i, j))
	pairs.sort()
	var back := inner.duplicate()
	if Geometry2D.is_polygon_clockwise(outer) == Geometry2D.is_polygon_clockwise(inner):
		back.reverse()
	else:
		pairs = pairs.map(func(k): return Vector3(k.x, k.y, inner.size() - 1 - k.z))
	var want := area(outer) - area(inner)
	for k in pairs.slice(0, 6):
		var cut := PackedVector2Array()
		for i in outer.size() + 1:
			cut.append(outer[(int(k.y) + i) % outer.size()])
		for j in back.size() + 1:
			cut.append(back[(inner.size() - 1 - int(k.z) + j) % back.size()])
		var tris := _triangles(cut)
		var got := 0.0
		for i in range(0, tris.size(), 3):
			got += area(tris.slice(i, i + 3))
		if absf(got - want) < 0.02 + want * 0.01:
			return tris
	return PackedVector2Array()

## Which way a building runs: along its longest side.
static func along(pts: PackedVector2Array) -> Vector2:
	var best := Vector2.RIGHT * 0.01
	for i in pts.size():
		var e := pts[(i + 1) % pts.size()] - pts[i]
		if e.length() > best.length():
			best = e
	return best.normalized()

## What stands on the roofs besides what every roof has (city_builder.gd): `all` is its full_roofs.
static func roofs(d: Node3D, all: Array, fronts: Array) -> void:
	var by := {}  # tile -> kind -> [[Transform3D], [Color]]
	for r in all:
		var tile: Vector2i = Tiles.tile_of(r.pts[0])
		if not by.has(tile):
			by[tile] = {}
		_one_roof(by[tile], r, fronts.filter(func(f): return f.text in FRIED and Geometry2D.is_point_in_polygon(f.xz - f.n * 1.5, r.pts)).size())
	for tile in by:
		_hang(d, by[tile], "Roof_")

static func _one_roof(out: Dictionary, r: Dictionary, kitchens: int) -> void:
	var size := area(r.pts)
	if size < 40.0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([r.id, "fuller roof"])
	var stood: Array = r.stood.duplicate()
	var way := along(r.pts)
	var box := Rect2(r.pts[0], Vector2.ZERO)
	for p in r.pts:
		box = box.expand(p)
	var find := func(room: float, goes := 8) -> Vector2:
		for go in goes:
			var p := box.position + Vector2(rng.randf(), rng.randf()) * box.size
			if clear(p, room, r.pts) and stood.all(func(o): return Vector2(o.x, o.y).distance_to(p) > o.z + room):
				stood.append(Vector3(p.x, p.y, room))
				return p
		return Vector2.INF
	var stand := func(kind: String, room: float, loose := false) -> void:
		var p: Vector2 = find.call(room)
		if p != Vector2.INF:
			var turn := -way.angle() + (rng.randf() * TAU if loose else rng.randi() % 4 * PI / 2)
			_add(out, kind, Transform3D(Basis(Vector3.UP, turn), Vector3(p.x, r.y, p.y)), StreetKit.color(kind, p))
	for i in mini(kitchens, 2):
		stand.call("rooffan", 1.2)
		stand.call("roofduct", 1.75)
	if rng.randf() < 0.42 and size > 90.0:
		_wash(out, r, way, rng, stood, find)
	for i in clampi(roundi(size / 260.0), 1, 6):
		for w in [["skylight", 0.55, 1.15], ["pipes", 0.8, 0.5], ["condenser", 0.35, 0.75], ["pipes", 0.4, 0.5], ["coop", 0.16 if size > 120.0 and i == 0 else 0.0, 1.7], ["tarstuff", 0.3, 0.9], ["roofduct", 0.2, 1.75]]:
			if rng.randf() < w[1]:
				stand.call(w[0], w[2])
	if rng.randf() < 0.5:  # where people sit on a warm night
		var p: Vector2 = find.call(1.3, 14)
		if p != Vector2.INF:
			var a := rng.randf() * TAU
			for i in rng.randi_range(1, 3):
				var at := p + Vector2.from_angle(a + i * 2.0) * 0.85
				var kind: String = ["folding", "plasticchair", "folding"][i - 1]
				_add(out, kind, Transform3D(Basis(Vector3.UP, atan2(p.x - at.x, p.y - at.y) + rng.randf_range(-0.3, 0.3)), Vector3(at.x, r.y, at.y)), StreetKit.color(kind, at))
			_add(out, "milk", Transform3D(Basis(Vector3.UP, a).scaled(Vector3.ONE * 0.62), Vector3(p.x, r.y, p.y)), StreetKit.color("milk", p))
	if rng.randf() < 0.4:  # somebody's garden, by the wall
		var p: Vector2 = find.call(0.7, 14)
		if p != Vector2.INF:
			for i in rng.randi_range(2, 4):
				var at := p + Vector2(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5))
				_add(out, ["geranium", "can", "snake"][rng.randi() % 3], Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(at.x, r.y, at.y)), Color.WHITE)

## Whether p has `room` meters round it inside an outline.
static func clear(p: Vector2, room: float, pts: PackedVector2Array) -> bool:
	if not Geometry2D.is_point_in_polygon(p, pts):
		return false
	for i in pts.size():
		if Geometry2D.get_closest_point_to_segment(p, pts[i], pts[(i + 1) % pts.size()]).distance_to(p) < room:
			return false
	return true

## Two posts and the wash between them.
static func _wash(out: Dictionary, r: Dictionary, way: Vector2, rng: RandomNumberGenerator, stood: Array, find: Callable) -> void:
	for go in 6:
		var mid: Vector2 = find.call(1.4, 1)
		if mid == Vector2.INF:
			continue
		var half := rng.randf_range(1.9, 2.8)
		var dir := way if rng.randf() < 0.5 else way.orthogonal()
		var ends := [mid - dir * half, mid + dir * half]
		if not ends.all(func(p): return clear(p, 0.7, r.pts) and stood.all(func(o): return Vector2(o.x, o.y) == mid or Vector2(o.x, o.y).distance_to(p) > o.z + 0.6)):
			stood.pop_back()
			continue
		var turn := Basis(Vector3.UP, -dir.angle())
		for p in ends:
			_add(out, "linepost", Transform3D(turn, Vector3(p.x, r.y, p.y)), Color.WHITE)
			stood.append(Vector3(p.x, p.y, 0.6))
		for side in [-0.42, 0.42]:
			var off: Vector2 = Vector2(-dir.y, dir.x) * side
			line(out, Vector3(ends[0].x + off.x, r.y + 1.98, ends[0].y + off.y), Vector3(ends[1].x + off.x, r.y + 1.98, ends[1].y + off.y), 0.06, ROPE, rng, 0.85 if side > 0.0 else 0.5)
		return

# ---------------------------------------------------------------- walls

## A line that hangs a little from one point to another, and the wash on it: `full` is how much of it
## has some.
static func line(out: Dictionary, from: Vector3, to: Vector3, sag: float, color: Color, rng: RandomNumberGenerator, full := 0.0) -> void:
	var length := from.distance_to(to)
	var parts := clampi(roundi(length / 1.1), 1, 14) if sag > 0.0 else 1
	var at := func(t: float) -> Vector3: return from.lerp(to, t) + Vector3.DOWN * sag * 4.0 * t * (1.0 - t)
	for i in parts:
		bar(out, at.call(float(i) / parts), at.call(float(i + 1) / parts), color)
	var x := 0.45
	var turn := Basis(Vector3.UP, -Vector2(to.x - from.x, to.z - from.z).angle())
	while full > 0.0 and x < length - 1.0:
		var kind: String = CLOTHS[rng.randi() % CLOTHS.size()]
		var wide: float = WIDTH[kind]
		if x + wide > length - 0.3:
			break
		if rng.randf() < full:
			var dye := DYES[rng.randi() % DYES.size()] if kind != "sheet2" else DYES[rng.randi() % 2]
			dye.a = 0.0
			_add(out, kind, Transform3D(turn, at.call((x + wide * 0.5) / length)), dye.darkened(rng.randf() * 0.15))
		x += wide + rng.randf_range(0.04, 0.35)

## One straight piece of wire.
static func bar(out: Dictionary, a: Vector3, b: Vector3, color: Color, thick := 1.0) -> void:
	var x := b - a
	var z := x.cross(Vector3.UP if absf(x.normalized().y) < 0.9 else Vector3.RIGHT).normalized()
	_add(out, "wire", Transform3D(Basis(x, z.cross(x).normalized() * thick, z * thick), (a + b) * 0.5), color)

## As facade.gdshader has it, to know what it draws.
static func hash21(p: Vector2) -> float:
	var q := Vector3(fposmod(p.x * 0.1031, 1.0), fposmod(p.y * 0.1031, 1.0), fposmod(p.x * 0.1031, 1.0))
	q += Vector3.ONE * q.dot(Vector3(q.y, q.z, q.x) + Vector3.ONE * 33.33)
	return fposmod((q.x + q.y) * q.z, 1.0)

## The windows of a wall, as facade.gdshader lays them out: {n, wide, half}: how many side by side,
## meters from one to the next, and half as wide as one is.
static func windows(w: Dictionary) -> Dictionary:
	var n := maxf(1.0, floorf(w.l / lerpf(2.0, 2.9, w.seed) + 0.35))
	return {"n": int(n), "wide": w.l / n, "half": minf(lerpf(0.44, 0.60, hash21(Vector2(w.seed * 91.0, 4.2))), w.l / n * 0.36)}

## Whether somebody has the light on there at night; and whether a window is boarded up.
static func lit(w: Dictionary, bay: int, story: int) -> bool:
	return hash21(Vector2(bay * 5.7, story * 1.9) + Vector2.ONE * w.seed * 110.0) < 0.28
static func boarded(w: Dictionary, bay: int, story: int) -> bool:
	return hash21(Vector2(bay, story) + Vector2.ONE * w.seed * 170.0) > 0.93

## Everything on the walls of a tile. `d`: dressing.gd.
static func walls(d: Node3D, node: Node3D, tile: Vector2i) -> void:
	var mine: Array = d._walls.get(tile, []).filter(func(w): return w.has("full"))
	if mine.is_empty():
		return
	var out := {}
	var near := []
	var fronts := []
	for x in range(-1, 2):
		for y in range(-1, 2):
			near.append_array(d._walls.get(tile + Vector2i(x, y), []))
			fronts.append_array(d._fronts.get(tile + Vector2i(x, y), []))
	for w in mine:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([Vector2i(((w.a + w.along * w.l * 0.5) * 8.0).round()), "upstairs"])
		var escapes: Array = d._escapes.get(tile, []).filter(func(e): return e.n.dot(w.n) > 0.9 and absf((e.p - w.a).dot(w.n)) < 0.3 and d.has_escape(e) and (e.p - w.a).dot(w.along) > 0.0 and (e.p - w.a).dot(w.along) < w.l)
		var signs := fronts.filter(func(f): return absf((f.xz - w.a).dot(w.n)) < 0.8 and f.n.dot(w.n) > 0.9)
		var used: Array[Vector2] = []  # stretches of the wall between the windows with something on them
		for f in signs:
			if d.neon_at(f) >= 0:
				var b := Basis(Vector3.UP, atan2(f.n.x, f.n.y))
				var x: float = (f.xz + Vector2(b.x.x, b.x.z) * 2.55 - w.a).dot(w.along)
				used.append(Vector2(x - 0.3, x + 0.3))
		for e in escapes:
			var x: float = (e.p - w.a).dot(w.along)
			used.append(Vector2(x - e.w * 0.5 - 0.1, x + e.w * 0.5 + 0.1))
			_on_escape(out, w, e, rng)
		_duct(out, w, signs, near, used, d)
		_in_windows(out, w, escapes, rng)
		_between(out, w, signs, used, rng)
		_lines(out, w, near, rng, d)
	_hang(node, out, "Up_")

static func _turn(w: Dictionary) -> Basis:
	return Basis(Vector3.UP, atan2(w.n.x, w.n.y))

## A point on a wall: `x` meters along it, `y` high, `off` out from it.
static func on(w: Dictionary, x: float, y: float, off := 0.0) -> Vector3:
	var p: Vector2 = w.a + w.along * x + w.n * off
	return Vector3(p.x, y, p.y)

## Air conditioners of three kinds, fans and boxes of flowers, more of one or the other by the house.
static func _in_windows(out: Dictionary, w: Dictionary, escapes: Array, rng: RandomNumberGenerator) -> void:
	var win := windows(w)
	var cool := rng.randf_range(0.07, 0.28)
	var green := rng.randf_range(0.0, 0.03) if rng.randf() < 0.45 else rng.randf_range(0.08, 0.18)
	var turn := _turn(w)
	for story in range(1, int((w.h - 1.0) / FLOOR)):
		for bay in win.n:
			var roll := rng.randf()
			var which := rng.randf()
			var dirt := rng.randf()
			var x: float = (bay + 0.5) * win.wide
			if roll > cool + green or boarded(w, bay, story):
				continue
			var p := on(w, x, story * FLOOR + 0.88)
			if escapes.any(func(e): return absf((e.p - w.a).dot(w.along) - x) < e.w * 0.5 + 0.7):
				continue
			if roll > cool:
				_add(out, "windowbox", Transform3D(turn, p), Color.WHITE)
			elif not lit(w, bay, story):
				if which < 0.16:
					_add(out, "boxfan", Transform3D(turn, p + turn.x * (win.half - 0.33) * (1.0 if dirt < 0.5 else -1.0)), Color.WHITE.darkened(dirt * 0.3))
				else:
					_add(out, "ac" if which < 0.6 else "ac2", Transform3D(turn.scaled_local(Vector3(win.half * 2.0 / 1.02, 1, 1)), p), Color.WHITE.lerp(Color(0.62, 0.55, 0.42), dirt).darkened(which * 0.3))

## Vents over the shops, a pipe for the rain, and the cables nobody ever took down.
static func _between(out: Dictionary, w: Dictionary, signs: Array, used: Array[Vector2], rng: RandomNumberGenerator) -> void:
	var win := windows(w)
	var turn := _turn(w)
	var top: float = w.h - 1.05  # under the cornice
	var gap: float = win.wide * 0.5 - win.half - 0.12  # from halfway between two windows to the stone round one
	var vents: float = [0.0, 0.07, 0.2][rng.randi() % 3]  # some houses have none
	for k in range(1, win.n):
		var x: float = k * win.wide
		var cooks: bool = signs.any(func(f): return f.text in FRIED and absf((f.xz - w.a).dot(w.along) - x) < 2.6)
		var roll := rng.randf()
		var kind := "hood" if roll < (0.5 if cooks else vents * 0.5) else "ventbox" if roll < (0.6 if cooks else vents) else ""
		var wide := 0.2 if kind == "hood" else 0.35
		if kind != "" and gap > wide and used.all(func(u): return x + wide < u.x or x - wide > u.y):
			_add(out, kind, Transform3D(turn, on(w, x, OVER_SHOPS + 0.2 + rng.randf() * 0.5)), Color.WHITE.darkened(rng.randf() * 0.4))
			used.append(Vector2(x - wide, x + wide))
	if w.l > 5.0 and rng.randf() < 0.6 and win.wide * 0.5 - win.half > 0.4:
		var x: float = 0.17 if rng.randf() < 0.5 else w.l - 0.17
		if used.all(func(u): return x + 0.1 < u.x or x - 0.1 > u.y):
			var from := OVER_SHOPS - 0.45
			var n := maxi(1, roundi((top - from) / 3.3))
			var paint := Color(0.75, 0.75, 0.75).darkened(rng.randf() * 0.5)
			for i in n:
				_add(out, "downspout", Transform3D(turn.scaled_local(Vector3(1, (top - 0.25 - from) / n / 3.3, 1)), on(w, x, from + i * (top - 0.25 - from) / n)), paint)
			_add(out, "spouthead", Transform3D(turn, on(w, x, top - 0.28)), paint)
			used.append(Vector2(x - 0.1, x + 0.1))
	if w.l > 6.0 and rng.randf() < 0.65:
		# Along over the shops, from a box, and up at one end to the roof.
		var y := OVER_SHOPS - 0.32 + rng.randf() * 0.12
		var from: float = rng.randf_range(0.5, w.l * 0.3)
		var pins := maxi(1, roundi((w.l - 0.4 - from) / 2.6))
		for i in pins:
			line(out, on(w, lerpf(from, w.l - 0.4, float(i) / pins), y, 0.03), on(w, lerpf(from, w.l - 0.4, float(i + 1) / pins), y, 0.03), rng.randf_range(0.03, 0.09), CABLE, rng)
		_add(out, "junction", Transform3D(turn, on(w, from, y)), Color.WHITE.darkened(rng.randf() * 0.4))
		var up: float = roundi(rng.randf_range(0.0, win.n)) * win.wide
		up = clampf(up, from + 0.1, w.l - 0.4) if up < 0.5 or up > w.l - 0.5 else up
		if up > from:
			bar(out, on(w, up, y - 0.02, 0.03), on(w, up, top, 0.03), CABLE)

## A kitchen's duct, up a wall that isn't on the street: one for a building, on the wall next to the shop.
static func _duct(out: Dictionary, w: Dictionary, signs: Array, near: Array, used: Array[Vector2], d: Node3D) -> void:
	if faces_street(d, w):
		return
	var win := windows(w)
	if win.wide * 0.5 - win.half < 0.44 or win.n < 2:
		return
	var mid: Vector2 = w.a + w.along * w.l * 0.5
	var best := Vector2.INF
	for x in range(-1, 2):
		for y in range(-1, 2):
			for f in d._fronts.get(Tiles.tile_of(mid) + Vector2i(x, y), []):
				if f.text in FRIED and f.xz.distance_to(mid) < minf(28.0, best.distance_to(mid)) \
						and near.any(func(o): return o.seed == w.seed and o.h == w.h and o.n.dot(f.n) > 0.9 and Geometry2D.get_closest_point_to_segment(f.xz, o.a, o.a + o.along * o.l).distance_to(f.xz) < 0.8):
					best = f.xz
	if best == Vector2.INF:
		return
	for o in near:  # another of its walls is nearer
		if o.seed == w.seed and o.h == w.h and o != w and not faces_street(d, o) and o.l >= 4.0 and (o.a + o.along * o.l * 0.5).distance_to(best) < mid.distance_to(best):
			return
	var at: float = clampi(roundi((best - w.a).dot(w.along) / win.wide), 1, win.n - 1) * win.wide
	if used.any(func(u): return at + 0.4 > u.x and at - 0.4 < u.y):
		return
	used.append(Vector2(at - 0.45, at + 0.45))
	var turn := _turn(w)
	var from := OVER_SHOPS + 1.05
	var top: float = w.h - 0.2
	var n := maxi(1, roundi((top - from) / 1.65))
	_add(out, "ductfoot", Transform3D(turn, on(w, at, from - 0.7)), Color.WHITE)
	for i in n:
		_add(out, "duct", Transform3D(turn.scaled_local(Vector3(1, (top - from) / n / 1.65, 1)), on(w, at, from + i * (top - from) / n)), Color.WHITE)
	_add(out, "ducthead", Transform3D(turn, on(w, at, top)), Color.WHITE)

## Whether a wall is on a street, not on a yard.
static func faces_street(d: Node3D, w: Dictionary) -> bool:
	for part in [0.15, 0.5, 0.85]:
		for far in [2.0, 5.0, 8.0, 11.0]:
			if d._b.ground.to_curb(w.a + w.along * w.l * part + w.n * far) > 0.0:
				return true
	return false

## Pots at the end of a landing where no steps are, and wash over its railing.
static func _on_escape(out: Dictionary, w: Dictionary, e: Dictionary, rng: RandomNumberGenerator) -> void:
	var turn := _turn(w)
	var x: float = (e.p - w.a).dot(w.along)
	var win := windows(w)
	var bay := int(floorf(win.n * 0.5))
	# The landing's own right is against or along the wall's meters.
	var way := 1.0 if turn.x.x * w.along.x + turn.x.z * w.along.y > 0.0 else -1.0
	for story in range(1, e.floors):
		var y := story * FLOOR + 0.6
		var free := way if story % 2 == 0 else -way  # the steps begin at the other end
		if rng.randf() < 0.38:
			for i in rng.randi_range(1, 3):
				_add(out, ["geranium", "snake", "can"][rng.randi() % 3], Transform3D(Basis(Vector3.UP, rng.randf() * TAU), on(w, x + free * (e.w * 0.5 - 0.24), y + 0.02, 0.24 + i * 0.19 + rng.randf() * 0.04)), Color.WHITE)
		if rng.randf() < 0.3 and not lit(w, bay, story) and not lit(w, bay - 1, story):
			var from: float = x - e.w * 0.5 + 0.2
			while from < x + e.w * 0.5 - 0.9:
				var kind: String = ["shirt", "towel", "trousers", "socks", "sheet2", "towel"][rng.randi() % 6]
				if from + WIDTH[kind] > x + e.w * 0.5 - 0.1:
					break
				if rng.randf() < 0.6:
					var dye := DYES[rng.randi() % DYES.size()]
					dye.a = 0.0
					_add(out, kind, Transform3D(turn, on(w, from + WIDTH[kind] * 0.5, y + 0.95, 1.11)), dye)
				from += WIDTH[kind] + 0.12

## Clotheslines from a wall to the one across a yard, over what is lower between them.
static func _lines(out: Dictionary, w: Dictionary, near: Array, rng: RandomNumberGenerator, d: Node3D) -> void:
	if w.l < 3.0:
		return
	var win := windows(w)
	for story in range(2, int((w.h - 1.0) / FLOOR)):
		for k in range(1, win.n):
			if rng.randf() > 0.42:
				continue
			var a: Vector2 = w.a + w.along * k * win.wide
			var y: float = story * FLOOR + 1.5 + rng.randf() * 0.5
			var hit := across(a, w.n, y, near)
			if hit.is_empty() or hit.o.n.dot(w.n) > -0.85 or hit.o.h < y + 1.0 or w.a.x + w.a.y * 0.31 > hit.o.a.x + hit.o.a.y * 0.31:
				continue
			var b: Vector2 = a + w.n * hit.far
			if hit.far < REACH.x or hit.far > REACH.y or y < LINE_FROM or d._b.ground.to_curb((a + b) * 0.5) > -1.0:
				continue
			line(out, Vector3(a.x, y, a.y), Vector3(b.x, y + rng.randf_range(-0.3, 0.3), b.y), hit.far * 0.03, ROPE, rng, 0.0 if rng.randf() < 0.2 else rng.randf_range(0.45, 0.9))

## The first wall in the way from p along dir at height y: {o: the wall, far}, or nothing.
static func across(p: Vector2, dir: Vector2, y: float, near: Array) -> Dictionary:
	var best := {}
	for o in near:
		if o.h < y - 1.6:  # the wash hangs over it
			continue
		var hit = Geometry2D.segment_intersects_segment(p + dir * 0.1, p + dir * (REACH.y + 1.0), o.a, o.a + o.along * o.l)
		if hit != null and (best.is_empty() or p.distance_to(hit) < best.far):
			best = {"o": o, "far": p.distance_to(hit)}
	return best

static func _add(out: Dictionary, kind: String, at: Transform3D, tint: Color) -> void:
	if not out.has(kind):
		out[kind] = [[], []]
	out[kind][0].append(at)
	out[kind][1].append(tint)

static func _hang(node: Node3D, out: Dictionary, as_name: String) -> void:
	var d = node if node.has_method("_spread") else node.get_parent()
	for kind in out:
		d._spread(node, as_name + kind, StreetKit.mesh(kind), out[kind][0], out[kind][1], SEEN.get(kind, 90.0))
