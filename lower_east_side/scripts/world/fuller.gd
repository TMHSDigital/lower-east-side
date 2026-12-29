extends RefCounted
## What makes the city look lived in: roofs with a low wall round them and tar paper, ducts and wash
## lines on them (#122); pots, window boxes, fans, downspouts, cables, vents and clotheslines on the
## walls (#123), with people at some windows; and shops that differ from the next one of their kind
## (#120, in facade.gdshader), with goods out on the sidewalk.
## How much of it a house has goes by what it is (house, quiet), by the house and by the block (life).
##
## city_builder.gd asks house() for each building and roof_of() for its roof; dressing.gd calls
## roofs() once and jobs() for each tile. The pieces are in assets/street/upstairs.glb.

const StreetKit := preload("res://scripts/world/street_kit.gd")
const Tiles := preload("res://scripts/world/tiles.gd")

## What a building is. Nobody hangs the wash out of a school; and in a tower or the city's own housing
## there is an air conditioner here and a flower box there, but no line, no cable and no kitchen's duct.
enum { TENEMENT, TOWER, CIVIC }
const CIVIC_TAGS := ["school", "church", "synagogue", "hospital", "office", "commercial", "warehouse", "industrial", "train_station", "fire_station",
	"sports_centre", "parking", "garage", "bank", "transportation", "shed", "service", "toilets"]
const CIVIC_NAMES := ["church", "synagogue", "congregation", "school", "p.s. ", "temple", "library", "museum", "center", "settlement", "fdny", "hospital", "power house",
	"substation", "bridge arch", "memorial", "shul", "pier ", "dsny", "bmcr"]
const TALL := 27.0  # meters: from here up it is a tower
const ESTATE := Vector2(350.0, 13.0)  # square meters and height from which a house that stands by itself is one of a row of them on a lawn...
const CORNERS := 12  # ...if it has as many: crosses and zigzags
const BLOCKS := 95.0  # meters: how far it is from a crowded corner of the city to a quiet one, about

const DEEP := 0.95  # meters from the top of a parapet down to the roof
const THICK := 0.3  # how thick it is
const LOWEST := 6.0  # buildings this high have one, up to HIGHEST
const HIGHEST := 45.0
const FLOOR := 3.3  # meters from one story to the next (facade.gdshader)
const OVER_SHOPS := 4.02  # the lowest anything hangs on a wall, but for the cables: over the signs and the course above them
const UNDER_SILL := 3.8  # meters over a floor: under the sills of the next, with the lintels 0.7 below
const LINE_FROM := 7.5  # and a clothesline
const REACH := Vector2(3.5, 16.0)  # from wall to wall, for one
const FRIED := ["PIZZA", "DUMPLINGS", "CHINESE FOOD", "TAQUERIA", "COFFEE SHOP", "BAGELS", "BAKERY"]  # shops with a kitchen
const CLOTHS := ["shirt", "trousers", "sheet", "sheet2", "towel", "socks"]
const WIDTH := {"shirt": 0.95, "trousers": 0.5, "sheet": 1.65, "sheet2": 1.4, "towel": 0.6, "socks": 0.7}  # on a line
const DYES: Array[Color] = [Color(1, 1, 1), Color(0.93, 0.86, 0.68), Color(0.22, 0.38, 0.75), Color(0.62, 0.10, 0.09), Color(0.13, 0.16, 0.30),
	Color(0.88, 0.62, 0.14), Color(0.20, 0.46, 0.30), Color(0.82, 0.38, 0.45), Color(0.12, 0.12, 0.13), Color(0.9, 0.9, 0.95)]
## How far off they are drawn, in meters: less than the 160 to the next tile that may be bare.
const SEEN := {"wire": 52.0, "socks": 48.0, "geranium": 48.0, "snake": 42.0, "can": 42.0, "hood": 45.0, "ventbox": 45.0, "junction": 35.0, "meterstack": 40.0, "boxfan": 50.0,
	"windowbox": 55.0, "ac": 95.0, "ac2": 95.0, "downspout": 75.0, "spouthead": 50.0, "duct": 100.0, "ductfoot": 75.0, "ducthead": 100.0,
	"coop": 85.0, "roofduct": 85.0, "rooffan": 85.0, "skylight": 80.0, "condenser": 75.0,
	"vine": 50.0, "openwin": 65.0, "openwin2": 65.0, "shutwin": 60.0, "pillow": 42.0, "leaner0": 60.0, "leaner1": 60.0, "leaner2": 60.0, "leaner3": 60.0,
	"rug": 85.0, "winpoles": 55.0, "tubplant": 60.0, "room": 60.0, "aerial": 105.0, "bigdish": 90.0, "bigvent": 90.0, "pipes": 60.0, "tarstuff": 60.0, "folding": 60.0, "linepost": 70.0, "milk": 60.0, "plasticchair": 60.0}
