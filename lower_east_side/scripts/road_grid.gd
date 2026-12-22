extends RefCounted
## Every street surface as [a, b, half_width], with a uniform grid for fast lookups.
## Each segment is stored in every cell its bounding box, grown by its half width
## plus PAD, touches. Any segment within half_width + margin (margin <= PAD) of a
## point is in that point's cell.

const CELL := 20.0
const PAD := 2.0

var segs: Array = []  # [a, b, half_width], and a fourth value, false, where nobody walks along it
var _grid := {}  # Vector2i cell -> Array of indices into segs

func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.y / CELL))

func build() -> void:
	_grid.clear()
	for i in segs.size():
		var r: Array = segs[i]
		var box := Rect2(r[0], Vector2.ZERO).expand(r[1]).grow(r[2] + PAD)
		var c0 := cell_of(box.position)
		var c1 := cell_of(box.end)
		for cx in range(c0.x, c1.x + 1):
			for cy in range(c0.y, c1.y + 1):
				var key := Vector2i(cx, cy)
				if not _grid.has(key):
					_grid[key] = []
				_grid[key].append(i)

func drop_grid() -> void:
	# Forget the grid, so lookups scan every segment (the tests compare the two).
	_grid.clear()

func on_road(p: Vector2, margin: float) -> bool:
	# True if p is on (or within margin of) any street surface, intersections included.
	# Placement calls this millions of times, so only test segments in p's grid cell.
	if margin > PAD or _grid.is_empty():
		for r in segs:
			if Geometry2D.get_closest_point_to_segment(p, r[0], r[1]).distance_to(p) < r[2] + margin:
				return true
		return false
	for i in _grid.get(cell_of(p), []):
		var r: Array = segs[i]
		if Geometry2D.get_closest_point_to_segment(p, r[0], r[1]).distance_to(p) < r[2] + margin:
			return true
	return false

func segs_in(r: Rect2) -> Array:
	# Every segment whose half width (+ pad) reaches into the rectangle, each once.
	if _grid.is_empty():
		return segs
	var c0 := cell_of(r.position)
	var c1 := cell_of(r.end)
	var seen := {}
	var out := []
	for cx in range(c0.x, c1.x + 1):
		for cy in range(c0.y, c1.y + 1):
			for i in _grid.get(Vector2i(cx, cy), []):
				if not seen.has(i):
					seen[i] = true
					out.append(segs[i])
	return out

func street_crosses(r: Rect2) -> bool:
	# True if any street surface overlaps the rectangle.
	for sg in segs_in(r):
		var g := r.grow(sg[2])
		var p0: Vector2 = sg[0]
		var p1: Vector2 = sg[1]
		if g.has_point(p0) or g.has_point(p1):
			return true
		var gc := [g.position, Vector2(g.end.x, g.position.y), g.end, Vector2(g.position.x, g.end.y)]
		for k in 4:
			if Geometry2D.segment_intersects_segment(p0, p1, gc[k], gc[(k + 1) % 4]) != null:
				return true
	return false
