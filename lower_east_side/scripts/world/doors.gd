extends RefCounted
## Where the storefronts have their doors. The doors themselves are drawn by the walls' shader
## (shaders/facade.gdshader), in a hole in the wall, so they cost no draw call; this works out where
## along each front one goes, and tells the shader through a small map.
##
## A front is a square of FRONT meters along the world's axes, cut off where its wall ends: a "piece".
## Its door goes to one side as a rule, or to the middle, wherever no lamp, pole or stoop stands
## before it. Walls that face no street aren't in the map: the shader puts their doors by itself.

const FRONT := 6.0  # meters, as signs.gd and the shader have it
const CELL := 1.0  # meters to a pixel of the map
const GLASS := Vector2(0.45, 5.91)  # where a front's window begins and ends, meters
const EDGE := 0.12  # meters of window at least beside a door
const SINGLE := 0.56  # half as wide as a door, frame and all
const DOUBLE := 0.95
const STEP := 0.1  # meters: how exactly the map says where it is
const NONE := 63
const GATE := 62  # none, and its gate is down: the piece beside it has the door
const WAYS := 32  # directions a wall can face, to tell two walls at a corner apart
const STREET := 9.0  # meters from the wall to the curb at most
const BIG := ["GROCERY", "FURNITURE", "PHARMACY", "DISCOUNT", "99c STORE", "LAUNDROMAT"]  # two leaves
const SLANT := 0.7  # meters to the side for each meter before the door: a post in there covers it for whoever comes at an angle
const NEVER := 100.0  # as bad as something that stands right before the wall

## `walls`: [[a, b, outward normal]]. `city`: the builder, for the curbs and the buildings.
## `fronts`: signs.gd, shop_fronts(). `own`: [[Vector2, _]] fronts
## whose door is a real one (signs.gd, own_fronts). `middle`: [Vector2] signs that have to have the
## door under them. `blocks`: [[Vector2, meters round it, how bad]] what a door shouldn't be behind.
## Out come [{"p" the door's middle on the wall, "n", "half", "key", "pos", "none", "shop" its front, if it has one}].
static func lay(walls: Array, city, fronts: Array, own: Array, middle: Array, blocks: Array) -> Array:
	var near := {}
	for b in blocks:
		var c := Vector2i((b[0] / 8.0).floor())
		if not near.has(c):
			near[c] = []
		near[c].append(b)
	var signs := {}
	for f in fronts:
		signs.get_or_add(Vector2i(f.xz.floor()), []).append(f)
	var mine := {}
	for o in own:
		mine[Vector2i(o[0].floor())] = true
	var out := []
	var rows := {}  # the doors of every front, by where it is and the way it faces
	for w in walls:
		var n: Vector2 = w[2]
		var mid: Vector2 = (w[0] + w[1]) * 0.5
		var far: bool = [mid, w[0], w[1]].all(func(p): return -city.ground.to_curb(p + n * 0.5) > STREET)
		var t := Vector2(-n.y, n.x)
		var ua: float = w[0].dot(t)
		var ub: float = w[1].dot(t)
		var lo := minf(ua, ub)
		var hi := maxf(ua, ub)
		for k in range(floori(lo / FRONT), ceili(hi / FRONT)):
			var from := maxf(lo, k * FRONT)
			var to := minf(hi, (k + 1) * FRONT)
			var on := func(u: float) -> Vector2: return w[0] + t * (u - ua)
			var front: Vector2 = on.call((k + 0.5) * FRONT)
			var d := {"n": n, "key": on.call((from + to) * 0.5), "none": true, "p": front, "half": SINGLE, "pos": 0}
			var shop: Dictionary = {}
			for near_by in _cells(front + n * 0.05):
				for f in signs.get(near_by, []):  # where walls meet askew there can be two within a meter
					if shop.is_empty() or f.xz.distance_to(front) < shop.xz.distance_to(front):
						shop = f
			var text: String = shop.get("text", "")
			if text != "" and shop.n.dot(n) > 0.99:
				d.shop = shop
			# Nobody sees a wall with the next house against it, and it would take the pixels of others.
			if far and text == "" or city.in_building(d.key + n * 0.4):
				continue
			if not _has(mine, front):
				var h := absi(hash(Vector2i(k, roundi(front.x + front.y * 3.0))))
				var half := DOUBLE if text in BIG or text == "" and h % 11 == 0 else SINGLE
				var a := maxf(from, k * FRONT + GLASS.x) + EDGE + half
				var b := minf(to, k * FRONT + GLASS.y) - EDGE - half
				if a > b and half == DOUBLE:
					half = SINGLE
					a -= DOUBLE - SINGLE
					b += DOUBLE - SINGLE
				if a <= b:
					var tries := [a, b, (a + b) * 0.5] if h % 5 < 2 else [b, a, (a + b) * 0.5] if h % 5 < 4 else [(a + b) * 0.5, a, b]
					if middle.any(func(m): return m.distance_to(front) < 1.0):
						tries = [(a + b) * 0.5]
					else:
						for i in range(1, int((b - a) / 0.4)):
							tries.append(a + i * 0.4)
					var best := INF
					for u: float in tries:
						u = from + roundf((u - from) / STEP) * STEP
						var bad := _behind(near, on.call(u), n, t, half)
						for side in [-half, half]:
							if city.in_building(on.call(u + side) + n * 0.4):
								bad += NEVER
						if bad < best:
							best = bad
							d.p = on.call(u)
							d.pos = roundi((u - from) / STEP)
						if bad == 0.0:
							break
					if best < NEVER:
						d.none = false
						d.half = half
			out.append(d)
			if not d.none:
				var row := Vector2i(k, way(n))
				if not rows.has(row):
					rows[row] = []
				rows[row].append([d, from, to, w[0].dot(n)])
	# Where two houses share a front, it is one shop with one door. The longer piece has it.
	for row: Array in rows.values():
		row.sort_custom(func(a, b): return a[2] - a[1] > b[2] - b[1])
		for i in row.size():
			for j in range(i + 1, row.size()):
				var a: Array = row[i]
				var b: Array = row[j]
				if not a[0].none and not b[0].none and absf(a[3] - b[3]) < 1.0 and (b[1] > a[2] - 0.1 or b[2] < a[1] + 0.1):
					b[0].none = true
					b[0].gate = true
	return out