const SQUARE := 32.0  # meters: walls and fronts are looked up by squares of this
const STRIP := 40.0  # meters, dressing.gd's CELL
const LEANERS := 4  # people in assets/street/leaners.glb
## What a shop puts out before its window, first to last.
const OUT := {"GROCERY": ["fruitstand", "vegstand", "flowers"], "DELI": ["flowers", "fruitstand"], "FISH MARKET": ["fishbox", "fishbox"], "99c STORE": ["bargain", "brooms", "luggage"],
	"DISCOUNT": ["luggage", "bargain", "brooms"], "HARDWARE": ["brooms"], "THRIFT": ["rack", "dinette", "rack"], "SHOE REPAIR": ["shoetable"], "RECORDS": ["recordbin"],
	"FURNITURE": ["dinette", "rugs"], "BOTANICA": ["herbs", "flowers"]}
const METERS := Vector3(0.17, 0.80, 0.25)  # half as wide, over the ground, and how far off the wall
const PASS := 1.4  # meters of sidewalk left between that and what stands along the curb
const CURTAINS: Array[Color] = [Color(1, 1, 1), Color(0.75, 0.85, 1.0), Color(1.0, 0.55, 0.5), Color(0.7, 1.0, 0.75), Color(1.0, 0.85, 0.45), Color(0.55, 0.5, 0.5)]
const CABLE := Color(0.05, 0.05, 0.05, 0.0)
const ROPE := Color(0.75, 0.72, 0.66, 0.0)

## What all walls and the roof of a building know of it: {pts, h, seed, what}, from the map's own words.
static func house(pts: PackedVector2Array, h: float, own: float, tags: Dictionary) -> Dictionary:
	var called := String(tags.get("name", "")).to_lower()
	var what := TENEMENT
	if String(tags.get("building", "")) in CIVIC_TAGS or tags.get("building") != "apartments" and CIVIC_NAMES.any(func(n): return called.contains(n)):
		what = CIVIC
	elif h >= TALL or String(tags.get("building", "")) == "hotel" or called.contains("hotel"):
		what = TOWER
	return {"pts": pts, "h": h, "seed": own, "what": what}

## What it is, once the city stands: one of many corners with nothing against its walls is the city's own housing, as a
## tower is, however low.
static func sort_of(house_: Dictionary, d: Node3D) -> int:
	if house_.what == TENEMENT and not house_.has("alone"):
		house_["alone"] = house_.h >= ESTATE.y and house_.pts.size() >= CORNERS and area(house_.pts) >= ESTATE.x and _alone(house_.pts, d)
		if house_.alone:
			house_.what = TOWER
	return house_.what

static func _alone(pts: PackedVector2Array, d: Node3D) -> bool:
	var round_ := 0.0
	var shared := 0.0
	for i in pts.size():
		var e := pts[(i + 1) % pts.size()] - pts[i]
		if e.length() < 1.0:
			continue
		var n := e.orthogonal().normalized()
		var mid := pts[i] + e * 0.5
		if Geometry2D.is_point_in_polygon(mid + n * 0.05, pts):
			n = -n
		round_ += e.length()
		shared += e.length() if d._b.in_building(mid + n * 1.5) else 0.0
	return shared < round_ * 0.1

## How much people have put out of a house, from 0.1, nearly nothing, to 1.9: the same all round it. Some
## blocks have more of it than others.
static func life(w: Dictionary) -> float:
	var h: Dictionary = w.house
	if not h.has("life"):
		var r := hash21(Vector2(h.seed * 37.0, 9.1))
		var some := 0.12 if r < 0.2 else lerpf(0.7, 1.1, (r - 0.2) / 0.3) if r < 0.5 else lerpf(1.3, 1.9, (r - 0.5) / 0.5)
		h["life"] = clampf(some * lerpf(0.55, 1.25, busy(h.pts[0])), 0.08, 1.9)
	return h.life

## 0 to 1, how crowded the city is round p.
static func busy(p: Vector2) -> float:
	var q := p / BLOCKS + Vector2(3.4, 7.9)
	var c := q.floor()
	var t := (q - c) * (q - c) * (Vector2(3, 3) - (q - c) * 2.0)
	return lerpf(lerpf(hash21(c), hash21(c + Vector2(1, 0)), t.x), lerpf(hash21(c + Vector2(0, 1)), hash21(c + Vector2.ONE), t.x), t.y)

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
		var near := INF
		var which := 0
		for j in inner.size():
			var far := outer[i].distance_squared_to(inner[j])
			if far < near:
				near = far
				which = j
		pairs.append(Vector3(near, i, which))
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
## Sorts the roofs by tiles, with the number of kitchens under each. What stands on them comes with the
## rest of a tile (jobs): all of it at once took a third of a second at the start.
static func roofs(d: Node3D, all: Array, fronts: Array) -> void:
	# The kitchens by squares: asking every shop at every roof took seconds.
	var kitchens := {}
	for f in fronts:
		if f.text in FRIED:
			var p: Vector2 = f.xz - f.n * 1.5
			kitchens.get_or_add(Vector2i((p / SQUARE).floor()), []).append(p)
	var by := {}
	for r in all:
		var box := box_of(r.pts)
		var cooks := 0
		for c in _squares(box):
			for p: Vector2 in kitchens.get(c, []):
				cooks += 1 if box.has_point(p) and Geometry2D.is_point_in_polygon(p, r.pts) else 0
		by.get_or_add(Tiles.tile_of(r.pts[0]), []).append([r, cooks])
	d.set_meta("fuller_roofs", by)

