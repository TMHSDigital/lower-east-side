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

const CELL := 5.0
const MIN_HALF_WIDTH := 4.5  # residential streets (10 m) and up; service roads are 5 m
const MIN_BLOCK_CELLS := 24  # 600 m2: smaller regions are islands in the road, not blocks
const TARGET := 3  # blocks per zone the grouping aims for
const MAX_BLOCKS := 5

const ROAD := -1
const UNSEEN := -2

## Each zone: {id: String, poly: PackedVector2Array (convex outline), center: Vector2,
## blocks: Array[int] (indices into `blocks`), neighbors: Array[String] (zone ids)}.
var zones: Array[Dictionary] = []
## Each block: {poly: PackedVector2Array, center: Vector2, cells: int, zone: int}.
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
	_box = bbox
	_w = maxi(int(ceil(bbox.size.x / CELL)), 1)
	_h = maxi(int(ceil(bbox.size.y / CELL)), 1)
	_label = PackedInt32Array()
	_label.resize(_w * _h)
	_label.fill(UNSEEN)
	_mark_roads(road_grid.segs)
	var sizes := _flood_blocks()
	_make_blocks(sizes)
	var adjacency := _fill_roads(sizes.size())
	_group(adjacency)
	return zones

## The zone id at a ground point, or "" outside the map box.
func zone_at(xz: Vector2) -> String:
	var i := _cell_index(xz)
	if i < 0:
		return ""
	var b := _label[i]
	if b < 0 or b >= _zone_of_block.size():
		return ""
	return zones[_zone_of_block[b]].id

## The zone with an id, or {} if there is none.
func by_id(id: String) -> Dictionary:
	return zones[_index[id]] if _index.has(id) else {}

## The block index at a ground point, or -1 (outside the box, or on a road that no
## block's fill reached).
func block_at(xz: Vector2) -> int:
	var i := _cell_index(xz)
	return _label[i] if i >= 0 else -1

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

## Road cells: every cell whose centre is on a wide enough street, found by visiting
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
				if _label[i] == ROAD:
					continue
				var p := _cell_center(i)
				if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) < hw:
					_label[i] = ROAD

## Labels each connected region of non-road cells with a block index, in scan order.
## Regions under MIN_BLOCK_CELLS are turned back into road. Returns each block's cell count.
func _flood_blocks() -> PackedInt32Array:
	var sizes := PackedInt32Array()
	var next := 0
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
		if region.size() < MIN_BLOCK_CELLS:
			for i in region:
				_label[i] = ROAD
			continue
		sizes.append(region.size())
		next += 1
	return sizes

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

## Shares the road cells out to the nearest block, all blocks filling at once, and
## records which blocks meet. Returns block index -> {neighbour index: true}.
func _fill_roads(count: int) -> Array:
	var adjacency := []
	for b in count:
		adjacency.append({})
	var frontier := PackedInt32Array()
	for i in _label.size():
		if _label[i] >= 0:
			for j in _neighbours(i):
				if _label[j] == ROAD:
					frontier.append(i)
					break
	var k := 0
	while k < frontier.size():
		var i := frontier[k]
		k += 1
		var b := _label[i]
		for j in _neighbours(i):
			var o := _label[j]
			if o == ROAD:
				_label[j] = b
				frontier.append(j)
			elif o >= 0 and o != b:
				adjacency[b][o] = true
				adjacency[o][b] = true
	return adjacency

## Each block's outline (the convex hull of its edge cells) and centre, taken before
## the road fill hands it its share of the street.
func _make_blocks(sizes: PackedInt32Array) -> void:
	blocks.clear()
	var sums: Array[Vector2] = []
	var pts: Array[PackedVector2Array] = []
	for b in sizes.size():
		sums.append(Vector2.ZERO)
		pts.append(PackedVector2Array())
	for i in _label.size():
		var b := _label[i]
		if b < 0:
			continue
		var c := _cell_center(i)
		sums[b] += c
		var nb := _neighbours(i)
		var edge := nb.size() < 4
		for j in nb:
			if _label[j] != b:
				edge = true
				break
		if edge:
			pts[b].append(c)
	for b in sizes.size():
		var hull := Geometry2D.convex_hull(pts[b])
		if hull.size() > 1 and hull[0] == hull[hull.size() - 1]:
			hull.remove_at(hull.size() - 1)
		blocks.append({"poly": hull, "center": sums[b] / float(sizes[b]), "cells": sizes[b], "zone": -1})

## Groups blocks into zones of TARGET blocks (2 to MAX_BLOCKS after merging singles).
func _group(adjacency: Array) -> void:
	zones.clear()
	_index.clear()
	var members: Array = []  # zone index -> Array[int] of blocks
	for b in blocks.size():
		if blocks[b].zone >= 0:
			continue
		var group: Array[int] = [b]
		blocks[b].zone = members.size()
		while group.size() < TARGET:
			var pick := -1
			var pick_d := INF
			for g in group:
				for o in adjacency[g]:
					if blocks[o].zone >= 0:
						continue
					var d: float = blocks[o].center.distance_to(blocks[b].center)
					if d < pick_d or (d == pick_d and o < pick):
						pick = o
						pick_d = d
			if pick < 0:
				break
			blocks[pick].zone = members.size()
			group.append(pick)
		members.append(group)
	# A block left alone joins the smallest zone it touches (nearest if tied); with no
	# neighbouring zone of room, the nearest zone with room.
	for z in members.size():
		var group: Array = members[z]
		if group.size() != 1:
			continue
		var b: int = group[0]
		var best := -1
		var best_key := Vector2(INF, INF)
		for o in adjacency[b]:
			var oz: int = blocks[o].zone
			if oz == z or members[oz].size() >= MAX_BLOCKS or members[oz].size() == 0:
				continue
			var key := Vector2(members[oz].size(), blocks[o].center.distance_to(blocks[b].center))
			if key.x < best_key.x or (key.x == best_key.x and key.y < best_key.y):
				best = oz
				best_key = key
		if best < 0:
			for oz in members.size():
				if oz == z or members[oz].size() >= MAX_BLOCKS or members[oz].size() == 0:
					continue
				var d: float = blocks[members[oz][0]].center.distance_to(blocks[b].center)
				if d < best_key.y:
					best = oz
					best_key.y = d
		if best >= 0:
			members[best].append(b)
			blocks[b].zone = best
			group.clear()
	# Number the zones that are left, in order, and point each block at its zone.
	var renumber := {}
	for z in members.size():
		if members[z].is_empty():
			continue
		renumber[z] = zones.size()
		var id := "z%02d" % zones.size()
		_index[id] = zones.size()
		zones.append({"id": id, "blocks": members[z].duplicate(), "neighbors": [], "poly": PackedVector2Array(), "center": Vector2.ZERO})
	_zone_of_block = PackedInt32Array()
	_zone_of_block.resize(blocks.size())
	for b in blocks.size():
		blocks[b].zone = renumber[blocks[b].zone]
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
