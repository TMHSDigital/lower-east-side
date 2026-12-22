extends RefCounted
## Where the playable area ends: Houston St, the Bowery, Chatham Square, St James Place, the
## Brooklyn Bridge and the East River, joined with the first map's box (its north-east
## corner lies past Houston St). Cars, the player, streets and spawns all keep inside it.
##
## In map metres from CityBuilder.ORIGIN, x east and y south. The land sides follow the
## real streets (OpenStreetMap), about 22 m out from the far carriageway, so the pavement and
## the fronts across the street are in; SHORE follows the mapped coastline to within
## a few metres.
## tools/make_map.py reads POLY from this file to choose what goes in data/les.json.

## The river side, north to south-west, from Houston St to the Brooklyn Bridge.
const SHORE: PackedVector2Array = [
	Vector2(1170, -24), Vector2(1085, 296.4), Vector2(1058.5, 380.6), Vector2(922, 762.4), Vector2(899.2, 807.9),
	Vector2(864, 856.2), Vector2(784, 929.6), Vector2(755.8, 939.6), Vector2(582.7, 953.6), Vector2(583.4, 962),
	Vector2(502.1, 969), Vector2(506.5, 1013), Vector2(-94.8, 1090.2), Vector2(-105.3, 1084.4), Vector2(-116.1, 1010.7),
	Vector2(-123.9, 996.8), Vector2(-192.4, 1007.1), Vector2(-830.2, 1128.3), Vector2(-932.8, 1165.3), Vector2(-983.1, 1195.3),
	Vector2(-989.7, 1209.1), Vector2(-1011.1, 1225.7),
]

## The whole outline, clockwise on the map: from the Brooklyn Bridge up the Bowery, east along
## Houston St, then down SHORE and back up beside the bridge.
const POLY: PackedVector2Array = [
	Vector2(-1199.2, 977.7), Vector2(-1191, 962.5), Vector2(-1168.7, 922.9), Vector2(-1136.8, 870.4), Vector2(-1070.1, 783.4),
	Vector2(-1035.1, 737.5), Vector2(-994.3, 684.1), Vector2(-982.3, 660.9), Vector2(-1000, 632), Vector2(-985, 600),
	Vector2(-925.5, 558.9), Vector2(-893.6, 536.8), Vector2(-869.1, 494.1), Vector2(-833.6, 431), Vector2(-804.6, 368),
	Vector2(-769.5, 304.9), Vector2(-740.9, 245.7), Vector2(-711.1, 180), Vector2(-680.4, 109.8), Vector2(-658.8, 50.9),
	Vector2(-624.2, -58), Vector2(-600.2, -153.9), Vector2(-575.1, -235.3), Vector2(-556.2, -300), Vector2(-534.2, -379.9),
	Vector2(-520.2, -429), Vector2(-481.2, -568.9), Vector2(-486, -612), Vector2(-437.8, -594.4), Vector2(-328.7, -550.4),
	Vector2(-243.7, -515.4), Vector2(-107.9, -460.4), Vector2(-44.2, -435.6), Vector2(20.9, -411.5), Vector2(82.2, -387),
	Vector2(443.2, -387), Vector2(443.2, -242.6), Vector2(512.1, -215.5), Vector2(615.2, -174.4), Vector2(728.3, -129),
	Vector2(791.4, -95.4), Vector2(850.3, -63.5), Vector2(926.8, -42.2), Vector2(1002.6, -22.3), Vector2(1170, -24),
	Vector2(1085, 296.4), Vector2(1058.5, 380.6), Vector2(922, 762.4), Vector2(899.2, 807.9), Vector2(864, 856.2),
	Vector2(784, 929.6), Vector2(755.8, 939.6), Vector2(582.7, 953.6), Vector2(583.4, 962), Vector2(502.1, 969),
	Vector2(506.5, 1013), Vector2(-94.8, 1090.2), Vector2(-105.3, 1084.4), Vector2(-116.1, 1010.7), Vector2(-123.9, 996.8),
	Vector2(-192.4, 1007.1), Vector2(-830.2, 1128.3), Vector2(-932.8, 1165.3), Vector2(-983.1, 1195.3), Vector2(-989.7, 1209.1),
	Vector2(-1011.1, 1225.7), Vector2(-1062, 1190), Vector2(-1118, 1092), Vector2(-1160, 1046), Vector2(-1206, 1004),
]

const INSET := 0.05  # metres inside the line nearest_inside() lands, so contains() agrees

const CELL := 40.0
const ALL_IN := 1
const ON_LINE := 0
const ALL_OUT := -1

