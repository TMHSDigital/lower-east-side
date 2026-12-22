extends RefCounted
## Cuts out of the streets what can't be driven: stretches inside a building, which
## OpenStreetMap maps as passages, arcades and driveways, and tunnels and covered ways
## altogether (#100). city_builder.gd runs it on whatever map it is given, so a downloaded
## one is trimmed too. Buildings are looked up in a grid, not each against every street.
##
## A way is {pts: PackedVector2Array, w: width in metres, tags}. The pieces that come back
## are copies of it that also say where they were cut: `from` and `to`, metres along the
## way they came from, and `cut`, [start, end], true for an end the way didn't have.

const MAX_INSIDE := 4.0  # metres; less than this is a street brushing a corner
const WALL_JOIN := 0.5  # buildings closer than this along a street count as one
const MIN_PIECE := 2.0  # shorter leftovers go too
const END_GAP := 3.0  # metres a lane stops short of a wall: half a car, and a bit
const LANE_INSIDE := 0.5  # metres of a lane in a wall before traffic can't use it
const CELL := 25.0
const STUB_REACH := 12.0  # metres from a way's end to a street it comes out on: onto its roadway
const MEET := 3.0  # streets whose corners are this close join up (traffic_car.gd)

## The ways without their stretches of over MAX_INSIDE in a footprint, each as one or more
## pieces, and without those underground or covered.
static func trim(ways: Array, footprints: Array) -> Array:
	var index := index_of(footprints)
	var out := []
	for way in ways:
		if not is_hidden(way.tags):
			out.append_array(trim_one(way, index))
	return out

## trim() for one way that isn't hidden, with the footprints already in an index_of().
static func trim_one(way: Dictionary, index: Dictionary) -> Array:
	return without(way, spans_inside(way.pts, index).filter(func(s): return s.y - s.x > MAX_INSIDE))

## True for a way nobody sees from the street: a tunnel, a covered way, one below ground.
static func is_hidden(tags: Dictionary) -> bool:
	return not str(tags.get("tunnel", "no")) in ["no", ""] or str(tags.get("covered", "")) == "yes" \
		or _below_ground(tags)

## True for a way up on a bridge or a viaduct.
static func is_bridge(tags: Dictionary) -> bool:
	return not str(tags.get("bridge", "no")) in ["no", ""]

## The ways named for a bridge that lead only to it: closed with it, a car on one would be
## stranded. Such a way has an end with no other street within STUB_REACH of it, or only
## others like it. Returned as a set: way -> true.
static func bridge_stubs(ways: Array) -> Dictionary:
	var open := ways.filter(func(way): return not is_bridge(way.tags) and not is_hidden(way.tags))
	var named := open.filter(func(way): return str(way.tags.get("name", "")).ends_with("Bridge"))
	var gone := {}
	var more := true
	while more:
		more = false
		for way in named:
			if gone.has(way):
				continue
			for end in [way.pts[0], way.pts[-1]]:
				if not open.any(func(o): return not is_same(o, way) and not gone.has(o) and _reaches(o.pts, end)):
					gone[way] = true
					more = true
					break
	return gone

static func _reaches(pts: PackedVector2Array, p: Vector2) -> bool:
	for i in pts.size() - 1:
		if Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1]).distance_to(p) <= STUB_REACH:
			return true
	return false

## Leaves out the one-way streets nobody could get out of or into, over and over until none
## is left, so a car on a one-way street always has somewhere to go on to. On a street that
## goes both ways it can turn round.
static func drop_dead_ends(ways: Array) -> Array:
	while true:
		var kept := ways.filter(func(way): return not way.oneway or (_joins(way, ways, true) and _joins(way, ways, false)))
		if kept.size() == ways.size():
			return kept
		ways = kept
	return ways

## Whether a one-way street's far end leads on to another street (`out`), or its near end can
## be come to from one, as traffic turns: not doubling back (traffic_car.gd's _pick_next).
static func _joins(way: Dictionary, ways: Array, out: bool) -> bool:
	var pts: PackedVector2Array = way.pts
	var end := pts[-1] if out else pts[0]
	var heading := (pts[-1] - pts[-2] if out else pts[1] - pts[0]).normalized()
	for other in ways:
		if is_same(other, way) or not box_of(other.pts).grow(MEET).has_point(end):
			continue
		var o: PackedVector2Array = other.pts
		for k in o.size():
			if o[k].distance_to(end) > MEET:
				continue
			# Along its points from here (out) or up to here (in), and the other way if it goes both.
			var steps := [1 if out else -1]
			if not other.oneway:
				steps.append(-steps[0])
			for step in steps:
				var n: int = k + step
				if n >= 0 and n < o.size() and ((o[n] - o[k]) if out else (o[k] - o[n])).normalized().dot(heading) > -0.5:
					return true
	return false

