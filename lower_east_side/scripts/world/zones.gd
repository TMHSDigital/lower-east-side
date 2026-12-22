extends RefCounted
## Turf zones, built from the map: the city blocks between the streets, grouped into
## zones of a few blocks each. Everything is derived from the road grid in a fixed
## order, with no random numbers, so the same map always gives the same zones with
## the same ids, and a saved zone id still names the same blocks on the next run.
##
## How: the map box is cut into CELL-metre cells; a cell whose centre lies on a street
## (a segment at least MIN_HALF_WIDTH wide: alleys and service roads don't cut blocks)
## is road. The rest falls into connected regions (4-neighbour flood fill), each a
## block; regions under MIN_BLOCK_CELLS (traffic islands, slivers) count as road. Road
## cells are then shared out to the nearest block (a breadth-first fill from every
## block at once), so every point in the box has a zone and the line between two
## zones runs down the middle of the street. Two blocks whose fills meet face each
## other across a street: they are neighbours. Blocks are grouped greedily in scan
## order into zones of TARGET blocks, growing each zone by its nearest neighbour; a
## block left on its own joins the smallest zone next to it.
##
## The game doesn't build them at launch: a bigger map would cut and number them
## differently. It loads the baked ones (load_baked, data/zones.json), and builds only to
## bake, for the --unbaked switch and when that file can't be read. z00 to z23 were cut from
## the M1 map. extend() cuts ground that has no zone yet and leaves the zones that are there
## exactly as they are, so a bigger map only ever adds zones.

const WorldData := preload("res://scripts/world/world_data.gd")
const Outline := preload("res://scripts/world/outline.gd")

const CELL := 5.0
const MIN_HALF_WIDTH := 4.5  # residential streets (10 m) and up; service roads are 5 m
const MIN_BLOCK_CELLS := 24  # 600 m2: smaller regions are islands in the road, not blocks
const TARGET := 3  # blocks per zone the grouping aims for
const MAX_BLOCKS := 5
const THIN := 2  # extend(): a block has a cell with this many of its own on every side (25 m across)
const SMOOTH := 4.0  # metres the outline of a block from extend() may be off its cells

const ROAD := -1  # and, once the zones are finished, ground that has none
const UNSEEN := -2
const OUTSIDE := -3  # only inside extend(): ground past the outline

## Each zone: {id: String, poly: PackedVector2Array (convex outline), center: Vector2,
## blocks: Array[int] (indices into `blocks`), neighbors: Array[String] (zone ids)}.
var zones: Array[Dictionary] = []
## Each block: {poly: PackedVector2Array (convex for M1's, as its cells run for later ones), center: Vector2, cells: int, zone: int}.
var blocks: Array[Dictionary] = []

var _box := Rect2()
var _w := 0
var _h := 0
var _label := PackedInt32Array()  # cell -> block index (after the road fill, every cell)
var _zone_of_block := PackedInt32Array()
var _index := {}  # zone id -> index in zones

## Builds the blocks and zones for a road grid (road_grid.gd) inside `bbox` (map
## metres, x east and y south). Returns the zones; the same list stays in `zones`.
func build(road_grid, bbox: Rect2) -> Array[Dictionary]:
	_set_box(bbox)
	blocks.clear()
	zones.clear()
	_index.clear()
	_label = PackedInt32Array()
	_label.resize(_w * _h)
	_label.fill(UNSEEN)
	_mark_roads(road_grid.segs)
	_make_blocks(_flood_blocks())
	_fill_roads()
	_group([])
	return zones

## Cuts zones out of the ground inside `outline` (a polygon, map metres) that has none, with
## ids that run on from the last one. The zones that are there keep their blocks and borders;
## they only get new neighbours. With no such ground left it does nothing.
## Ground goes by the cell its middle is in: cells with their middle past the outline (in the
## river) stay without a zone. What is too small or too thin for a block, such as the far
## pavement of a street the outline follows, goes to the nearest new block.
## `hints` (catalog/turf_areas.gd) say how to cut an area: {poly, target_blocks}, the most
## blocks its zones get, for the blocks with their centre in it; and `cuts`, lines [a, b]
## that divide a block no street does. No zone reaches across an area's edge.
func extend(road_grid, outline: PackedVector2Array, hints: Array = []) -> void:
	_grow_box(outline)
	var bare := false
	for i in _label.size():
		if _label[i] != ROAD:
			continue
		var free := Geometry2D.is_point_in_polygon(_cell_center(i), outline)
		_label[i] = UNSEEN if free else OUTSIDE
		bare = bare or free
	if bare:
		var first := blocks.size()
		_mark_roads(road_grid.segs)
		for h in hints:
			_mark_roads(h.get("cuts", []).map(func(c): return [c[0], c[1], MIN_HALF_WIDTH]))
		_make_blocks(_flood_blocks(first, true), first)
		_trace_outlines(first)
		_fill_roads(first)
		_fill_pockets(first)
	for i in _label.size():
		if _label[i] < 0:
			_label[i] = ROAD
	if bare:
		_group(hints)