static var _box := Rect2()
static var _line_cells := {}  # the cells the line may run through

## True if p is in the outline or at most `margin` metres outside it. A negative margin
## asks for at least that many metres inside.
static func contains(p: Vector2, margin := 0.0) -> bool:
	return within(POLY, p, margin)

## p itself if it is in the outline, else the nearest point just inside it.
static func nearest_inside(p: Vector2) -> Vector2:
	return nearest_within(POLY, p)

## The rectangle round the outline.
static func bounds() -> Rect2:
	if not _box.has_area():
		_box = Rect2(POLY[0], Vector2.ZERO)
		for p in POLY:
			_box = _box.expand(p)
	return _box

## A quick look at a way: ALL_IN, ALL_OUT, or ON_LINE when it is near enough the line that
## it takes a proper look. Most ways are nowhere near it.
static func side(pts: PackedVector2Array) -> int:
	if pts.is_empty():
		return ALL_OUT
	if _line_cells.is_empty():
		for i in POLY.size():
			_mark(Rect2(POLY[i], Vector2.ZERO).expand(POLY[(i + 1) % POLY.size()]))
	var box := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		box = box.expand(p)
	var c0 := Vector2i((box.position / CELL).floor())
	var c1 := Vector2i((box.end / CELL).floor())
	for x in range(c0.x, c1.x + 1):
		for y in range(c0.y, c1.y + 1):
			if _line_cells.has(Vector2i(x, y)):
				return ON_LINE
	return ALL_IN if contains(pts[0]) else ALL_OUT

static func _mark(box: Rect2) -> void:
	var c0 := Vector2i((box.position / CELL).floor())
	var c1 := Vector2i((box.end / CELL).floor())
	for x in range(c0.x, c1.x + 1):
		for y in range(c0.y, c1.y + 1):
			_line_cells[Vector2i(x, y)] = true

## True if any part of a way is in the outline: a point of it, or a stretch between two.
static func touches(pts: PackedVector2Array) -> bool:
	var s := side(pts)
	return s == ALL_IN or (s == ON_LINE and (contains(pts[0])
		or not Geometry2D.intersect_polyline_with_polygon(pts, POLY).is_empty()))

## The outline moved out by `by` metres all round, with round corners.
static func grown(by: float) -> PackedVector2Array:
	var rings := Geometry2D.offset_polygon(POLY, by, Geometry2D.JOIN_ROUND)
	return rings.reduce(func(a, b): return a if a.size() >= b.size() else b)

## contains() for any polygon; an empty one has no edge, so everything is in it.
static func within(poly: PackedVector2Array, p: Vector2, margin := 0.0) -> bool:
	if poly.is_empty():
		return true
	var inside := Geometry2D.is_point_in_polygon(p, poly) or _in_after_all(poly, p)
	if margin == 0.0 or inside == (margin > 0.0):
		return inside
	var off := p.distance_to(_on_edge(poly, p))
	return off <= margin if margin > 0.0 else off >= -margin

## A second look at a point Geometry2D calls outside. Its test miscounts when the line it draws
## from the point runs through a corner of the polygon, and one wrong step is enough to put a
## car from the middle of a street onto the shore. Here each corner counts for one of its two edges.
static func _in_after_all(poly: PackedVector2Array, p: Vector2) -> bool:
	var odd := false
	var a := poly[-1]
	for b in poly:
		if (a.y > p.y) != (b.y > p.y) and p.x < a.x + (b.x - a.x) * (p.y - a.y) / (b.y - a.y):
			odd = not odd
		a = b
	return odd

## nearest_inside() for any polygon.
static func nearest_within(poly: PackedVector2Array, p: Vector2) -> Vector2:
	if within(poly, p):
		return p
	var q := _on_edge(poly, p)
	var into := (q - p).normalized()
	if within(poly, q + into * INSET):
		return q + into * INSET
	# At a corner straight on may miss the inside: look round the point for it.
	for k in 16:
		var c := q + into.rotated(TAU * k / 16.0) * INSET
		if within(poly, c):
			return c
	return q

## True if the outline's nearest edge to p is the river's.
static func on_shore(p: Vector2) -> bool:
	var q := _on_edge(POLY, p)
	for i in SHORE.size() - 1:
		if Geometry2D.get_closest_point_to_segment(q, SHORE[i], SHORE[i + 1]).distance_to(q) < 0.01:
			return true
	return false

static func _on_edge(poly: PackedVector2Array, p: Vector2) -> Vector2:
	var best := p
	var best_d := INF
	for i in poly.size():
		var q := Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()])
		var d := q.distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = q
	return best