static func box_of(pts: PackedVector2Array) -> Rect2:
	var box := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		box = box.expand(p)
	return box

static func _one_roof(out: Dictionary, r: Dictionary, kitchens: int) -> void:
	var size := area(r.pts)
	if size < 40.0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([r.id, "fuller roof"])
	var stood: Array = r.stood.duplicate()
	var way := along(r.pts)
	var box := box_of(r.pts)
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
	var homes: bool = r.house.what == TENEMENT  # where people go up on the roof
	for i in mini(kitchens, 2):
		stand.call("rooffan", 1.2)
		stand.call("roofduct", 1.75)
	if homes and rng.randf() < 0.42 and size > 90.0:
		_wash(out, r, way, rng, stood, find)
	for i in clampi(roundi(size / 260.0), 1, 6):
		for w in [["skylight", 0.55, 1.15], ["pipes", 0.8, 0.5], ["condenser", 0.35, 0.75], ["pipes", 0.4, 0.5], ["bigdish", 0.1 if size > 90.0 and i == 0 else 0.0, 1.35], ["coop", 0.16 if homes and size > 120.0 and i == 0 else 0.0, 1.7], ["tarstuff", 0.3, 0.9], ["roofduct", 0.2, 1.75]]:
			if rng.randf() < w[1]:
				stand.call(w[0], w[2])
	if homes and rng.randf() < 0.5:  # where people sit on a warm night
		var p: Vector2 = find.call(1.3, 14)
		if p != Vector2.INF:
			var a := rng.randf() * TAU
			for i in rng.randi_range(1, 3):
				var at := p + Vector2.from_angle(a + i * 2.0) * 0.85
				var kind: String = ["folding", "plasticchair", "folding"][i - 1]
				_add(out, kind, Transform3D(Basis(Vector3.UP, atan2(p.x - at.x, p.y - at.y) + rng.randf_range(-0.3, 0.3)), Vector3(at.x, r.y, at.y)), StreetKit.color(kind, at))
			_add(out, "milk", Transform3D(Basis(Vector3.UP, a).scaled(Vector3.ONE * 0.62), Vector3(p.x, r.y, p.y)), StreetKit.color("milk", p))
	if homes and rng.randf() < 0.4:  # somebody's garden, by the wall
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
static func line(out: Dictionary, from: Vector3, to: Vector3, sag: float, color: Color, rng: RandomNumberGenerator, full := 0.0, thick := 1.0) -> void:
	var length := from.distance_to(to)
	var parts := clampi(roundi(length / 1.5), 1, 11) if sag > 0.0 else 1
	var at := func(t: float) -> Vector3: return from.lerp(to, t) + Vector3.DOWN * sag * 4.0 * t * (1.0 - t)
	for i in parts:
		bar(out, at.call(float(i) / parts), at.call(float(i + 1) / parts), color, thick)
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

## Everything on the walls and roofs of a tile, in small pieces: one for each of them and then one for each kind of
## thing on them, so that no frame has to wait for a whole tile of it. `d`: dressing.gd.
static func jobs(d: Node3D, node: Node3D, tile: Vector2i) -> Array:
	var mine: Array = d._walls.get(tile, [])
	var tops: Array = d.get_meta("fuller_roofs", {}).get(tile, [])
	var doors: Array = d._fronts.get(tile, []).filter(func(f): return f.has("house"))
	if mine.is_empty() and tops.is_empty() and doors.is_empty():
		return []
	var up := {}
	var out := {}
	var all: Array = mine.map(func(w): return func(): _one_wall(out, w, d))
	if not doors.is_empty():
		all.append(func(): _meters(out, doors, d))
	for t in tops:
		all.append(func(): _one_roof(up, t[0], t[1]))
	all.append(func():
		for kind in out:
			for some in _parts(out[kind]):
				d._jobs.push_front([tile, func(): _hang(node, {kind: some}, "Up_")])
		for kind in up:
			d._jobs.push_front([tile, func(): _hang(node, {kind: up[kind]}, "Roof_")]))
	return all