## Widens the box to take in a polygon, by whole cells, so that every cell that is there
## stays where it is.
func _grow_box(around: PackedVector2Array) -> void:
	var box := Rect2(around[0], Vector2.ZERO)
	for p in around:
		box = box.expand(p)
	var at := _box.position
	var west := maxi(ceili((at.x - box.position.x) / CELL), 0)
	var north := maxi(ceili((at.y - box.position.y) / CELL), 0)
	var w := west + maxi(_w, ceili((box.end.x - at.x) / CELL))
	var h := north + maxi(_h, ceili((box.end.y - at.y) / CELL))
	if w == _w and h == _h:
		return
	var label := PackedInt32Array()
	label.resize(w * h)
	label.fill(ROAD)
	for i in _label.size():
		label[(i / _w + north) * w + i % _w + west] = _label[i]
	_label = label
	_set_box(Rect2(at - Vector2(west, north) * CELL, Vector2(w, h) * CELL))

func _set_box(bbox: Rect2) -> void:
	_box = bbox
	_w = maxi(int(ceil(bbox.size.x / CELL)), 1)
	_h = maxi(int(ceil(bbox.size.y / CELL)), 1)

## Loads zones written by to_baked() in place of whatever is here. Returns the zones, or
## [] and no zones at all if the data is empty or damaged in any way: half a turf map
## would leave blocks nobody can hold.
func load_baked(d: Dictionary) -> Array[Dictionary]:
	if not _read_baked(d):
		_box = Rect2()
		_w = 0
		_h = 0
		_label = PackedInt32Array()
		_zone_of_block = PackedInt32Array()
		blocks.clear()
		zones.clear()
		_index.clear()
	return zones

## The zones as plain data for data/zones.json: "box" [x, y, width, height] in map
## metres; "rows", one per row of cells from the north, as [block, cells, block, cells,
## ...] from the west (block -1 for cells no block reaches); "blocks", their outline,
## centre and cell count; and "zones", each id and its blocks. The rest follows from these.
func to_baked() -> Dictionary:
	var rows := []
	for y in _h:
		var row := []
		for x in _w:
			var b := _label[y * _w + x]
			if not row.is_empty() and row[-2] == b:
				row[-1] += 1
			else:
				row.append_array([b, 1])
		rows.append(row)
	return {
		"cell": CELL,
		"box": [_box.position.x, _box.position.y, _box.size.x, _box.size.y],
		"zones": zones.map(func(z): return {"id": z.id, "blocks": z.blocks.duplicate()}),
		"blocks": blocks.map(func(b): return {"center": [b.center.x, b.center.y], "cells": b.cells,
			"poly": Array(b.poly).map(func(p): return [p.x, p.y])}),
		"rows": rows,
	}

