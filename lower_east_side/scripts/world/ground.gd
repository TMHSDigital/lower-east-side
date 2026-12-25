extends RefCounted
## The ground as two sheets and a map. The map knows, for every meter of the city, how far it is
## to the nearest curb and which way the street there runs. The roadway is one flat sheet CURB
## below 0, and the sidewalk another at 0, cut away where the map says roadway
## (shaders/street.gdshader, shaders/sidewalk.gdshader). So however many streets cross somewhere,
## there is one surface there, with nothing under it to flicker, and corners round themselves off.
## The paint on the road (crosswalks, stop lines, lane lines) and the manhole covers are marks: flat
## pieces a hair above it (shaders/road_paint.gdshader), kept out of the crossings.
##
## Drawing the map takes some seconds, so it is baked: data/streets.bin (tools/test.ps1
## -BakeWorld), with a key made from the streets themselves. Another map's streets have another
## key, and theirs is drawn as the game starts.
## To the physics the ground is 0 everywhere. Whoever steps off the curb is only drawn lower,
## by follow().

const CURB := 0.1  # meters the sidewalk is higher than the roadway
const FILE := "res://data/streets.bin"
const REACH := 10.0  # meters from a curb the map tells distances to
const ROUND := 3.5  # how much the corners are rounded off
const OTHER := 0.42  # radians between two streets from which one crosses the other
enum { ZEBRA, TWO_LINES, STOP, SOLID, DASHED, DOUBLE, MANHOLE }
const PAINT_Y := 0.012  # above the roadway

static var now  # the ground of the city that is being played in, for height_at()

var origin := Vector2.ZERO  # the map's corner, in map meters
var size := Vector2i.ZERO
var dist: Image  # meters to the curb, more than 0 on the roadway (FORMAT_RH)
var way: Image  # the angle of the nearest street, half a turn over 0 to 1 (FORMAT_L8)
var marks := PackedFloat32Array()  # EACH numbers a mark: kind, x, y, the street's way x, y, length along it, width, number
const EACH := 8
var baked := false  # read from FILE
var _maps := []

## `streets`: [{pts, w, fast, oneway}], as city_builder.gd lays them.
static func make(streets: Array):
	var g = new()
	var key := key_of(streets)
	if not g._read(key):
		g.draw(streets)
	return g

static func key_of(streets: Array) -> String:
	var all := PackedInt32Array()
	for st in streets:
		all.append(roundi(st.w * 100.0))
		for p in st.pts:
			all.append(roundi(p.x * 10.0))
			all.append(roundi(p.y * 10.0))
	var h := HashingContext.new()
	h.start(HashingContext.HASH_MD5)
	h.update(all.to_byte_array() if not all.is_empty() else PackedByteArray([0]))
	return h.finish().hex_encode()