## The walls and shop fronts of the city by the squares of SQUARE meters they are in, sorted once: what
## is near a wall would take far too long to find among all of them.
static func _sorted(d: Node3D) -> Dictionary:
	if d.has_meta("fuller_near"):
		return d.get_meta("fuller_near")
	var by := {"walls": {}, "fronts": {}, "escapes": {}}
	var id := 0
	for tile in d._walls:
		for w in d._walls[tile]:
			var box := Rect2(w.a, Vector2.ZERO).expand(w.a + w.along * w.l)
			w["box"] = box
			w["id"] = id
			id += 1
			for c in _squares(box):
				by.walls.get_or_add(c, []).append(w)
	for tile in d._fronts:
		for f in d._fronts[tile]:
			by.fronts.get_or_add(Vector2i((f.xz / SQUARE).floor()), []).append(f)
	for tile in d._escapes:
		for e in d._escapes[tile]:
			by.escapes.get_or_add(Vector2i((e.p / SQUARE).floor()), []).append(e)
	d.set_meta("fuller_near", by)
	return by

static func _squares(box: Rect2) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var to := Vector2i((box.end / SQUARE).floor())
	for x in range(floori(box.position.x / SQUARE), to.x + 1):
		for y in range(floori(box.position.y / SQUARE), to.y + 1):
			out.append(Vector2i(x, y))
	return out

static func _near_walls(d: Node3D, box: Rect2) -> Array:
	var by: Dictionary = _sorted(d).walls
	var had := {}  # a long one is in several squares
	for c in _squares(box):
		for w in by.get(c, []):
			if w.box.grow(0.01).intersects(box):
				had[w.id] = w
	return had.values()

static func _near(d: Node3D, what: String, box: Rect2) -> Array:
	var by: Dictionary = _sorted(d)[what]
	var out := []
	for c in _squares(box):
		out.append_array(by.get(c, []))
	return out

static func _one_wall(out: Dictionary, w: Dictionary, d: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Vector2i(((w.a + w.along * w.l * 0.5) * 8.0).round()), "upstairs"])
	_sorted(d)
	w["ducts"] = []
	var kind := sort_of(w.house, d)
	var near := _near_walls(d, w.box.grow(REACH.y + 1.0))
	var escapes: Array = _near(d, "escapes", w.box.grow(1.0)).filter(func(e): return e.n.dot(w.n) > 0.9 and absf((e.p - w.a).dot(w.n)) < 0.3 and d.has_escape(e) and (e.p - w.a).dot(w.along) > 0.0 and (e.p - w.a).dot(w.along) < w.l)
	var signs := _near(d, "fronts", w.box.grow(3.0)).filter(func(f): return absf((f.xz - w.a).dot(w.n)) < 0.8 and f.n.dot(w.n) > 0.9 and (f.xz - w.a).dot(w.along) > -3.0 and (f.xz - w.a).dot(w.along) < w.l + 3.0)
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
	_duct(out, w, signs, used, d)
	var taken := {}  # windows with something in them: Vector2i(story, bay)
	_street_kitchen(out, w, signs, used, taken, escapes, rng, d)
	if kind != CIVIC:
		_in_windows(out, w, escapes, taken, rng, d)
	if kind == TENEMENT:
		_between(out, w, signs, used, rng)
		_droop(out, w, near, escapes, rng)
		_lines(out, w, near, rng, d)

## The electric meters of a house, on the brick pier beside its front door: some have theirs in the
## cellar. The only thing here that hangs at arm's height, so it lies flat on the wall and is left out
## wherever somebody walks close by, a door opens or the player has something to do.
static func _meters(out: Dictionary, houses: Array, d: Node3D) -> void:
	for f in houses:
		if hash21(f.xz * 0.53) < 0.25:
			continue
		var p := meters_at(f)
		var before: Vector2 = p + f.n * METERS.z
		if d._b.in_building(before) or not d._b.in_building(p - f.n * 0.3 + Vector2(f.n.y, -f.n.x) * METERS.x) or not d._b.in_building(p - f.n * 0.3 - Vector2(f.n.y, -f.n.x) * METERS.x):
			continue  # past the corner of the house, or in the next one
		if not d._off_doors(p, METERS.x) or not d._off_ways(p) or not d._off_lines(before, 0.1) or not d._clear(before, 0.1):
			continue
		if _near(d, "fronts", Rect2(p, Vector2.ZERO).grow(3.0)).any(func(o): return not o.has("house") and o.n.dot(f.n) > 0.9 and absf((p - o.xz).dot(f.n)) < 0.5 and absf((p - o.xz).dot(f.n.orthogonal())) < 2.7):
			continue  # the next front begins before this one ends, and there is a shop in it
		_add(out, "meterstack", Transform3D(Basis(Vector3.UP, atan2(f.n.x, f.n.y)), Vector3(p.x, METERS.y, p.y)), Color.WHITE)

## The middle of the pier next to the door, which is at one end of its front.
static func meters_at(f: Dictionary) -> Vector2:
	return f.xz + Vector2(f.n.y, -f.n.x) * (2.87 if f.house.x > 0.0 else -3.13) + f.n * 0.02

static func _turn(w: Dictionary) -> Basis:
	return Basis(Vector3.UP, atan2(w.n.x, w.n.y))

## A point on a wall: `x` meters along it, `y` high, `off` out from it.
static func on(w: Dictionary, x: float, y: float, off := 0.0) -> Vector3:
	var p: Vector2 = w.a + w.along * x + w.n * off
	return Vector3(p.x, y, p.y)