## Fills everything in from to_baked()'s data. False, with some of it filled in, at the
## first thing that doesn't fit.
func _read_baked(d: Dictionary) -> bool:
	for key in ["zones", "blocks", "rows"]:
		if not d.get(key) is Array or d[key].is_empty():
			return false
	if not WorldData.numbers([d.get("cell")], 1) or d.cell != CELL or not WorldData.numbers(d.get("box"), 4):
		return false
	_set_box(Rect2(d.box[0], d.box[1], d.box[2], d.box[3]))
	blocks.clear()
	for b in d.blocks:
		if not b is Dictionary or WorldData.vec(b.get("center")) == null or not WorldData.numbers([b.get("cells")], 1) \
				or not b.get("poly") is Array or b.poly.size() < 3:
			return false
		var poly := PackedVector2Array()
		for p in b.poly:
			if WorldData.vec(p) == null:
				return false
			poly.append(WorldData.vec(p))
		blocks.append({"poly": poly, "center": WorldData.vec(b.center), "cells": int(b.cells), "zone": -1})
	if d.rows.size() != _h:
		return false
	_label.clear()
	for row in d.rows:
		if not row is Array or row.size() % 2 != 0 or not WorldData.numbers(row, row.size()):
			return false
		var cells := 0
		for k in range(0, row.size(), 2):
			var b := int(row[k])
			var run := int(row[k + 1])
			cells += run
			if b < ROAD or b >= blocks.size() or run < 1 or cells > _w:
				return false
			var cells_of_it := PackedInt32Array()
			cells_of_it.resize(run)
			cells_of_it.fill(b)
			_label.append_array(cells_of_it)
		if cells != _w:
			return false
	zones.clear()
	_index.clear()
	for z in d.zones:
		if not z is Dictionary or not z.get("id") is String or z.id == "" or _index.has(z.id) \
				or not z.get("blocks") is Array or z.blocks.is_empty() or not WorldData.numbers(z.blocks, z.blocks.size()):
			return false
		var members: Array[int] = []
		for v in z.blocks:
			var b := int(v)
			if b < 0 or b >= blocks.size() or blocks[b].zone >= 0:
				return false
			blocks[b].zone = zones.size()
			members.append(b)
		_add_zone(z.id, members)
	if blocks.any(func(b): return b.zone < 0):
		return false
	_finish_zones(_adjacency_of(d.rows))
	return true

## Which blocks' shares of the ground touch, facing each other across a street: for each
## block, {neighbour index: true}.
func _adjacency() -> Array:
	var adjacency := []
	for b in blocks.size():
		adjacency.append({})
	var last_row := _label.size() - _w
	var west := -1  # the block of the cell before, in the same row
	for i in _label.size():
		var b := _label[i]
		if b >= 0:
			if b != west and west >= 0 and i % _w != 0:
				adjacency[b][west] = true
				adjacency[west][b] = true
			if i < last_row:
				var south := _label[i + _w]
				if south != b and south >= 0:
					adjacency[b][south] = true
					adjacency[south][b] = true
		west = b
	return adjacency

## The same from the rows of to_baked(), which is quicker than cell by cell: the runs of cells
## next to each other in a row, and those that lie under one another in two.
func _adjacency_of(rows: Array) -> Array:
	var adjacency := []
	for b in blocks.size():
		adjacency.append({})
	var above := []  # the row before
	for row: Array in rows:
		for k in range(2, row.size(), 2):
			_touch(adjacency, int(row[k - 2]), int(row[k]))
		var i := 0
		var j := 0
		var i_end := 0
		var j_end := 0
		while i < row.size() and j < above.size():
			_touch(adjacency, int(row[i]), int(above[j]))
			var to_i := i_end + int(row[i + 1])
			var to_j := j_end + int(above[j + 1])
			if to_i <= to_j:
				i += 2
				i_end = to_i
			if to_j <= to_i:
				j += 2
				j_end = to_j
		above = row
	return adjacency

static func _touch(adjacency: Array, a: int, b: int) -> void:
	if a != b and a >= 0 and b >= 0:
		adjacency[a][b] = true
		adjacency[b][a] = true

## The zone id at a ground point, or "" outside the map.
func zone_at(xz: Vector2) -> String:
	var b := block_at(xz)
	return zones[_zone_of_block[b]].id if b >= 0 and b < _zone_of_block.size() else ""

## The zone with an id, or {} if there is none.
func by_id(id: String) -> Dictionary:
	return zones[_index[id]] if _index.has(id) else {}

## The block index at a ground point, or -1 outside the map. A cell on the map's edge with its
## middle outside has no block of its own: what of it is inside goes with the nearest cell
## that has one.
func block_at(xz: Vector2) -> int:
	var i := _cell_index(xz)
	if i < 0:
		return -1
	if _label[i] >= 0 or not Outline.contains(xz):
		return _label[i]
	var best := -1
	var best_d := INF
	for y in range(maxi(i / _w - 2, 0), mini(i / _w + 3, _h)):
		for x in range(maxi(i % _w - 2, 0), mini(i % _w + 3, _w)):
			var j := y * _w + x
			var d := _cell_center(j).distance_squared_to(xz)
			if _label[j] >= 0 and d < best_d:
				best = _label[j]
				best_d = d
	return best