## True for a building nobody sees from the street: a subway station, a cellar. It isn't
## built, and no street is cut for it.
static func is_underground(tags: Dictionary) -> bool:
	return str(tags.get("location", "")) == "underground" or _below_ground(tags)

## A layer that isn't a number says nothing.
static func _below_ground(tags: Dictionary) -> bool:
	var layer := str(tags.get("layer", "0"))
	return layer.is_valid_float() and layer.to_float() < 0.0

## The parts of a piece where a car can drive both ways, `lane` metres either side of the
## middle: not where a lane runs into a wall, nor right up to a wall the street
## ends at.
static func lanes(piece: Dictionary, index: Dictionary, lane: float) -> Array:
	var gone := []
	for off in [lane, -lane]:
		for s in spans_inside(piece.pts, index, off):
			if s.y - s.x > LANE_INSIDE:
				gone.append(Vector2(s.x - END_GAP, s.y + END_GAP))
	var length := length_of(piece.pts)
	if _ends_at_wall(piece.pts[0], piece.pts[1], index):
		gone.append(Vector2(0.0, END_GAP))
	if _ends_at_wall(piece.pts[-1], piece.pts[-2], index):
		gone.append(Vector2(length - END_GAP, length))
	return without(piece, gone)

## True if a street's end has a building right behind it: it was cut there, or the covered way
## it went on into is gone.
static func _ends_at_wall(end: Vector2, before: Vector2, index: Dictionary) -> bool:
	return inside(end + (end - before).normalized(), index)

## The parts of a way inside an area.
static func clip(way: Dictionary, area: PackedVector2Array) -> Array:
	return _pieces(way, spans_in(way.pts, func(_box): return [area]))

## The footprints in a grid, for the lookups here: {polys, boxes, cells}.
static func index_of(footprints: Array) -> Dictionary:
	var boxes: Array[Rect2] = []
	var cells := {}
	for i in footprints.size():
		var box := box_of(footprints[i])
		boxes.append(box)
		_each_cell(box, func(key):
			if not cells.has(key):
				cells[key] = []
			cells[key].append(i))
	return {"polys": footprints, "boxes": boxes, "cells": cells}

## True if p is in one of the footprints.
static func inside(p: Vector2, index: Dictionary) -> bool:
	for i in index.cells.get(Vector2i((p / CELL).floor()), []):
		if index.boxes[i].has_point(p) and Geometry2D.is_point_in_polygon(p, index.polys[i]):
			return true
	return false

## The footprints whose boxes meet `box`.
static func near(box: Rect2, index: Dictionary) -> Array:
	var c0 := Vector2i((box.position / CELL).floor())
	var c1 := Vector2i((box.end / CELL).floor())
	var out := []
	var seen := {}
	for x in range(c0.x, c1.x + 1):
		for y in range(c0.y, c1.y + 1):
			for i in index.cells.get(Vector2i(x, y), []):
				if not seen.has(i):
					seen[i] = true
					if index.boxes[i].intersects(box, true):
						out.append(index.polys[i])
	return out

## Where a line runs inside the footprints, or would if it were moved `off` metres to the
## side: [start, end] in metres along it, in order, as Vector2s.
static func spans_inside(pts: PackedVector2Array, index: Dictionary, off := 0.0) -> Array:
	return spans_in(pts, func(box): return near(box, index), off)

## The same for whatever polygons `polys_near` (Rect2) -> Array gives for each stretch.
static func spans_in(pts: PackedVector2Array, polys_near: Callable, off := 0.0) -> Array:
	var spans := []
	var at := 0.0
	for i in pts.size() - 1:
		var length := pts[i].distance_to(pts[i + 1])
		if length < 0.001:
			continue
		var along := (pts[i + 1] - pts[i]) / length
		var a := pts[i] + along.orthogonal() * off
		var line := PackedVector2Array([a, a + along * length])
		for poly in polys_near.call(Rect2(line[0], Vector2.ZERO).expand(line[1])):
			for bit in Geometry2D.intersect_polyline_with_polygon(line, poly):
				var s: float = along.dot(bit[0] - a)
				var e: float = along.dot(bit[-1] - a)
				spans.append(Vector2(at + minf(s, e), at + maxf(s, e)))
		at += length
	return _merge(spans)

