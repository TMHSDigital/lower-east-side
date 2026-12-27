extends RefCounted
## The front doors of the houses, on fronts that have no shop: which get one, its number,
## which goes up along the street as in the real city, and the name some houses have in the stone.
## world/shop_front.gd makes them, as signs.gd's put_up() puts them there.

const DOORS := ["door_brown", "door_green", "door_gray"]
## Lines of catalog/line_sheet.gd, each once in the city, from the start outward.
const NAMES := ["THE PHILOMENA", "WHITCOMB ROOMS", "THE WINIFRED", "HOTEL CORWIN", "EUDORA COURT", "THE OTTILIE", "THE CLEMENTINE", "ISADORA COURT", "THE ROSAMUND"]
const EVERY := 4  # so many houses to one with a name
const LIT := {"WHITCOMB ROOMS": 2, "HOTEL CORWIN": 7}  # the lit sign over it (dressing.gd, NEON)
## Those of the block made by hand: where, the name, the door.
const FIXED := [[Vector2(-93.33, -97.52), "THE ROSALIND", 0, Vector2(-0.932, -0.363)], [Vector2(-106.40, -64.00), "", 2, Vector2(-0.932, -0.363)], [Vector2(-122.74, -64.17), "CORINTH COURT", 1, Vector2(0.932, 0.363)]]
const START := Vector2(-213, -152)
const LOT := 6.0  # meters of street to a number
const SIDES := [1.6, -1.95]  # meters to the right of the gate's middle

## `bare`: signs.gd's fronts without a shop. `samples`: city_builder.gd's
## street_samples. `keep_off`: [Vector2] tag spots and the like, which need their gate for themselves.
static func lay(bare: Array, samples: Array, keep_off: Array) -> Array:
	var cells := {}
	var ends := {}  # street -> the box round it
	for s in samples:
		if s.name == "":
			continue
		cells.get_or_add(Vector2i((s.p / 16.0).floor()), []).append(s)
		ends[s.name] = ends[s.name].expand(s.p) if ends.has(s.name) else Rect2(s.p, Vector2.ZERO)
	var by := {}  # [street, side] -> [[meters along it, house]]
	var all := []
	# Two of the fixed ones are on a front that two buildings share, which signs.gd doesn't count as one.
	var fixed_too := FIXED.filter(func(f): return not bare.any(func(g): return g.xz.distance_to(f[0]) < 1.0)).map(func(f): return {"xz": f[0] + f[3] * 0.05, "n": f[3]})
	for g in bare + fixed_too:
		if keep_off.any(func(q): return q.distance_to(g.xz) < 5.0):
			continue
		var s = _street(cells, g)
		if s == null:
			continue
		var h := absi(hash(Vector2i(g.xz.round())))
		var d := {"xz": g.xz, "n": g.n, "text": "", "house": {"x": SIDES[h % 2], "door": DOORS[(h / 2) % 3], "number": 0, "name": ""}, "look": {"neon": -1}}
		# From the Bowery to the river, and from downtown up.
		var box: Rect2 = ends[s.name]
		var up: Vector2 = s.dir
		if box.size.x > box.size.y:
			up *= signf(up.x)
		else:
			up *= -signf(up.y)
		var from := box.position if box.size.x > box.size.y else Vector2(box.position.x, box.end.y)
		var side: int = 1 if g.n.dot(up.orthogonal()) > 0.0 else 0
		var along: float = g.xz.x - from.x if box.size.x > box.size.y else from.y - g.xz.y
		by.get_or_add([s.name, side], []).append([along, d])
		d.street = s.name
		all.append(d)
	for key in by:
		by[key].sort_custom(func(a, b): return a[0] < b[0])
		var last := -1
		for e in by[key]:
			last = maxi(last + 2, floori(maxf(e[0], 0.0) / LOT) * 2 + key[1] + 1)
			e[1].house.number = last
	all.sort_custom(func(a, b): return a.xz.distance_squared_to(START) < b.xz.distance_squared_to(START))
	var i := 0
	var left := NAMES.duplicate()
	for d in all:
		var fixed := FIXED.filter(func(f): return f[0].distance_to(d.xz) < 1.0)
		if not fixed.is_empty():
			d.house.merge({"x": 1.6, "name": fixed[0][1], "door": DOORS[fixed[0][2]]}, true)
			continue
		i += 1
		if i % EVERY == 2 and not left.is_empty():
			d.house.name = left.pop_front()
			d.look.neon = LIT.get(d.house.name, -1)
	return all

static func _street(cells: Dictionary, g: Dictionary):
	var c := Vector2i((g.xz / 16.0).floor())
	var best = null
	var near := 45.0
	for x in range(c.x - 3, c.x + 4):
		for y in range(c.y - 3, c.y + 4):
			for s in cells.get(Vector2i(x, y), []):
				var d: float = s.p.distance_to(g.xz)
				if d < near and absf(s.dir.dot(g.n)) < 0.5 and (s.p - g.xz).dot(g.n) > 0.0:
					near = d
					best = s
	return best