## Whether a landing of a fire escape is before a window whose middle is x meters along the wall.
static func behind(w: Dictionary, x: float, escapes: Array) -> bool:
	return escapes.any(func(e): return absf((e.p - w.a).dot(w.along) - x) < e.w * 0.5 + 0.7)

## What is in the windows and hangs out of them, more of it the more life there is in the house. The air
## conditioners toward the street are dressing.gd's, as everywhere; those of a yard are from here.
static func _in_windows(out: Dictionary, w: Dictionary, escapes: Array, taken: Dictionary, rng: RandomNumberGenerator, d: Node3D) -> void:
	var win := windows(w)
	var homes: bool = w.house.what == TENEMENT
	var much := life(w) if homes else 0.2
	var cool := 0.0 if d.seen_from_street(w) else rng.randf_range(0.04, 0.16)
	var green := rng.randf_range(0.03, 0.2)  # some like flowers, some don't
	var turn := _turn(w)
	var last := Vector2i(-9, -9)  # no two that lean out side by side, nor two windows open
	for story in range(1, mini(int((w.h - 1.0) / FLOOR), 14)):
		var high := 1.0 if story < 6 else 0.6  # up there one hardly makes it out
		for bay in win.n:
			var roll := rng.randf()
			var which := rng.randf()
			var dirt := rng.randf()
			var at := Vector2i(story, bay)
			var x: float = (bay + 0.5) * win.wide
			if roll >= cool and roll > cool + (green + 0.5) * much * high:
				continue  # nothing: most of them
			if boarded(w, bay, story) or taken.has(at) or w.get("cooled", {}).has(at) or behind(w, x, escapes) or d._b.in_building(w.a + w.along * x + w.n * 0.9) or d._b.in_building(w.a + w.along * x + w.n * 1.6):
				continue
			var p := on(w, x, story * FLOOR + 0.88)
			var wide := turn.scaled_local(Vector3(win.half * 2.0, 1, 1))
			var dark := not lit(w, bay, story)
			if roll < cool:
				if dark:
					_add(out, "ac" if which < 0.5 else "ac2", Transform3D(turn.scaled_local(Vector3(win.half * 2.0 / 1.02, 1, 1)), p), Color.WHITE.lerp(Color(0.62, 0.55, 0.42), dirt).darkened(which * 0.3))
				continue
			roll = (roll - cool) / (1.0 - cool) / (much * high)
			if roll < green:
				_add(out, "windowbox", Transform3D(turn, p), Color.WHITE)
				if which < 0.55 and story >= 2:  # clear of the signs
					_add(out, "vine", Transform3D(turn.scaled_local(Vector3(1, 0.6 + dirt * 0.5, 1)), p + turn.z * 0.17), Color.WHITE.darkened(dirt * 0.3))
				continue
			roll -= green
			if roll < 0.09:
				if dark and last.distance_to(at) > 2.5:
					last = at
					_add(out, "openwin" if which < 0.5 else "openwin2", Transform3D(wide, p), CURTAINS[int(dirt * 5.99)])
					_add(out, "room", Transform3D(wide, p), _lamp(which * 13.0, dirt))
			elif roll < 0.14:
				if dark and story < 5 and last.distance_to(at) > 2.5:
					last = at
					_add(out, "shutwin", Transform3D(wide, p), Color.WHITE)
					_add(out, "room", Transform3D(wide, p), _lamp(which * 13.0, dirt))
					_add(out, "pillow", Transform3D(turn, p), Color.WHITE)
					_add(out, "leaner%d" % posmod(floori(Vector2(p.x, p.z).dot(w.along.abs()) / 5.0) + story * 2, LEANERS), Transform3D(turn, p), Color.WHITE)
			elif roll < 0.25 and story >= 2 and (homes or which < 0.4):
				var dye := DYES[int(which * 9.99)]
				dye.a = 0.0
				_add(out, "rug", Transform3D(turn, p), dye.lightened(0.15))
			elif roll >= 0.25 and roll < 0.44:
				if homes and story >= 2 and d._b.ground.to_curb(Vector2(p.x, p.z) + w.n * 0.75) < 0.0:  # poles with the wash, clear of the signs and the roadway
					_add(out, "winpoles", Transform3D(turn, p), Color.WHITE)
					var along := -0.6
					while along < 0.3:
						var kind: String = ["shirt", "towel", "trousers", "shirt", "socks", "towel"][rng.randi() % 6]
						if along + WIDTH[kind] > 0.72:
							break
						var dye := DYES[rng.randi() % DYES.size()]
						dye.a = 0.0
						_add(out, kind, Transform3D(turn, p + turn.x * (along + WIDTH[kind] * 0.5) + turn.z * 0.66 + Vector3.UP * 0.02), dye)
						along += WIDTH[kind] + 0.05
			elif roll >= 0.44 and roll < 0.5 and dark:
				_add(out, "boxfan", Transform3D(turn, p + turn.x * (win.half - 0.33) * (1.0 if dirt < 0.5 else -1.0)), Color.WHITE.darkened(dirt * 0.3))