## The way without these spans of it (in any order): the pieces left, in order.
static func without(way: Dictionary, spans: Array) -> Array:
	var kept := []
	var at := 0.0
	for s in _merge(spans):
		kept.append(Vector2(at, s.x))
		at = maxf(at, s.y)
	kept.append(Vector2(at, length_of(way.pts)))
	return _pieces(way, kept)

## Leaves out the streets that join up with fewer than `least` metres of street in all,
## counting themselves: a car there would only turn round and round.
static func drop_scraps(ways: Array, least: float) -> Array:
	var group: Array[int] = []  # way -> a way it joins up with, or itself
	var corners := {}  # cell of MEET metres -> [[point, way], ...]
	for i in ways.size():
		group.append(i)
		for p in ways[i].pts:
			var c := Vector2i((p / MEET).floor())
			for x in range(c.x - 1, c.x + 2):
				for y in range(c.y - 1, c.y + 2):
					for other in corners.get(Vector2i(x, y), []):
						if other[0].distance_to(p) <= MEET:
							group[_root(group, i)] = _root(group, other[1])
			if not corners.has(c):
				corners[c] = []
			corners[c].append([p, i])
	var lengths := {}
	for i in ways.size():
		var r := _root(group, i)
		lengths[r] = lengths.get(r, 0.0) + length_of(ways[i].pts)
	var out := []
	for i in ways.size():
		if lengths[_root(group, i)] >= least:
			out.append(ways[i])
	return out

static func length_of(pts: PackedVector2Array) -> float:
	var d := 0.0
	for i in pts.size() - 1:
		d += pts[i].distance_to(pts[i + 1])
	return d

static func box_of(pts: PackedVector2Array) -> Rect2:
	if pts.is_empty():
		return Rect2()
	var box := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		box = box.expand(p)
	return box

static func _root(group: Array[int], i: int) -> int:
	while group[i] != i:
		group[i] = group[group[i]]
		i = group[i]
	return i

static func _each_cell(box: Rect2, each: Callable) -> void:
	var c0 := Vector2i((box.position / CELL).floor())
	var c1 := Vector2i((box.end / CELL).floor())
	for x in range(c0.x, c1.x + 1):
		for y in range(c0.y, c1.y + 1):
			each.call(Vector2i(x, y))

## Spans in order, with those that touch or nearly do made one.
static func _merge(spans: Array) -> Array:
	spans = spans.duplicate()
	spans.sort_custom(func(a, b): return a.x < b.x)
	var out := []
	for s in spans:
		if not out.is_empty() and s.x <= out[-1].y + WALL_JOIN:
			out[-1] = Vector2(out[-1].x, maxf(out[-1].y, s.y))
		else:
			out.append(s)
	return out

## Copies of the way for these spans of it.
static func _pieces(way: Dictionary, spans: Array) -> Array:
	var length := length_of(way.pts)
	var base: float = way.get("from", 0.0)
	var cut: Array = way.get("cut", [false, false])
	var out := []
	for s in spans:
		var from := maxf(s.x, 0.0)
		var to := minf(s.y, length)
		var whole := from <= 0.001 and to >= length - 0.001
		if to - from < MIN_PIECE and not whole:
			continue
		var piece := way.duplicate()
		piece.pts = way.pts.duplicate() if whole else _slice(way.pts, from, to)
		piece["from"] = base + from
		piece["to"] = base + to
		piece["cut"] = [cut[0] or from > 0.001, cut[1] or to < length - 0.001]
		out.append(piece)
	return out

static func _slice(pts: PackedVector2Array, from: float, to: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var at := 0.0
	for i in pts.size() - 1:
		var length := pts[i].distance_to(pts[i + 1])
		if length < 0.001:
			continue
		if at + length > from and at < to:
			if out.is_empty():
				out.append(pts[i].lerp(pts[i + 1], clampf((from - at) / length, 0.0, 1.0)))
			out.append(pts[i].lerp(pts[i + 1], clampf((to - at) / length, 0.0, 1.0)))
		at += length
	return out