## Metres from a point to a zone's outline (0 inside it). Used to decide when the
## player is near enough for the zone's corner guys to be out.
func distance_to(zone_id: String, xz: Vector2) -> float:
	var z := by_id(zone_id)
	if z.is_empty():
		return INF
	var poly: PackedVector2Array = z.poly
	if poly.size() < 3 or Geometry2D.is_point_in_polygon(xz, poly):
		return 0.0 if poly.size() >= 3 else xz.distance_to(z.center)
	var best := INF
	for k in poly.size():
		var q := Geometry2D.get_closest_point_to_segment(xz, poly[k], poly[(k + 1) % poly.size()])
		best = minf(best, q.distance_to(xz))
	return best

func _cell_index(xz: Vector2) -> int:
	var c := Vector2i(floori((xz.x - _box.position.x) / CELL), floori((xz.y - _box.position.y) / CELL))
	if c.x < 0 or c.y < 0 or c.x >= _w or c.y >= _h:
		return -1
	return c.y * _w + c.x

func _cell_center(i: int) -> Vector2:
	return _box.position + Vector2((i % _w) + 0.5, (i / _w) + 0.5) * CELL

## Road cells: every unseen cell whose centre is on a wide enough street, found by visiting
## only the cells round each segment.
func _mark_roads(segs: Array) -> void:
	for r in segs:
		var hw: float = r[2]
		if hw < MIN_HALF_WIDTH:
			continue
		var a: Vector2 = r[0]
		var b: Vector2 = r[1]
		var box := Rect2(a, Vector2.ZERO).expand(b).grow(hw)
		var x0 := maxi(floori((box.position.x - _box.position.x) / CELL), 0)
		var y0 := maxi(floori((box.position.y - _box.position.y) / CELL), 0)
		var x1 := mini(floori((box.end.x - _box.position.x) / CELL), _w - 1)
		var y1 := mini(floori((box.end.y - _box.position.y) / CELL), _h - 1)
		for cy in range(y0, y1 + 1):
			for cx in range(x0, x1 + 1):
				var i := cy * _w + cx
				if _label[i] != UNSEEN:
					continue
				var p := _cell_center(i)
				if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) < hw:
					_label[i] = ROAD

## Labels each connected region of unseen cells with a block index, in scan order, from
## `next` up. Regions under MIN_BLOCK_CELLS, and with `no_thin` those too thin for a block,
## are turned back into road. Returns each block's cell count.
func _flood_blocks(next := 0, no_thin := false) -> PackedInt32Array:
	var sizes := PackedInt32Array()
	for start in _label.size():
		if _label[start] != UNSEEN:
			continue
		var region := PackedInt32Array([start])
		_label[start] = next
		var k := 0
		while k < region.size():
			var i := region[k]
			k += 1
			for j in _neighbours(i):
				if _label[j] == UNSEEN:
					_label[j] = next
					region.append(j)
		if region.size() < MIN_BLOCK_CELLS or (no_thin and _is_thin(region)):
			for i in region:
				_label[i] = ROAD
			continue
		sizes.append(region.size())
		next += 1
	return sizes

## True if no cell of a region has THIN cells of the same region on every side of it.
func _is_thin(region: PackedInt32Array) -> bool:
	var b := _label[region[0]]
	for i in region:
		if i % _w < THIN or i % _w >= _w - THIN or i / _w < THIN or i / _w >= _h - THIN:
			continue
		var thick := true
		for dy in range(-THIN, THIN + 1):
			for dx in range(-THIN, THIN + 1):
				thick = thick and _label[i + dy * _w + dx] == b
		if thick:
			return false
	return true