## Over a shop that cooks, on the street: a big fan where a window was, or a duct up to the roof.
static func _street_kitchen(out: Dictionary, w: Dictionary, signs: Array, used: Array[Vector2], taken: Dictionary, escapes: Array, rng: RandomNumberGenerator, d: Node3D) -> void:
	if not d.seen_from_street(w):
		return
	var win := windows(w)
	var ducts := 0
	for f in signs:
		if not f.text in FRIED or f.get("shut", false):
			continue
		var x: float = (f.xz - w.a).dot(w.along)
		if x < 0.0 or x > w.l:
			continue
		var at: float = clampi(roundi(x / win.wide), 1, maxi(win.n - 1, 1)) * win.wide
		if ducts == 0 and w.h < 32.0 and win.n > 1 and win.wide * 0.5 - win.half > 0.4 and rng.randf() < 0.85 and used.all(func(u): return at + 0.4 < u.x or at - 0.4 > u.y):
			ducts += 1
			used.append(Vector2(at - 0.45, at + 0.45))
			_up(out, w, at)
			continue
		for bay in [int(x / win.wide), int(x / win.wide) + 1, int(x / win.wide) - 1]:
			var mid: float = (bay + 0.5) * win.wide
			if bay < 0 or bay >= win.n or taken.has(Vector2i(1, bay)) or w.get("cooled", {}).has(Vector2i(1, bay)) or lit(w, bay, 1) or behind(w, mid, escapes) or win.wide < 1.6:
				continue
			taken[Vector2i(1, bay)] = true
			_add(out, "bigvent", Transform3D(_turn(w), on(w, mid, FLOOR + 1.16)), Color.WHITE.darkened(rng.randf() * 0.35))
			break

## The light in a room somebody has the window open to: a lamp in the hall, tubes in the kitchen or the television.
## Its alpha is the room's own number.
static func _lamp(which: float, own: float) -> Color:
	var c := [Color(1.0, 0.60, 0.28), Color(1.0, 0.72, 0.42), Color(0.75, 0.90, 0.75), Color(0.38, 0.52, 1.0)][int(which) % 4] as Color
	c.a = own
	return c

## Cables that sag from one house to the next and along the wall: from under one row of windows down to over the
## one below it, never across one.
static func _droop(out: Dictionary, w: Dictionary, near: Array, escapes: Array, rng: RandomNumberGenerator) -> void:
	var much := life(w)
	var stories := int((w.h - 1.0) / FLOOR)
	if stories < 2 or w.l < 4.0:
		return
	var free := func(a: float, b: float) -> bool:
		return w.ducts.all(func(at): return maxf(a, b) < at - 0.45 or minf(a, b) > at + 0.45) and escapes.all(func(e): return maxf(a, b) < (e.p - w.a).dot(w.along) - e.w * 0.5 - 0.1 or minf(a, b) > (e.p - w.a).dot(w.along) + e.w * 0.5 + 0.1)
	if rng.randf() < 0.25 + 0.5 * much:
		var y: float = rng.randi_range(1, mini(stories - 1, 3)) * FLOOR + UNDER_SILL
		var x := rng.randf_range(0.2, 1.5)
		while x < w.l - 2.5:
			var to := minf(x + rng.randf_range(3.0, 6.0), w.l - 0.2)
			if free.call(x, to):
				for k in rng.randi_range(1, 2):
					_loop(out, on(w, x, y - k * 0.05, 0.05), on(w, to, y - k * 0.05, 0.05), rng.randf_range(0.15, 0.5), rng)
			x = to
	for o in near:
		var gap: float = o.a.distance_to(w.a + w.along * w.l)
		if o == w or gap > 4.0 or o.n.dot(w.n) < 0.97 or absf((o.a - w.a).dot(w.n)) > 0.5 or o.along.dot(w.along) < 0.9 or o.l < 3.0 or rng.randf() > 0.35 + 0.4 * much:
			continue
		var y: float = rng.randi_range(1, 3) * FLOOR + UNDER_SILL
		var x: float = w.l - rng.randf_range(1.0, minf(4.0, w.l - 1.0))
		if y < minf(w.h, o.h) - 1.0 and o.house.what == TENEMENT and free.call(x, w.l):
			for k in rng.randi_range(2, 3):
				_loop(out, on(w, x, y - k * 0.06, 0.07), on(o, rng.randf_range(1.0, minf(3.5, o.l - 0.5)), y - k * 0.06, 0.07), rng.randf_range(0.3, 0.5), rng)
		break