## Where along the curb a lamp at each of `spots` ([{p, ..}]) stands before no door: at the pillar between
## two fronts, whose doors can then go to their far sides. Moves it there if `is_free` says it can stand
## there ((Vector2) -> bool), and returns how many it moved.
static func between(spots: Array, walls: Array, is_free: Callable) -> int:
	var near := {}
	for w in walls:
		for i in ceili(w[0].distance_to(w[1]) / 4.0) + 1:
			var c := Vector2i((w[0].move_toward(w[1], i * 4.0) / 8.0).floor())
			if not near.has(c):
				near[c] = []
			if not w in near[c]:
				near[c].append(w)
	var moved := 0
	for s in spots:
		var best := STREET
		var wall = null
		var c := Vector2i((s.p / 8.0).floor())
		for x in range(c.x - 1, c.x + 2):
			for y in range(c.y - 1, c.y + 2):
				for w in near.get(Vector2i(x, y), []):
					var ahead: float = (s.p - w[0]).dot(w[2])
					if ahead > 0.5 and ahead < best and Geometry2D.get_closest_point_to_segment(s.p, w[0], w[1]).distance_to(s.p) < ahead + 0.5:
						best = ahead
						wall = w
		if wall == null:
			continue
		var t := Vector2(-wall[2].y, wall[2].x)
		var u: float = s.p.dot(t)
		var by := roundf(u / FRONT) * FRONT - u
		for much in [1.0, 0.7]:
			if absf(by) > 0.2 and is_free.call(s.p + t * by * much):
				s.p += t * by * much
				moved += 1
				break
	return moved

static func _cells(p: Vector2) -> Array:
	var out := []
	for q in [Vector2(-0.1, -0.1), Vector2(0.1, -0.1), Vector2(-0.1, 0.1), Vector2(0.1, 0.1)]:
		out.append(Vector2i((p + q).floor()))
	return out

static func _has(where: Dictionary, p: Vector2) -> bool:
	return _cells(p).any(func(c): return where.has(c))

## How much stands between a door at p and the street.
static func _behind(near: Dictionary, p: Vector2, n: Vector2, t: Vector2, half: float) -> float:
	var bad := 0.0
	var c := Vector2i((p / 8.0).floor())
	for x in range(c.x - 1, c.x + 2):
		for y in range(c.y - 1, c.y + 2):
			for b in near.get(Vector2i(x, y), []):
				var d: Vector2 = b[0] - p
				var ahead := d.dot(n)
				var aside: float = absf(d.dot(t)) - half - b[1]
				if ahead > -1.5 and ahead < 7.0 and aside < 0.0:
					bad += b[2]
				elif ahead > 0.3 and ahead < 9.0 and aside < ahead * SLANT and b[2] < NEVER:
					bad += minf(b[2], 1.0) * 0.6 * (1.0 - maxf(aside, 0.0) / (ahead * SLANT))
	return bad

## Which of the WAYS a wall faces.
static func way(n: Vector2) -> int:
	return posmod(roundi(atan2(n.y, n.x) / TAU * WAYS), WAYS)

## Gives the walls' material the map: red is where the door is along its piece, in STEPs and one more
## (NONE: there is none, GATE: nor a window), green the way the wall faces, and WAYS more for a door of two leaves.
static func chart(material: ShaderMaterial, doors: Array) -> void:
	if doors.is_empty():
		return
	var box := Rect2(doors[0].key, Vector2.ZERO)
	for d in doors:
		box = box.expand(d.key)
	box = box.grow(CELL * 2.0)
	var img := Image.create(ceili(box.size.x / CELL), ceili(box.size.y / CELL), false, Image.FORMAT_RG8)
	for real in [true, false]:  # a door before none, where two fronts at a corner share a pixel
		for d in doors:
			if d.none == real:
				continue
			var c := Color8(GATE if d.has("gate") else NONE if d.none else d.pos + 1, way(d.n) + (WAYS if d.half == DOUBLE else 0), 0)
			for at in _cells((d.key - box.position) / CELL):
				if img.get_pixelv(at).r8 == 0:
					img.set_pixelv(at, c)
	material.set_shader_parameter("door_map", ImageTexture.create_from_image(img))
	material.set_shader_parameter("doors_from", box.position)