func _neighbours(i: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var x := i % _w
	if x > 0:
		out.append(i - 1)
	if x < _w - 1:
		out.append(i + 1)
	if i >= _w:
		out.append(i - _w)
	if i < _label.size() - _w:
		out.append(i + _w)
	return out

## Shares the road cells out to the nearest block from `first` up, all of them filling at once.
func _fill_roads(first := 0) -> void:
	var frontier := PackedInt32Array()
	for i in _label.size():
		if _label[i] >= first:
			for j in _neighbours(i):
				if _label[j] == ROAD:
					frontier.append(i)
					break
	var k := 0
	while k < frontier.size():
		var i := frontier[k]
		k += 1
		for j in _neighbours(i):
			if _label[j] == ROAD:
				_label[j] = _label[i]
				frontier.append(j)

## Gives the road cells no fill could get to (older zones all round them) to the nearest
## block from `first` up.
func _fill_pockets(first: int) -> void:
	for i in _label.size():
		if _label[i] != ROAD:
			continue
		var best_d := INF
		var pick := ROAD
		for b in range(first, blocks.size()):
			for p in blocks[b].poly:
				var d: float = p.distance_squared_to(_cell_center(i))
				if d < best_d:
					best_d = d
					pick = b
		_label[i] = pick

## Gives the blocks from `first` up the outline their cells have, smoothed to within SMOOTH
## metres, in place of the hull, which would reach over a bend of the shore or the street.
func _trace_outlines(first: int) -> void:
	# Every cell side with something else behind it, the block on its right, by where it starts.
	var sides := []
	for b in range(first, blocks.size()):
		sides.append({})
	for i in _label.size():
		if _label[i] < first:
			continue
		var c := Vector2i(i % _w, i / _w)
		var ways: Dictionary = sides[_label[i] - first]
		var from := c
		for way: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
			var n := c + Vector2i(way.y, -way.x)
			if n.x < 0 or n.y < 0 or n.x >= _w or n.y >= _h or _label[n.y * _w + n.x] != _label[i]:
				if not ways.has(from):
					ways[from] = []
				ways[from].append(way)
			from += way
	for b in range(first, blocks.size()):
		var line := _smooth_ring(_longest_ring(sides[b - first]))
		if line.size() >= 3 and not Geometry2D.triangulate_polygon(line).is_empty():
			blocks[b].poly = line

## The way round a block from its sides {corner: [ways on from it]}, in map metres; the one
## that takes in the most, if it has holes.
func _longest_ring(sides: Dictionary) -> PackedVector2Array:
	var best := PackedVector2Array()
	var best_area := 0.0
	while not sides.is_empty():
		var at: Vector2i = sides.keys()[0]
		var way: Vector2i = sides[at][0]
		var ring := PackedVector2Array()
		while sides.has(at):
			# Where two of the block's cells meet only at a corner, stay with the one we are on.
			var right := Vector2i(-way.y, way.x)
			way = right if sides[at].has(right) else sides[at][0]
			sides[at].erase(way)
			if sides[at].is_empty():
				sides.erase(at)
			ring.append(_box.position + Vector2(at) * CELL)
			at += way
		var area := 0.0
		for k in ring.size():
			area += (ring[k] - ring[0]).cross(ring[(k + 1) % ring.size()] - ring[0])
		if absf(area) > best_area:
			best_area = absf(area)
			best = ring
	return best

## A ring without the points that are within SMOOTH metres of it anyway.
static func _smooth_ring(ring: PackedVector2Array) -> PackedVector2Array:
	var far := 0
	for k in ring.size():
		if ring[k].distance_squared_to(ring[0]) > ring[far].distance_squared_to(ring[0]):
			far = k
	var back := ring.slice(far)
	back.append(ring[0])
	return _smooth(ring.slice(0, far + 1)) + _smooth(back).slice(1, -1)

static func _smooth(line: PackedVector2Array) -> PackedVector2Array:
	var far := 0
	var far_d := SMOOTH
	for k in range(1, line.size() - 1):
		var d := Geometry2D.get_closest_point_to_segment(line[k], line[0], line[-1]).distance_to(line[k])
		if d > far_d:
			far = k
			far_d = d
	if far == 0:
		return PackedVector2Array([line[0], line[-1]])
	return _smooth(line.slice(0, far + 1)) + _smooth(line.slice(far)).slice(1)

## Adds the blocks from `first` up: each one's outline (the convex hull of its edge cells) and
## centre, taken before the road fill hands it its share of the street.
func _make_blocks(sizes: PackedInt32Array, first := 0) -> void:
	var sums: Array[Vector2] = []
	var pts: Array[PackedVector2Array] = []
	for b in sizes.size():
		sums.append(Vector2.ZERO)
		pts.append(PackedVector2Array())
	for i in _label.size():
		var b := _label[i] - first
		if b < 0:
			continue
		var c := _cell_center(i)
		sums[b] += c
		var nb := _neighbours(i)
		var edge := nb.size() < 4
		for j in nb:
			if _label[j] != _label[i]:
				edge = true
				break
		if edge:
			pts[b].append(c)
	for b in sizes.size():
		var hull := Geometry2D.convex_hull(pts[b])
		if hull.size() > 1 and hull[0] == hull[hull.size() - 1]:
			hull.remove_at(hull.size() - 1)
		blocks.append({"poly": hull, "center": sums[b] / float(sizes[b]), "cells": sizes[b], "zone": -1})

## Groups the blocks that are in no zone yet into zones of TARGET blocks (2 to MAX_BLOCKS
## after merging singles), or as the hint for their area says (extend()).
func _group(hints: Array) -> void:
	var adjacency := _adjacency()
	var base := zones.size()
	var area := PackedInt32Array()  # block -> its hint, or -1
	for b in blocks:
		var at := -1
		for h in hints.size():
			if at < 0 and Geometry2D.is_point_in_polygon(b.center, hints[h].poly):
				at = h
		area.append(at)
	var members: Array = []  # zone index, from base up -> Array[int] of blocks
	for b in blocks.size():
		if blocks[b].zone >= 0:
			continue
		var target: int = hints[area[b]].target_blocks if area[b] >= 0 else TARGET
		var group: Array[int] = [b]
		blocks[b].zone = base + members.size()
		while group.size() < target:
			var pick := -1
			var pick_d := INF
			for g in group:
				for o in adjacency[g]:
					if blocks[o].zone >= 0 or area[o] != area[b]:
						continue
					var d: float = blocks[o].center.distance_to(blocks[b].center)
					if d < pick_d or (d == pick_d and o < pick):
						pick = o
						pick_d = d
			if pick < 0:
				break
			blocks[pick].zone = base + members.size()
			group.append(pick)
		members.append(group)
	# A block left alone joins the smallest zone it touches (nearest if tied); with no
	# neighbouring zone of room, the nearest zone with room. In a hint's area it stays alone.
	for z in members.size():
		var group: Array = members[z]
		if group.size() != 1 or area[group[0]] >= 0:
			continue
		var b: int = group[0]
		var has_room := func(oz: int) -> bool:
			return oz >= 0 and oz != z and not members[oz].is_empty() and members[oz].size() < MAX_BLOCKS and area[members[oz][0]] < 0
		var best := -1
		var best_key := Vector2(INF, INF)
		for o in adjacency[b]:
			var oz: int = blocks[o].zone - base
			if not has_room.call(oz):
				continue
			var key := Vector2(members[oz].size(), blocks[o].center.distance_to(blocks[b].center))
			if key.x < best_key.x or (key.x == best_key.x and key.y < best_key.y):
				best = oz
				best_key = key
		if best < 0:
			for oz in members.size():
				if not has_room.call(oz):
					continue
				var d: float = blocks[members[oz][0]].center.distance_to(blocks[b].center)
				if d < best_key.y:
					best = oz
					best_key.y = d
		if best >= 0:
			members[best].append(b)
			blocks[b].zone = base + best
			group.clear()
	# Number the zones that are left, in order, and point each block at its zone.
	for group in members:
		if group.is_empty():
			continue
		for b in group:
			blocks[b].zone = zones.size()
		_add_zone("z%02d" % zones.size(), group.duplicate())
	_finish_zones(adjacency)

func _add_zone(id: String, members: Array) -> void:
	_index[id] = zones.size()
	zones.append({"id": id, "blocks": members, "neighbors": [], "poly": PackedVector2Array(), "center": Vector2.ZERO})

## Works out each zone's outline, centre and neighbours from its blocks.
func _finish_zones(adjacency: Array) -> void:
	_zone_of_block = PackedInt32Array()
	_zone_of_block.resize(blocks.size())
	for b in blocks.size():
		_zone_of_block[b] = blocks[b].zone
	for z in zones.size():
		var pts := PackedVector2Array()
		var c := Vector2.ZERO
		var cells := 0
		var near := {}
		for b in zones[z].blocks:
			pts.append_array(blocks[b].poly)
			c += blocks[b].center * blocks[b].cells
			cells += blocks[b].cells
			for o in adjacency[b]:
				var oz: int = blocks[o].zone
				if oz != z:
					near[oz] = true
		var hull := Geometry2D.convex_hull(pts)
		if hull.size() > 1 and hull[0] == hull[hull.size() - 1]:
			hull.remove_at(hull.size() - 1)
		zones[z].poly = hull
		zones[z].center = c / maxf(cells, 1.0)
		var ids: Array[String] = []
		var keys := near.keys()
		keys.sort()
		for oz in keys:
			ids.append(zones[oz].id)
		zones[z].neighbors = ids