static func _loop(out: Dictionary, from: Vector3, to: Vector3, sag: float, rng: RandomNumberGenerator) -> void:
	line(out, from, to, sag, CABLE, rng, 0.0, 1.35)
	for p in [from, to]:  # where they go in
		_add(out, "junction", Transform3D(Basis.from_scale(Vector3(0.6, 0.35, 0.6)) if absf(to.x - from.x) < 0.001 else Basis(Vector3.UP, -Vector2(to.x - from.x, to.z - from.z).angle()).scaled_local(Vector3(0.6, 0.35, 0.6)), p + Vector3.DOWN * 0.12), Color.WHITE.darkened(0.3))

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
			line(out, on(w, lerpf(from, w.l - 0.4, float(i) / pins), y, 0.03), on(w, lerpf(from, w.l - 0.4, float(i + 1) / pins), y, 0.03), rng.randf_range(0.03, 0.09), CABLE, rng, 0.0, 1.35)
		_add(out, "junction", Transform3D(turn, on(w, from, y)), Color.WHITE.darkened(rng.randf() * 0.4))
		var up: float = roundi(rng.randf_range(0.0, win.n)) * win.wide  # between two windows, or at the end of the wall
		up = w.l - 0.4 if up > w.l - 0.5 else up
		if up > from and used.all(func(u): return up < u.x or up > u.y):
			bar(out, on(w, up, y - 0.02, 0.03), on(w, up, top, 0.03), CABLE, 1.35)
	if w.h < 32.0 and w.l > 5.0 and rng.randf() < 0.3 + 0.35 * life(w):  # for the television
		for i in rng.randi_range(1, 2):
			_add(out, "aerial", Transform3D(Basis(Vector3.UP, rng.randf() * TAU), on(w, rng.randf_range(1.0, w.l - 1.0), w.h, -THICK - 0.1)), Color.WHITE.darkened(rng.randf() * 0.4))

## A kitchen's duct, up a wall that isn't on the street: one for a building, on the wall next to the shop.
static func _house(d: Node3D, f: Dictionary) -> Vector2:
	if not f.has("over"):
		f["over"] = Vector2.INF
		for o in _near_walls(d, Rect2(f.xz, Vector2.ZERO).grow(1.0)):
			if o.n.dot(f.n) > 0.9 and Geometry2D.get_closest_point_to_segment(f.xz, o.a, o.a + o.along * o.l).distance_to(f.xz) < 0.8:
				f["over"] = Vector2(o.seed, o.h)
				break
	return f["over"]

static func _duct(out: Dictionary, w: Dictionary, signs: Array, used: Array[Vector2], d: Node3D) -> void:
	var win := windows(w)
	if win.wide * 0.5 - win.half < 0.44 or win.n < 2:
		return
	var mid: Vector2 = w.a + w.along * w.l * 0.5
	var best := Vector2.INF
	var round_ := Rect2(mid, Vector2.ZERO).grow(28.0)
	for f in _near(d, "fronts", round_):
		if f.text in FRIED and f.xz.distance_to(mid) < minf(28.0, best.distance_to(mid)) and _house(d, f) == Vector2(w.seed, w.h):
			best = f.xz
	if best == Vector2.INF or faces_street(d, w):
		return
	var near := _near_walls(d, round_).filter(func(o): return o.seed == w.seed and o.h == w.h)
	for o in near:  # another of its walls is nearer
		if o.seed == w.seed and o.h == w.h and o != w and not faces_street(d, o) and o.l >= 4.0 and (o.a + o.along * o.l * 0.5).distance_to(best) < mid.distance_to(best):
			return
	var at: float = clampi(roundi((best - w.a).dot(w.along) / win.wide), 1, win.n - 1) * win.wide
	if used.any(func(u): return at + 0.4 > u.x and at - 0.4 < u.y):
		return
	used.append(Vector2(at - 0.45, at + 0.45))
	_up(out, w, at)

## A duct from over the shops to the roof, `at` meters along a wall.
static func _up(out: Dictionary, w: Dictionary, at: float) -> void:
	w.ducts.append(at)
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
	var much := life(w)
	# The landing's own right is against or along the wall's meters.
	var way := 1.0 if turn.x.x * w.along.x + turn.x.z * w.along.y > 0.0 else -1.0
	for story in range(1, e.floors):
		var y := story * FLOOR + 0.6
		var free := way if story % 2 == 0 else -way  # the steps begin at the other end
		if rng.randf() < 0.3 + 0.5 * much:
			if rng.randf() < 0.5:
				_add(out, "tubplant", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * 0.8), on(w, x + free * (e.w * 0.5 - 0.3), y + 0.02, 0.72)), Color.WHITE)
			for i in rng.randi_range(1, 3):
				_add(out, ["geranium", "snake", "can"][rng.randi() % 3], Transform3D(Basis(Vector3.UP, rng.randf() * TAU), on(w, x + free * (e.w * 0.5 - 0.24), y + 0.02, 0.24 + i * 0.19 + rng.randf() * 0.04)), Color.WHITE)
		if rng.randf() < 0.2 + 0.55 * much and not (lit(w, bay, story) and lit(w, bay - 1, story)):
			var from: float = x - e.w * 0.5 + 0.2
			while from < x + e.w * 0.5 - 0.9:
				var kind: String = ["shirt", "towel", "socks", "shirt", "trousers", "sheet2"][rng.randi() % (6 if story > 1 else 4)]  # the long ones clear of the signs
				if from + WIDTH[kind] > x + e.w * 0.5 - 0.1:
					break
				if rng.randf() < 0.45 + 0.35 * much:
					var dye := DYES[rng.randi() % DYES.size()]
					dye.a = 0.0
					_add(out, kind, Transform3D(turn, on(w, from + WIDTH[kind] * 0.5, y + 0.95, 1.11)), dye)
				from += WIDTH[kind] + 0.12