func _read(key: String) -> bool:
	if not FileAccess.file_exists(FILE):
		return false
	var f := FileAccess.open_compressed(FILE, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	var d = f.get_var() if f else null
	if typeof(d) != TYPE_DICTIONARY or d.get("key") != key:
		push_warning("%s was baked from other streets; drawing them anew" % FILE)
		return false
	origin = d.origin
	size = d.size
	dist = Image.create_from_data(size.x, size.y, false, Image.FORMAT_RH, d.dist)
	way = Image.create_from_data(size.x, size.y, false, Image.FORMAT_L8, d.way)
	marks = d.marks
	baked = true
	return true

func write(streets: Array, path := FILE) -> bool:
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return false
	f.store_var({"key": key_of(streets), "origin": origin, "size": size, "dist": dist.get_data(), "way": way.get_data(), "marks": marks})
	return true

## How high the ground is drawn at a spot: 0, or -CURB on the roadway.
static func height_at(p: Vector2) -> float:
	return now.height(p) if now != null else 0.0

func height(p: Vector2) -> float:
	return -CURB if to_curb(p) > 0.0 else 0.0

## Draws a figure or a car (`node`, a child of what moves) on the ground under it, `rest` being
## its height when that is 0: a step up or down takes a moment.
static func follow(node: Node3D, at: Vector3, delta: float, rest := 0.0) -> void:
	node.position.y = move_toward(node.position.y, rest + height_at(Vector2(at.x, at.z)), delta * 0.9)

## Meters from a spot to the curb: more than 0 on the roadway, less on the sidewalk.
func to_curb(p: Vector2) -> float:
	var q := p - origin - Vector2(0.5, 0.5)
	var c := Vector2i(q.floor())
	if c.x < 0 or c.y < 0 or c.x >= size.x - 1 or c.y >= size.y - 1:
		return -REACH
	var t := q - Vector2(c)
	return lerpf(lerpf(dist.get_pixelv(c).r, dist.get_pixelv(c + Vector2i.RIGHT).r, t.x),
		lerpf(dist.get_pixelv(c + Vector2i.DOWN).r, dist.get_pixelv(c + Vector2i.ONE).r, t.x), t.y)

## Gives a material of one of the two sheets the map.
func dress(m: ShaderMaterial) -> void:
	if _maps.is_empty():
		_maps = [ImageTexture.create_from_image(dist), ImageTexture.create_from_image(way)]
	m.set_shader_parameter("curb_map", _maps[0])
	m.set_shader_parameter("way_map", _maps[1])
	m.set_shader_parameter("map_origin", origin)
	m.set_shader_parameter("map_size", Vector2(size))

# ---------------------------------------------------------------- drawing it

func draw(streets: Array) -> void:
	var segs := []  # [a, b, half width, angle, which street]
	var box := Rect2()
	for k in streets.size():
		var pts: PackedVector2Array = streets[k].pts
		for i in pts.size() - 1:
			if pts[i].distance_to(pts[i + 1]) > 0.01:
				segs.append([pts[i], pts[i + 1], streets[k].w * 0.5, fposmod((pts[i + 1] - pts[i]).angle(), PI), k])
				box = Rect2(pts[i], Vector2.ZERO) if segs.size() == 1 else box.expand(pts[i])
				box = box.expand(pts[i + 1])
	box = box.grow(REACH + 12.0)
	origin = box.position.floor()
	size = Vector2i(box.size.ceil())
	var n := size.x * size.y
	var best := PackedFloat32Array()
	var second := PackedFloat32Array()
	var which := PackedInt32Array()
	best.resize(n)
	best.fill(-REACH)
	second.resize(n)
	second.fill(-REACH)
	which.resize(n)
	which.fill(-1)
	for turn in 2:  # the nearest street, then the nearest that crosses that one
		for k in segs.size():
			var s: Array = segs[k]
			var a: Vector2 = s[0] - origin - Vector2(0.5, 0.5)
			var ab: Vector2 = s[1] - s[0]
			var l2 := ab.length_squared()
			var r := Rect2(a, Vector2.ZERO).expand(a + ab).grow(s[2] + REACH)
			for y in range(maxi(0, floori(r.position.y)), mini(size.y, ceili(r.end.y))):
				for x in range(maxi(0, floori(r.position.x)), mini(size.x, ceili(r.end.x))):
					var p := Vector2(x, y)
					var v: float = s[2] - p.distance_to(a + ab * clampf((p - a).dot(ab) / l2, 0.0, 1.0))
					var at := y * size.x + x
					if turn == 0:
						if v > best[at]:
							best[at] = v
							which[at] = k
					elif v > second[at] and crosses(s[3], segs[which[at]][3]):
						second[at] = v
	var ways := PackedByteArray()
	ways.resize(n)
	for at in n:
		if which[at] >= 0:
			ways[at] = roundi(segs[which[at]][3] / PI * 255.0)
			var h := maxf(ROUND - absf(best[at] - second[at]), 0.0) / ROUND
			best[at] = clampf(maxf(best[at], second[at]) + h * h * ROUND * 0.25, -REACH, REACH)
			best[at] = snappedf(best[at], 1.0 / 128.0)
	var img := Image.create_from_data(size.x, size.y, false, Image.FORMAT_RF, best.to_byte_array())
	img.convert(Image.FORMAT_RH)
	dist = img
	way = Image.create_from_data(size.x, size.y, false, Image.FORMAT_L8, ways)
	_mark(streets, segs)

static func crosses(a: float, b: float) -> bool:
	var d := absf(a - b)
	return minf(d, PI - d) > OTHER

## The paint, along each stretch of street between two crossings.
func _mark(streets: Array, segs: Array) -> void:
	marks.clear()
	var grid := {}
	for k in segs.size():
		var r := Rect2(segs[k][0], Vector2.ZERO).expand(segs[k][1]).grow(segs[k][2])
		for x in range(floori(r.position.x / 20.0), floori(r.end.x / 20.0) + 1):
			for y in range(floori(r.position.y / 20.0), floori(r.end.y / 20.0) + 1):
				var c := Vector2i(x, y)
				if not grid.has(c):
					grid[c] = []
				grid[c].append(k)
	for k in streets.size():
		var st: Dictionary = streets[k]
		var hw: float = st.w * 0.5
		if hw < 4.5 and not st.fast:
			continue
		var total := 0.0
		for i in st.pts.size() - 1:
			total += st.pts[i].distance_to(st.pts[i + 1])
		var from := -1.0
		var steps := floori(total)
		for i in steps + 2:
			var s := minf(i, total)
			var at := _along(st.pts, s)
			var free := i <= steps and not _crossed(at[0], at[1], hw, grid, segs)
			if free and from < 0.0:
				from = s
			elif not free and from >= 0.0:
				_stretch(st, k, from, minf(s, total) - (1.0 if s < total else 0.0), from > 0.5, i <= steps)
				from = -1.0

func _crossed(p: Vector2, dir: Vector2, hw: float, grid: Dictionary, segs: Array) -> bool:
	var angle := fposmod(dir.angle(), PI)
	for side in [-hw + 0.6, 0.0, hw - 0.6]:
		var q: Vector2 = p + dir.orthogonal() * side
		for k in grid.get(Vector2i((q / 20.0).floor()), []):
			var s: Array = segs[k]
			if s[2] >= 3.0 and crosses(angle, s[3]) and Geometry2D.get_closest_point_to_segment(q, s[0], s[1]).distance_to(q) < s[2] + 0.4:
				return true
	return false

static func _along(pts: PackedVector2Array, s: float) -> Array:
	for i in pts.size() - 1:
		var l := pts[i].distance_to(pts[i + 1])
		if s <= l or i == pts.size() - 2:
			var d := (pts[i + 1] - pts[i]).normalized()
			return [pts[i] + d * minf(s, l), d]
		s -= l
	return [pts[0], Vector2.RIGHT]

func _stretch(st: Dictionary, k: int, s0: float, s1: float, open0: bool, open1: bool) -> void:
	var hw: float = st.w * 0.5
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([k, roundi(s0)])
	var a := s0
	var b := s1
	if not st.fast and s1 - s0 > 14.0:
		for e in 2:
			if not (open0 if e == 0 else open1):
				continue
			var inward := 1.0 if e == 0 else -1.0
			var s := s0 if e == 0 else s1
			var at := _along(st.pts, s + inward * 2.4)
			_add(ZEBRA if hw >= 7.0 or rng.randf() < 0.3 else TWO_LINES, at[0], at[1], 3.0, hw * 2.0 - 0.8, rng)
			at = _along(st.pts, s + inward * 5.4)
			if not st.oneway:  # on the side of those who come up to the crossing
				var going: Vector2 = -at[1] if e == 0 else at[1]
				_add(STOP, at[0] + Vector2(-going.y, going.x) * hw * 0.5, at[1], 0.4, hw - 0.7, rng)
			elif e == 1:
				_add(STOP, at[0], at[1], 0.4, hw * 2.0 - 0.8, rng)
			if e == 0:
				a = s0 + 6.5
			else:
				b = s1 - 6.5
	if b - a > 6.0:
		if st.fast:
			_line(st.pts, a, b, SOLID, hw - 0.5, 0.14, rng)
			_line(st.pts, a, b, SOLID, -hw + 0.5, 0.14, rng)
			_line(st.pts, a, b, DASHED, 0.0, 0.14, rng)
		elif hw >= 6.0 and not st.oneway:
			_line(st.pts, a, b, DOUBLE, 0.0, 0.42, rng)
			if hw >= 8.0:
				for side in [-1.0, 1.0]:
					_line(st.pts, a, b, DASHED, side * (hw - 2.4) * 0.5, 0.12, rng)
		else:
			_line(st.pts, a, b, DASHED, 0.0, 0.12, rng)
	var s := a + rng.randf_range(4.0, 20.0)
	while s < b - 2.0:
		var at := _along(st.pts, s)
		_add(MANHOLE, at[0] + at[1].orthogonal() * rng.randf_range(-0.55, 0.55) * (hw - 2.4), at[1], 0.86, 0.86, rng)
		s += rng.randf_range(22.0, 60.0)

func _line(pts: PackedVector2Array, a: float, b: float, kind: int, off: float, w: float, rng: RandomNumberGenerator) -> void:
	var at := 0.0
	for i in pts.size() - 1:
		var l := pts[i].distance_to(pts[i + 1])
		var from := maxf(a - at, 0.0)
		var to := minf(b - at, l)
		if to - from > 0.3:
			var d := (pts[i + 1] - pts[i]) / l
			_add(kind, pts[i] + d * (from + to) * 0.5 + d.orthogonal() * off, d, to - from, w, rng)
		at += l

func _add(kind: int, p: Vector2, d: Vector2, along: float, across: float, rng: RandomNumberGenerator) -> void:
	marks.append_array(PackedFloat32Array([kind, p.x, p.y, d.x, d.y, along, across, floorf(rng.randf() * 1000.0)]))

## Where the manhole covers are: [Vector2].
func manholes() -> Array[Vector2]:
	var out: Array[Vector2] = []
	for i in range(0, marks.size(), EACH):
		if marks[i] == MANHOLE:
			out.append(Vector2(marks[i + 1], marks[i + 2]))
	return out

## The marks as meshes, one for each tile: tile -> ArrayMesh. UV: meters along and across the
## mark from its middle, UV2: its length and width, COLOR: its kind and its number.
func mark_meshes(mat: Material, tile_of: Callable) -> Dictionary:
	var by := {}
	for i in range(0, marks.size(), EACH):
		var p := Vector2(marks[i + 1], marks[i + 2])
		var tile = tile_of.call(p)
		if not by.has(tile):
			by[tile] = []
		by[tile].append(i)
	var out := {}
	for tile in by:
		var n: int = by[tile].size() * 6
		var v := PackedVector3Array()
		var uv := PackedVector2Array()
		var uv2 := PackedVector2Array()
		var col := PackedColorArray()
		var nor := PackedVector3Array()
		v.resize(n)
		uv.resize(n)
		uv2.resize(n)
		col.resize(n)
		nor.resize(n)
		nor.fill(Vector3.UP)
		var at := 0
		for i: int in by[tile]:
			var p := Vector2(marks[i + 1], marks[i + 2])
			var d := Vector2(marks[i + 3], marks[i + 4])
			var half := Vector2(marks[i + 5] * 0.5, marks[i + 6] * 0.5 + 0.2)  # room at the sides to fade a thin line out
			for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var q: Vector2 = half * c
				var at_p := p + d * q.x + d.orthogonal() * -q.y
				v[at] = Vector3(at_p.x, PAINT_Y - CURB, at_p.y)
				uv[at] = q
				uv2[at] = Vector2(marks[i + 5], marks[i + 6])
				col[at] = Color(marks[i] / 10.0, marks[i + 7] / 1000.0, 0.0)
				at += 1
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = v
		a[Mesh.ARRAY_NORMAL] = nor
		a[Mesh.ARRAY_TEX_UV] = uv
		a[Mesh.ARRAY_TEX_UV2] = uv2
		a[Mesh.ARRAY_COLOR] = col
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		m.surface_set_material(0, mat)
		out[tile] = m
	return out
