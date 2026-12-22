extends RefCounted
## The drivable streets (city_builder.gd's traffic_paths), looked up by place, so a car at a
## corner or in need of somewhere new to drive doesn't go through every street of the map.
## All the cars on one network share one of these: of().

const CORNER := 3.0  # metres within which the points of two streets are the same corner
const SPOT_GAP := 12.0  # metres along a street from one spot to the next
const SPOT_CELL := 50.0

var streets: Array
var _points := {}  # cell of CORNER -> Array of Vector2i(street, point)
var _spots := {}  # cell of SPOT_CELL -> Array of [street, seg, metres along it, Vector2]

static var _last: RefCounted = null

## The lookup for a network, made once for all the cars on it.
static func of(network: Array) -> RefCounted:
	if _last == null or not is_same(_last.streets, network):
		_last = new(network)
	return _last

func _init(network: Array) -> void:
	streets = network
	for s in network.size():
		var pts: PackedVector2Array = network[s].pts
		var next := SPOT_GAP * 0.5  # metres from this point to the next spot
		for k in pts.size():
			_add(_points, CORNER, pts[k], Vector2i(s, k))
			if k == pts.size() - 1:
				break
			var length := pts[k].distance_to(pts[k + 1])
			while next < length:
				var p := pts[k].lerp(pts[k + 1], next / length)
				_add(_spots, SPOT_CELL, p, [network[s], k, next, p])
				next += SPOT_GAP
			next -= length

static func _add(cells: Dictionary, size: float, p: Vector2, what) -> void:
	var c := Vector2i((p / size).floor())
	if cells.has(c):
		cells[c].append(what)
	else:
		cells[c] = [what]

## Every way on from the corner at p: [street, dir, seg, unit vector out of the corner], in the
## order of the streets and their points, and never the wrong way along a one-way street.
func at(p: Vector2) -> Array:
	var here := []
	var c := Vector2i((p / CORNER).floor())
	for x in range(c.x - 1, c.x + 2):
		for y in range(c.y - 1, c.y + 2):
			for sk: Vector2i in _points.get(Vector2i(x, y), []):
				if streets[sk.x].pts[sk.y].distance_to(p) <= CORNER:
					here.append(sk)
	here.sort()
	var out := []
	for sk: Vector2i in here:
		var st: Dictionary = streets[sk.x]
		var pts: PackedVector2Array = st.pts
		var k := sk.y
		if k < pts.size() - 1:
			out.append([st, 1, k, (pts[k + 1] - pts[k]).normalized()])
		if k > 0 and not st.get("oneway", false):
			out.append([st, -1, k - 1, (pts[k - 1] - pts[k]).normalized()])
	return out

## The spots on the streets between `near` and `far` metres from p: [street, seg, metres
## along it, where].
func spots(p: Vector2, near: float, far: float) -> Array:
	var out := []
	var c0 := Vector2i(((p - Vector2(far, far)) / SPOT_CELL).floor())
	var c1 := Vector2i(((p + Vector2(far, far)) / SPOT_CELL).floor())
	for x in range(c0.x, c1.x + 1):
		for y in range(c0.y, c1.y + 1):
			for s in _spots.get(Vector2i(x, y), []):
				var d: float = s[3].distance_to(p)
				if d >= near and d <= far:
					out.append(s)
	return out