## Clotheslines from a wall to the one across a yard, over what is lower between them.
static func _lines(out: Dictionary, w: Dictionary, near: Array, rng: RandomNumberGenerator, d: Node3D) -> void:
	if w.l < 3.0 or not near.any(func(o): return o.n.dot(w.n) < -0.85 and (o.a - w.a).dot(w.n) > REACH.x - 1.0):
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
			# To between two windows over there too.
			var there := windows(hit.o)
			var b: Vector2 = hit.o.a + hit.o.along * clampf(roundf((a + w.n * hit.far - hit.o.a).dot(hit.o.along) / there.wide), 0, there.n) * there.wide
			if a.distance_to(b) > hit.far + 0.6 or across(a, (b - a).normalized(), y, near).get("o") != hit.o or sort_of(hit.o.house, d) != TENEMENT:
				continue
			if hit.far < REACH.x or hit.far > REACH.y or y < LINE_FROM or range(1, 10).any(func(i): return d._b.ground.to_curb(a.lerp(b, i * 0.1)) > -1.0):  # none over a street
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

# ---------------------------------------------------------------- on the sidewalk

## What an open shop puts out before its window: against the wall, off its door and everybody's way,
## where the sidewalk is wide enough for it.
static func goods_out(d: Node3D, node: Node3D, f: Dictionary, small: Dictionary) -> void:
	if not OUT.has(f.text) or f.get("shut", false) or hash21(f.xz * 0.37) < 0.15:  # not everybody bothers
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([f.xz.round(), "out"])
	var wide: float = -d._b.ground.to_curb(f.xz) + 0.05
	var along: Vector2 = Vector2(f.n.y, -f.n.x)
	var part: Vector2 = f.get("part", Vector2(-3, 3))  # of the front, around a corner of the house
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	var turn := atan2(f.n.x, f.n.y)
	for kind: String in OUT[f.text]:
		var size: Vector3 = StreetKit.SOLID[kind]
		if wide - size.z - 0.1 - d.CURB_STRIP < PASS:
			continue
		for i in 9:
			var step := (2.0 - i * 0.5) * side
			if step - size.x * 0.5 < part.x + 0.25 or step + size.x * 0.5 > part.y - 0.25:
				continue
			var p: Vector2 = f.xz + along * step + f.n * (size.z * 0.5 + 0.08)
			if stands_free(d, p, size, f.n, turn) and small.values().all(func(l): return l.all(func(t): return Vector2(t.origin.x, t.origin.z).distance_to(p) > size.x * 0.5 + 0.3)):
				d._mark(p, size.x * 0.5)
				d._set_down(node, small, kind, p, turn)
				break

static func stands_free(d: Node3D, p: Vector2, size: Vector3, n: Vector2, turn: float) -> bool:
	var along := Vector2(-n.y, n.x) * size.x * 0.5
	var ends := [p - along, p, p + along]
	return d._off_doors(p, size.x * 0.5 + 0.15) and d._off_posts(p, size, turn) and d._off_ways(p) and d._room(p, size.x * 0.5) \
		and ends.all(func(q): return d._clear(q, 0.1) and d._off_lines(q, size.z * 0.5) and not d._b.in_building(q) and d._b.in_building(q - n * (size.z * 0.5 + 0.4))) \
		and not (is_instance_valid(d.player) and Vector2(d.player.global_position.x, d.player.global_position.z).distance_to(p) < size.x * 0.5 + 0.7)

static func _add(out: Dictionary, kind: String, at: Transform3D, tint: Color) -> void:
	if not out.has(kind):
		out[kind] = [[], []]
	out[kind][0].append(at)
	out[kind][1].append(tint)

## Many of a kind (the pieces of the cables) in strips as wide as what is drawn together (dressing.gd, _spread), each
## a job of its own.
static func _parts(of: Array) -> Array:
	if of[0].size() < 400:
		return [of]
	var by := {}
	for i in of[0].size():
		var strip: Array = by.get_or_add(floori(of[0][i].origin.x / STRIP), [[], []])
		strip[0].append(of[0][i])
		strip[1].append(of[1][i])
	return by.values()

static func _hang(node: Node3D, out: Dictionary, as_name: String) -> void:
	var d = node if node.has_method("_spread") else node.get_parent()
	for kind in out:
		d._spread(node, as_name + kind, StreetKit.mesh(kind), out[kind][0], out[kind][1], SEEN.get(kind, 90.0))
