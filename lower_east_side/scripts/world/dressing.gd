extends Node3D
## What makes a street look lived in, laid by rule along every street of the map: cars parked
## at the curb, trash bags, cans, hydrants, chain-link round empty lots, awnings and lit signs
## over the shops, fire escapes, water tanks on the roofs and steam from the manholes. RICH is
## where it is laid on thickest; the same rules lay less of it everywhere else.
##
## It is all looks, but for the parked cars and the fences, which are solid (LAYER) to the
## player and to cars. Everything comes from the street's own numbers, so a street looks the
## same each time, and nothing the game places is moved by it: what it must keep off is handed
## to it. The ground round the player is dressed tile by tile as they go, a little each frame.

const Art := preload("res://scripts/art.gd")
const Cars := preload("res://scripts/cars.gd")
const ParkedBody := preload("res://scripts/vehicles/parked_body.gd")
const Knocks := preload("res://scripts/world/knocks.gd")
const ShopFront := preload("res://scripts/world/shop_front.gd")
const Pedestrian := preload("res://scripts/pedestrian.gd")
const Ground := preload("res://scripts/world/ground.gd")
const StreetGlow := preload("res://scripts/world/street_glow.gd")
const StreetKit := preload("res://scripts/world/street_kit.gd")
const StreetTrim := preload("res://scripts/world/street_trim.gd")
const Tiles := preload("res://scripts/world/tiles.gd")

const RICH: Array[Rect2] = [Rect2(-330, -270, 260, 230), Rect2(-260, -60, 330, 190)]
const PULL_OUT := 14.0  # meters from a car that can be stolen to the next one parked, so it can be driven off
const WAY := 1.6  # meters: a car parked at the curb leaves this much free either side of a way in, and more
const DOORWAY := 2.4  # meters either side of it without trash
const LAYER := 32  # solid to the player and to driven cars, unseen by everyone else
const DIR := "res://assets/props/"
const SLOT := 6.3  # meters of curb a parked car takes
const FROM_CURB := 1.12  # meters from the curb to the middle of a parked car
const DUMPSTERS := 3  # of a hundred cars, that many are a dumpster instead
const SEEN := 150.0  # meters to where a parked car is drawn
const SMALL := 70.0  # and to where a trash bag is
const KIT := 85.0  # and to where a pay phone or a sofa is
const LOW_KIT := 45.0  # and to where a crate or a chair is: a dozen pixels high there
const FLAT := 40.0  # and to where the litter on the ground is
const BLACK_IRON := Color(0.6, 0.6, 0.6, 0.12)
const CELL := 40.0  # meters: what is drawn many at once is drawn by squares of this
const FADE := 12.0  # and is gone by its distance over so many
const NEAR_IRON := 62.0  # and within which a fire escape has all its bars
const IRON_FADE := 9.0  # meters over which the flat ones come in, and then the bars go
const ROOF_SEEN := {"tank": 420.0, "hut": 300.0, "chimney": 200.0, "antenna": 110.0, "vent": 90.0, "dish": 90.0}
const FOOD := ["GROCERY", "DELI", "LIQUORS", "WINES", "FISH MARKET", "PIZZA", "COFFEE SHOP", "TAQUERIA", "DUMPLINGS", "CHINESE FOOD", "BAGELS", "BAKERY"]  # shops that put crates out
const POST := 0.25  # meters kept free round the middle of a street lamp
const CURB_STRIP := 1.05  # meters from the curb left to things: the walkers' line begins behind it (pedestrian.gd)
const PER_FRAME := 900  # microseconds a frame may spend on dressing
const PER_FRAME_TITLE := 6000  # behind the menus nobody feels it, nor right after a jump
const AT_ONCE := 50.0  # after a jump, the tiles this near are dressed before the next picture
const AWNING := 2.47  # meters: where it is fixed to the wall, right over the windows
const UNDER_AWNING := 2.1  # and its lowest edge
const AWNINGS: Array[Color] = [Color(0.05, 0.13, 0.08), Color(0.2, 0.035, 0.03), Color(0.04, 0.06, 0.15), Color(0.24, 0.15, 0.03), Color(0.06, 0.06, 0.065), Color(0.05, 0.12, 0.13)]
const ODDS := ["woodchair", "dresser", "bedframe", "microwave", "schoolchair", "plasticchair", "fruitbox", "papers"]  # that one or two of stand on the curb
const LOTS := ["mattress", "fruitbox", "woodchair", "milk", "bedframe", "armchair", "plasticchair", "dresser", "flats", "tv", "cabinet", "schoolchair"]  # and that lie in the heaps
const NEON: Array[Color] = [Color(1, 0.2, 0.15), Color(1, 0.7, 0.3), Color(0.3, 0.65, 1), Color(0.35, 1, 0.5), Color(1, 0.4, 0.7), Color(0.4, 1, 0.8), Color(1, 0.65, 0.2), Color(1, 0.3, 0.22)]

static var now: Node3D

var player: Node3D
var _b  # city_builder.gd
var _avoid := {}  # 8 m cell -> [Vector3(x, y, meters to keep off)]
var _ways := {}  # what has a way in -> where that starts, on the street
var _doors := {}  # 8 m cell -> [a shop's door (doors.gd)]
var _samples := {}  # tile -> [street sample]
var _hydrants := {}  # tile -> [{p, out}]
var _fronts := {}  # tile -> [shop front]
var _escapes := {}  # tile -> [fire escape]
var _tiles := {}  # tile -> its Node3D
var _jobs: Array = []  # what is still to be dressed: [tile, what to do]
var _at := Vector2i(99999, 99999)
var _was := Vector2.INF  # where the player was last frame
var _hurry := false  # after a jump, until all is dressed again
var _parked := {}  # 8 m cell -> [where the middle of a parked car is]
var _walls := {}  # tile -> its walls with windows (city_builder.gd, upper_walls)
var _lines := {}  # 8 m cell -> [[a, b]] where walkers go by (pedestrian.gd)
var _posts := {}  # 8 m cell -> [Vector2] of the street lamps
var _stood := {}  # 8 m cell -> [Vector3(x, y, meters round it)] of what stands along the curb
static var _kept := {}  # meshes and materials

func _ready() -> void:
	add_to_group("dressing")

## `keep_off`: [Vector3(x, y, meters)] nothing solid may stand in. `ways_in`: [Vector2] doors, job
## places and the like, to be walked up to straight from the street. `doors`: the shops' (doors.gd).
## `posts`: [Vector2] the street lamps, which nothing may stand in.
func setup(builder, shop_fronts: Array, keep_off: Array, ways_in: Array = [], doors: Array = [], posts: Array = []) -> void:
	for p in posts:
		_sort_posts(p)
	for d in doors:
		var c := Vector2i((d.p / 8.0).floor())
		if not _doors.has(c):
			_doors[c] = []
		_doors[c].append(d)
	name = "Dressing"
	now = self
	_b = builder
	_note_lines(builder.foot_paths)
	for k in keep_off:
		_keep_off(k)
	for p in ways_in:
		keep_way(p)
	for s in builder.street_samples:
		_sort_in(_samples, s.p, s)
	for f in shop_fronts:
		_sort_in(_fronts, f.xz, f)
	for e in builder.escapes:
		_sort_in(_escapes, e.p, e)
	for w in builder.upper_walls:
		_sort_in(_walls, w.a + w.along * w.l * 0.5, w)
	_roofs(builder.tanks, builder.roof_things)
	_steam()

## Remembers where walkers go, so that nothing is put down there.
func _note_lines(streets: Array) -> void:
	for st in streets:
		for i in st.pts.size() - 1:
			for side in [-1.0, 1.0]:
				var a := Pedestrian.sidewalk_point(st.pts[i], st.pts[i + 1], 0.0, st.w * 0.5, side)
				var b: Vector2 = a + st.pts[i + 1] - st.pts[i]
				for c in Pedestrian._cells(Rect2(a, Vector2.ZERO).expand(b).grow(1.0)):
					var mid := (Vector2(c) + Vector2(0.5, 0.5)) * 8.0
					if Geometry2D.get_closest_point_to_segment(mid, a, b).distance_to(mid) < 7.5:  # it comes within 1.8 m of the cell
						_lines.get_or_add(c, []).append([a, b])

## Whether something `r` meters round p leaves walkers their way.
func _off_lines(p: Vector2, r: float) -> bool:
	for l in _lines.get(Vector2i((p / 8.0).floor()), []):
		if Geometry2D.get_closest_point_to_segment(p, l[0], l[1]).distance_to(p) < r + Pedestrian.BODY:
			return false
	return true

func _keep_off(k: Vector3) -> void:
	var c := Vector2i(floori(k.x / 8.0), floori(k.y / 8.0))
	if not _avoid.has(c):
		_avoid[c] = []
	_avoid[c].append(k)

## Keeps the way from p to the nearest street free: no car across it, no fence. One that stands
## there already goes too, unless the player is near enough to see it.
func keep_way(p: Vector2) -> void:
	if _ways.has(p):
		return
	var to := way_out(_b.street_samples, p)
	_ways[p] = to
	for tile in _tiles:
		for n in _tiles[tile].get_children():
			var at := Vector2(n.position.x, n.position.z)
			if n is StaticBody3D and (Geometry2D.get_closest_point_to_segment(at, p, to).distance_to(at) < WAY if n.has_meta("piece") else in_way(at, p, to)) and player != null and at.distance_to(Vector2(player.global_position.x, player.global_position.z)) > SEEN:
				_take(n)
	for i in int(p.distance_to(to) / 1.0) + 1:
		var q := p.move_toward(to, i)
		_keep_off(Vector3(q.x, q.y, WAY))

## Whether something as long as a car, with its middle at `at`, stands in the way from p to the street.
static func in_way(at: Vector2, p: Vector2, to: Vector2) -> bool:
	return Geometry2D.get_closest_point_to_segment(at, p, to).distance_to(at) < 2.6 + 0.9

## Where the street nearest to p has its middle.
static func way_out(samples: Array, p: Vector2) -> Vector2:
	var best := p
	var near := INF
	for s in samples:
		var half: float = s.get("span", 15.0) * 0.5
		var q: Vector2 = s.p + s.dir * clampf((p - s.p).dot(s.dir), -half, half)
		if q.distance_squared_to(p) < near:
			near = q.distance_squared_to(p)
			best = q
	return best

static func _sort_in(by: Dictionary, p: Vector2, what) -> void:
	var tile := Tiles.tile_of(p)
	if not by.has(tile):
		by[tile] = []
	by[tile].append(what)

## The hydrants on this tile and those next to it: {"p", "out" over the street}.
func hydrants_near(p: Vector2) -> Array:
	var out := []
	var c := Tiles.tile_of(p)
	for x in [-1, 0, 1]:
		for y in [-1, 0, 1]:
			out.append_array(_hydrants.get(c + Vector2i(x, y), []))
	return out

## How thick it is laid on at p.
static func share(p: Vector2) -> float:
	for r in RICH:
		if r.has_point(p):
			return 1.0
	return 0.45

## The sign that hangs at a shop front: its number in the picture, or -1 for none.
static func neon_at(front: Dictionary) -> int:
	if front.has("look"):
		return front.look.neon
	var h := absi(hash(Vector3i(roundi(front.xz.x * 4.0), roundi(front.xz.y * 4.0), 77)))
	return (h / 1000) % 8 if h % 1000 < 330.0 * share(front.xz) else -1

## Adds the light of the signs to the city's.
static func light(glow: StreetGlow, shop_fronts: Array) -> void:
	for f in shop_fronts:
		var k := neon_at(f)
		if k >= 0:
			glow.add(f.xz + f.n * 1.6, 6.5, NEON[k], 0.55)
		elif absi(hash(f.xz)) % 3 == 0:  # the light of the shop itself
			glow.add(f.xz + f.n * 1.2, 5.0, Color(1.0, 0.85, 0.6), 0.32)

## Whether nothing here has to be kept free within `more` meters of what is kept off.
func _clear(p: Vector2, more := 0.0) -> bool:
	var c := Vector2i((p / 8.0).floor())
	for x in range(c.x - 1, c.x + 2):
		for y in range(c.y - 1, c.y + 2):
			for k: Vector3 in _avoid.get(Vector2i(x, y), []):
				if Vector2(k.x, k.y).distance_to(p) < k.z + more:
					return false
	return true

## Takes away what is solid within `r` meters of p: the game is about to put something there.
func clear_around(p: Vector2, r := PULL_OUT) -> void:
	var c := Vector2i((p / 8.0).floor())
	if not _avoid.has(c):
		_avoid[c] = []
	_avoid[c].append(Vector3(p.x, p.y, minf(r, 8.0)))
	if Knocks.now:
		Knocks.now.clear(p, minf(r, 2.5))
	for tile in _tiles:
		for n in _tiles[tile].get_children():
			if n is StaticBody3D and Vector2(n.position.x, n.position.z).distance_to(p) < (minf(r, 2.5) if n.has_meta("piece") else r):
				_take(n)

## Takes something solid away, with its picture if that is drawn together with others (_stand).
func _take(n: Node) -> void:
	if Knocks.now:
		Knocks.now.drop(n.get_child(0), n.get_parent())
	if n.has_meta("piece"):
		var which: Array = n.get_meta("piece")  # [name, its number among them, all of them]
		which[2][which[1]] = which[2][which[1]].scaled_local(Vector3.ZERO)
		var drawn: Array = n.get_parent().get_meta("Kit_" + which[0], [])  # [who draws it, as which of theirs]
		if not drawn.is_empty():
			drawn[which[1]][0].multimesh.set_instance_transform(drawn[which[1]][1], which[2][which[1]])
	n.queue_free()

## Dresses the ground round a point now, all of it (a screenshot, a test).
func finish(xz: Vector2) -> void:
	_round(Tiles.tile_of(xz))
	while not _jobs.is_empty():
		(_jobs.pop_front()[1] as Callable).call()

func _process(_delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	var xz := Vector2(player.global_position.x, player.global_position.z)
	var tile := Tiles.tile_of(xz)
	if tile != _at:
		_round(tile)
	if Tiles.jumped(_was, xz):  # woke up somewhere else: not on a bare street
		_hurry = true
		while not _jobs.is_empty() and Tiles.gap(_jobs[0][0], xz) < AT_ONCE:
			(_jobs.pop_front()[1] as Callable).call()
	_was = xz
	var t0 := Time.get_ticks_usec()
	while not _jobs.is_empty() and Time.get_ticks_usec() - t0 < (PER_FRAME_TITLE if GameState.on_title or _hurry else PER_FRAME):
		(_jobs.pop_front()[1] as Callable).call()
	if _jobs.is_empty():
		_hurry = false

func _round(c: Vector2i) -> void:
	_at = c
	for tile in _tiles.keys():
		if absi(tile.x - c.x) > 2 or absi(tile.y - c.y) > 2:
			_jobs = _jobs.filter(func(j): return j[0] != tile)
			if Knocks.now:
				Knocks.now.forget(_tiles[tile])
			_tiles[tile].queue_free()
			for cell in _parked.keys():
				if Tiles.tile_of(Vector2(cell) * 8.0 + Vector2(4, 4)) == tile:
					_parked.erase(cell)
			for cell in _stood.keys():
				if Tiles.tile_of(Vector2(cell) * 8.0 + Vector2(4, 4)) == tile:
					_stood.erase(cell)
			_tiles.erase(tile)
	var near := []
	for x in range(c.x - 1, c.x + 2):
		for y in range(c.y - 1, c.y + 2):
			near.append(Vector2i(x, y))
	near.sort_custom(func(a, b): return (a - c).length_squared() < (b - c).length_squared())
	for tile in near:
		if not _tiles.has(tile):
			_dress(tile)
	# The nearest first, each tile's work in its own order.
	var by := {}
	for j in _jobs:
		if not by.has(j[0]):
			by[j[0]] = []
		by[j[0]].append(j)
	var order := by.keys()
	var from := Vector2(player.global_position.x, player.global_position.z) if player else (Vector2(c) + Vector2(0.5, 0.5)) * Tiles.SIZE
	order.sort_custom(func(a, b): return Tiles.gap(a, from) < Tiles.gap(b, from))
	_jobs.clear()
	for tile in order:
		_jobs.append_array(by[tile])

func _dress(tile: Vector2i) -> void:
	var node := Node3D.new()
	node.name = "Dressed_%d_%d" % [tile.x, tile.y]
	add_child(node)
	_tiles[tile] = node
	var small := {}  # prop -> [Transform3D]
	for s in _samples.get(tile, []):
		for side in [-1.0, 1.0]:
			_jobs.append([tile, _curb.bind(node, s, side, small)])
	for f in _fronts.get(tile, []):
		if f.text in FOOD:
			_jobs.append([tile, _crates.bind(node, f, small)])
	_jobs.append([tile, func():
		for kind in small:
			if StreetKit.SOLID.has(kind) or kind in StreetKit.FLAT:
				_spread(node, "Kit_" + kind, StreetKit.mesh(kind), small[kind], small[kind].map(func(at): return StreetKit.color(kind, Vector2(at.origin.x, at.origin.z))), _seen_to(kind))
			else:
				_spread(node, "Prop_" + kind, _prop(kind), small[kind], range(small[kind].size()).map(func(i): return Color(fposmod(i * 0.37, 1.0), 0, 0)), SMALL if kind != "hydrant" else 110.0)
		_loosen(node, small)])
	_jobs.append([tile, _over_shops.bind(node, _fronts.get(tile, []))])
	_jobs.append([tile, _fire_escapes.bind(node, _escapes.get(tile, []))])
	_jobs.append([tile, _on_the_walls.bind(node, _walls.get(tile, []), _escapes.get(tile, []))])

## Tells world/knocks.gd what a car can knock over on a tile.
func _loosen(node: Node3D, small: Dictionary) -> void:
	if Knocks.now == null:
		return
	var shapes := {}
	for n in node.get_children():
		if n.has_meta("piece") and not n.is_queued_for_deletion():
			var which: Array = n.get_meta("piece")
			shapes[[which[0], which[1]]] = n.get_child(0)
	for kind in small:
		if kind in StreetKit.FLAT:
			continue
		var solid := StreetKit.SOLID.has(kind)
		var drawn: Array = node.get_meta(("Kit_" if solid else "Prop_") + kind, [])
		for i in drawn.size():
			if solid and not shapes.has([kind, i]):
				continue  # taken away again
			var by: MultiMeshInstance3D = drawn[i][0]
			Knocks.now.add(kind, small[kind][i], by.multimesh.mesh.get_aabb(), Knocks.draw.bind(by, drawn[i][1]), shapes.get([kind, i]), node)

# ---------------------------------------------------------------- along the curb

## One side of a street, half way to the samples on either side.
func _curb(node: Node3D, s: Dictionary, side: float, small: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([s.i, side, "curb"])
	var out: Vector2 = Vector2(-s.dir.y, s.dir.x) * side
	var hw: float = s.w * 0.5
	var span: float = s.get("span", 15.0)
	var thick := share(s.p)
	var hydrant := INF
	if rng.randf() < 0.16:
		var along := rng.randf_range(-0.35, 0.35) * span
		var p: Vector2 = s.p + s.dir * along + out * (hw + 0.62)
		if _on_walk(p) and _clear(p, -1.5):
			hydrant = along
			rng.randf()
			_mark(p, 1.1)
			_put(small, "hydrant", p, atan2(-out.x, -out.y), 1.0)  # its big mouth to the street
			if not _hydrants.get(Tiles.tile_of(p), []).any(func(h): return h.p == p):
				_sort_in(_hydrants, p, {"p": p, "out": -out, "name": ""})
	var slots := maxi(1, int(span / SLOT))
	for i in slots:
		var along := (i + 0.5) * span / slots - span * 0.5 + rng.randf_range(-0.25, 0.25)
		var roll := rng.randf()
		var model := rng.randi()
		var coat := rng.randi()
		if roll > 0.66 * thick + 0.05 or absf(along - hydrant) < 4.2:
			continue
		var p: Vector2 = s.p + s.dir * along + out * (hw - FROM_CURB + rng.randf_range(-0.05, 0.08))
		if _may_park(p, s.dir, out):
			if absi(hash([s.i, side, i, "dumpster"])) % 100 < DUMPSTERS and _off_doors(p + out * 0.2, StreetKit.SOLID[StreetKit.DUMPSTER].x * 0.5) and _off_lines(p + out * 0.2, 0.7):
				_dumpster(node, small, p, out)
			else:
				_park(node, p, s.dir * (-side), model, coat, rng)
	_furnish(node, s, side, small)
	# Trash goes out in heaps, between the cars and the walkers.
	if rng.randf() < 0.42 * thick:
		var mid := rng.randf_range(-0.4, 0.4) * span
		for i in rng.randi_range(3, 9):
			var p: Vector2 = s.p + s.dir * (mid + rng.randfn(0.0, 0.75)) + out * (hw + 0.42 + rng.randf() * 0.55)
			if absf(mid - hydrant) > 1.5 and _off_doors(p, 0.1) and _on_walk(p) and _clear(p, -2.5) and _off_ways(p) and _room(p, 0.3) and _off_lines(p, 0.15):
				var kind: String = "bag" if rng.randf() < 0.78 else "box"
				_put(small, kind, p, rng.randf() * TAU, rng.randf_range(0.8, 1.15), 0.42 if i > 5 and kind == "bag" else 0.0)
		if rng.randf() < 0.3:
			var p: Vector2 = s.p + s.dir * (mid + 1.7) + out * (hw + 0.55)
			if _on_walk(p) and _clear(p, -2.5) and _off_ways(p) and _room(p, 0.3):
				_put(small, "tire", p, rng.randf() * TAU, 1.0)
	var wall := _wall_at(s.p, out, hw)
	if wall > 0.0 and rng.randf() < 0.4 * thick:  # cans by the door
		for i in rng.randi_range(1, 3):
			var p: Vector2 = s.p + s.dir * (rng.randf_range(-0.3, 0.3) * span * 0.2 + i * 0.75) + out * (wall - 0.5)
			if _on_walk(p) and not _b.in_building(p) and _clear(p, -1.0) and _off_ways(p) and _off_doors(p, 0.35) and _off_lines(p, 0.3):
				_put(small, "can", p, rng.randf() * TAU, 1.0)
	elif wall < 0.0 and rng.randf() < 0.9 * thick:
		_fence(node, s, out, hw, span)
	_heaps(node, s, side, small)

## What the city and the neighbors put along one side of a street, in the strip by the curb. Its own
## random numbers, so that the cars and the trash stay where they were.
func _furnish(node: Node3D, s: Dictionary, side: float, small: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([s.i, side, "furniture"])
	var out: Vector2 = Vector2(-s.dir.y, s.dir.x) * side
	var hw: float = s.w * 0.5
	var span: float = s.get("span", 15.0)
	var thick := share(s.p)
	var place := func(kind: String, along: float, off: float, turn := 0.0) -> bool:
		for aside in [0.0, 0.9, -0.9]:  # a little further, if that is before a door or in a lamp
			var p: Vector2 = s.p + s.dir * (along + aside) + out * (hw + off)
			if _off_doors(p, 0.12 + StreetKit.SOLID[kind].x * 0.4) and _off_posts(p, StreetKit.SOLID[kind], atan2(out.x, out.y) + turn):
				return _stand(node, small, kind, p, out, turn)
		return false
	if hw > 4.0 and rng.randf() < 0.75 * thick and absi(hash([Tiles.tile_of(s.p), "meters"])) % 5 < 3:
		var slots := maxi(1, int(span / SLOT))  # as the cars park
		for i in slots:
			place.call("meter", i * span / slots - span * 0.5 + 0.3, 0.4)
	var at := func() -> float: return rng.randf_range(-0.42, 0.42) * span
	if rng.randf() < 0.22 * thick:
		place.call("phone", at.call(), 0.62)
	if rng.randf() < 0.3 * thick:
		place.call("basket", at.call(), 0.6)
	if rng.randf() < 0.13 * thick:
		place.call("mailbox", at.call(), 0.62)
	if rng.randf() < 0.22 * thick:  # a row of newspapers, never the same twice
		var from: float = at.call()
		var first := rng.randi() % 3
		for i in rng.randi_range(1, 3):
			place.call("news%d" % ((first + i) % 3), from + i * 0.56, 0.58, rng.randf_range(-0.05, 0.05))
	if rng.randf() < 0.05 * thick:
		place.call("bench", at.call(), 0.62)
	# Somebody moved out, or was moved out.
	if rng.randf() < 0.24 * thick:
		var from: float = at.call()
		var big: String = ["sofa", "armchair", "mattress", "cabinet", "sofa", "mattress"][rng.randi() % 6]
		if place.call(big, from, 0.6, rng.randf_range(-0.14, 0.14)):
			var beside: float = StreetKit.SOLID[big].x * 0.5
			if rng.randf() < 0.6:
				place.call("tv", from + beside + 0.5, 0.6, rng.randf_range(-0.7, 0.7))
			if rng.randf() < 0.5:
				place.call("suitcase", from - beside - 0.5, 0.55, rng.randf_range(-0.6, 0.6))
			for i in rng.randi_range(1, 4):  # and the bags that went with it
				var p: Vector2 = s.p + s.dir * (from + (beside + 1.0 + rng.randf() * 0.8) * (1.0 if rng.randf() < 0.5 else -1.0)) + out * (hw + rng.randf_range(0.4, 0.8))
				if _on_walk(p) and _clear(p, -2.5) and _off_ways(p) and _room(p, 0.25):
					_put(small, "bag" if rng.randf() < 0.7 else "box", p, rng.randf() * TAU, rng.randf_range(0.8, 1.1))

	_more(place, s, out, hw, span, thick, small)

## What else is thrown out (#121). Numbers of its own again: what was there before stays.
func _more(place: Callable, s: Dictionary, out: Vector2, hw: float, span: float, thick: float, small: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([s.i, out.round(), "more"])
	var at := func() -> float: return rng.randf_range(-0.44, 0.44) * span
	if rng.randf() < 0.34 * thick:  # one or two things, and what goes with them
		var from: float = at.call()
		var first := rng.randi() % ODDS.size()
		if place.call(ODDS[first], from, 0.6, rng.randf_range(-0.5, 0.5)) and rng.randf() < 0.55:
			var second: String = ODDS[(first + rng.randi_range(1, ODDS.size() - 1)) % ODDS.size()]
			place.call(second, from + (StreetKit.SOLID[ODDS[first]].x + StreetKit.SOLID[second].x) * 0.5 + 0.2, 0.6, rng.randf_range(-0.6, 0.6))
	if rng.randf() < 0.2 * thick:  # the paper goes out in bundles
		var from: float = at.call()
		place.call("flats", from, 0.58, rng.randf_range(-0.15, 0.15))
		if rng.randf() < 0.5:
			place.call("papers", from + 1.05, 0.55, rng.randf_range(-0.4, 0.4))
	for i in rng.randi_range(0, 2 if thick > 0.9 else 1):  # and what the wind leaves along the curb
		var p: Vector2 = s.p + s.dir * at.call() + out * (hw + 0.42)
		if -_b.ground.to_curb(p) > 0.38 and _on_walk(p) and _off_ways(p):
			_put(small, "litter", p, atan2(out.x, out.y) + PI * (rng.randi() % 2), rng.randf_range(0.75, 1.0))

## Crates at the curb before a shop that gets its goods in them.
func _crates(node: Node3D, front: Dictionary, small: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([front.xz.round(), "crates"])
	if rng.randf() > 0.55 * share(front.xz):
		return
	var n: Vector2 = front.n
	var deep: float = -_b.ground.to_curb(front.xz + n * 0.3) + 0.3
	if deep < 2.0 or deep > 8.0:
		return
	var along: Vector2 = n.orthogonal() * (1.0 if rng.randf() < 0.5 else -1.0)
	var from := rng.randf_range(0.6, 2.2)
	for i in rng.randi_range(1, 2):
		var kind: String = "milk" if not front.text in ["LIQUORS", "WINES"] and rng.randf() < 0.5 else ["fruitboxes", "fruitbox"][rng.randi() % 2]
		var p: Vector2 = front.xz + n * (deep - 0.58) + along * from
		if _off_doors(p, 0.12 + StreetKit.SOLID[kind].x * 0.4) and _stand(node, small, kind, p, -n, rng.randf_range(-0.2, 0.2)):
			from += StreetKit.SOLID[kind].x + 0.15
		else:
			from += 0.8

## A dumpster in the street, where a car would be parked.
func _dumpster(node: Node3D, small: Dictionary, p: Vector2, out: Vector2) -> void:
	var c := Vector2i((p / 8.0).floor())
	if not _parked.has(c):
		_parked[c] = []
	_parked[c].append(p)
	_set_down(node, small, StreetKit.DUMPSTER, p + out * 0.2, atan2(-out.x, -out.y), -Ground.CURB)

## Heaps where nobody clears them away: in the gaps between houses and on empty lots, well off the
## sidewalk, never two alike.
func _heaps(node: Node3D, s: Dictionary, side: float, small: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([s.i, side, "heap"])
	var out: Vector2 = Vector2(-s.dir.y, s.dir.x) * side
	for i in 3:
		var mid: Vector2 = s.p + s.dir * rng.randf_range(-0.5, 0.5) * s.get("span", 15.0) + out * (s.w * 0.5 + rng.randf_range(7.5, 12.0))
		if rng.randf() > 0.5 * share(s.p) + 0.2 or _b.in_building(mid) or not _in_a_gap(mid, s.dir, out):
			continue
		# Against the nearest wall.
		var to := Vector2.ZERO
		var near := 7.0
		for way: Vector2 in [s.dir, -s.dir, out]:
			for d in range(1, 14):
				if d * 0.5 < near and _b.in_building(mid + way * d * 0.5):
					near = d * 0.5
					to = way
		mid += to * (near - 1.3)
		var turn := rng.randf() * TAU
		var spots := []
		for k in rng.randi_range(9, 16):
			var p: Vector2 = mid + Vector2.from_angle(turn + k * 2.4) * (0.1 + 0.36 * sqrt(float(k)) + rng.randf() * 0.15)
			if _b.in_building(p) or _b.in_building(p + out * 0.6) or _b.in_building(p + s.dir * 0.6) or _b.in_building(p - s.dir * 0.6) or not _clear(p, 0.5) or not _off_ways(p) or not _off_doors(p, 0.8):
				continue
			spots.append(p)
		if spots.size() < 7:  # no room for a heap
			continue
		for k in spots.size():
			var p: Vector2 = spots[k]
			var roll := rng.randf()
			if roll < 0.55:
				_put(small, "bag", p, rng.randf() * TAU, rng.randf_range(0.85, 1.2), 0.4 if k < 3 and rng.randf() < 0.5 else 0.0)
			elif roll < 0.68:
				_put(small, "tire" if rng.randf() < 0.5 else "box", p, rng.randf() * TAU, 1.0)
			else:
				var kind: String = LOTS[rng.randi() % LOTS.size()]
				var r: float = maxf(StreetKit.SOLID[kind].x, StreetKit.SOLID[kind].z) * 0.5
				if _room(p, r * 0.6) and not (is_instance_valid(player) and Vector2(player.global_position.x, player.global_position.z).distance_to(p) < r + 0.6):
					_mark(p, r * 0.6)
					_set_down(node, small, kind, p, rng.randf() * TAU)
		if rng.randf() < 0.7:
			_put(small, "litter", mid + out.rotated(turn) * 1.5, turn, 1.0)
		return

## Off the street, on open ground, with a house to one side at least.
func _in_a_gap(p: Vector2, along: Vector2, out: Vector2) -> bool:
	if -_b.ground.to_curb(p) < 6.5 or _b.on_grass(p) or _b.roads.on_road(p, 5.0) or not _clear(p, 3.0) or not _off_ways(p):
		return false
	return [1.5, 3.0, 4.5, 6.0].any(func(d): return _b.in_building(p + along * d) or _b.in_building(p - along * d) or _b.in_building(p + out * d))

## Puts a piece of the kit at p with its front to the houses, if it fits there: all of it in the
## strip by a straight curb, off whatever has to stay free, beside a car and not where the player is.
func _stand(node: Node3D, small: Dictionary, kind: String, p: Vector2, out: Vector2, turn := 0.0) -> bool:
	var size: Vector3 = StreetKit.SOLID[kind]
	var along := Vector2(-out.y, out.x)
	for k in [-1.0, 0.0, 1.0]:
		var o: float = -_b.ground.to_curb(p + along * k * (size.x * 0.5 + 1.0))
		if o < size.z * 0.5 + 0.05 or o + size.z * 0.5 > CURB_STRIP + 0.05:
			return false
	var r := maxf(size.x, size.z) * 0.5
	if _car_near(p) < 1.45 or not _clear(p, r - 1.0) or not _off_ways(p) or not _room(p, r * 0.95) or not _off_lines(p, minf(size.x, size.z) * 0.5):
		return false
	if not _off_posts(p, size, atan2(out.x, out.y) + turn):
		return false
	for way: Vector2 in [out, -out, along, -along]:  # a sidewalk to get by on, not a ledge under a wall
		if _b.in_building(p + way * (r + (1.4 if way == out else 0.3))):
			return false
	if is_instance_valid(player) and Vector2(player.global_position.x, player.global_position.z).distance_to(p) < r + 0.6:
		return false
	_mark(p, r)
	_set_down(node, small, kind, p, atan2(out.x, out.y) + turn)
	return true

## A piece of the kit, and what stops the player at it.
func _set_down(node: Node3D, small: Dictionary, kind: String, p: Vector2, turn: float, up := 0.0) -> void:
	_put(small, kind, p, turn, 1.0, up)
	var body := StreetKit.body(kind, small[kind][-1])
	body.set_meta("piece", [kind, small[kind].size() - 1, small[kind]])
	node.add_child(body)

func _sort_posts(p: Vector2) -> void:
	_posts.get_or_add(Vector2i((p / 8.0).floor()), []).append(p)

## Whether a piece of this size at p, turned by `turn`, leaves the street lamps free, by POST.
func _off_posts(p: Vector2, size: Vector3, turn: float) -> bool:
	var c := Vector2i((p / 8.0).floor())
	for x in range(c.x - 1, c.x + 2):
		for y in range(c.y - 1, c.y + 2):
			for q: Vector2 in _posts.get(Vector2i(x, y), []):
				var to := (q - p).rotated(turn)  # as the piece sees it: x along its front, y out of it
				if absf(to.x) < size.x * 0.5 + POST and absf(to.y) < size.z * 0.5 + POST:
					return false
	return true

func _mark(p: Vector2, r: float) -> void:
	var c := Vector2i((p / 8.0).floor())
	if not _stood.has(c):
		_stood[c] = []
	_stood[c].append(Vector3(p.x, p.y, r))

## Whether nothing along the curb is within `r` meters of p.
func _room(p: Vector2, r: float) -> bool:
	var c := Vector2i((p / 8.0).floor())
	for x in range(c.x - 1, c.x + 2):
		for y in range(c.y - 1, c.y + 2):
			for k: Vector3 in _stood.get(Vector2i(x, y), []):
				if Vector2(k.x, k.y).distance_to(p) < k.z + r:
					return false
	return true

## How far off a piece of the kit is drawn: small ones not as far.
static func _seen_to(kind: String) -> float:
	if not StreetKit.SOLID.has(kind):
		return FLAT
	var size: Vector3 = StreetKit.SOLID[kind]
	return LOW_KIT if size.y < 1.0 and size.x < 1.0 else KIT

## The pieces of one kind from the street kit on a tile, seen up to `seen` meters.
## Many of a piece, drawn together by the squares of CELL meters they stand in. A whole tile's in one
## go is slower: all of them are worked on when one is in sight, and in full detail, since the nearest
## counts for all. It is the triangles that the furniture costs, not the draw calls.
func _spread(node: Node3D, as_name: String, mesh: Mesh, at: Array, colors: Array, seen: float) -> void:
	if mesh == null:
		return
	var cells := {}
	for i in at.size():
		var c := Vector2i(floori(at[i].origin.x / CELL), floori(at[i].origin.z / CELL))
		if not cells.has(c):
			cells[c] = []
		cells[c].append(i)
	var drawn := []
	drawn.resize(at.size())
	for c in cells:
		var here: Array = cells[c].map(func(i): return at[i])
		var mi := _many(node, mesh, here, cells[c].map(func(i): return colors[i] if i < colors.size() else Color.WHITE), 0.0)
		mi.name = "%s_%d_%d" % [as_name, c.x, c.y]
		mi.visibility_range_end = seen + CELL * 0.5  # measured from the middle of them all
		mi.visibility_range_end_margin = FADE
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mi.set_meta("at", here)
		for k in cells[c].size():
			drawn[cells[c][k]] = [mi, k]
	node.set_meta(as_name, drawn)

func _kit(node: Node3D, kind: String, at: Array, seen: float, tints := []) -> MultiMeshInstance3D:
	var mesh := StreetKit.mesh(kind)
	if mesh == null:
		return null
	if tints.is_empty():
		tints.resize(at.size())
		tints.fill(Color.WHITE)
	var mi := _many(node, mesh, at, tints, seen)
	if mi:
		mi.name = "Kit_" + kind
		mi.set_meta("at", at)
	return mi

## Whether p, and `r` meters to either side, is clear of what one sees of a shop's door from the street.
func _off_doors(p: Vector2, r: float) -> bool:
	var c := Vector2i((p / 8.0).floor())
	for x in range(c.x - 1, c.x + 2):
		for y in range(c.y - 1, c.y + 2):
			for d in _doors.get(Vector2i(x, y), []):
				var to: Vector2 = p - d.p
				var ahead := to.dot(d.n)
				if ahead > -0.5 and ahead < 7.0 and absf(to.dot(d.n.orthogonal())) < d.half + r:
					return false
	return true

## Whether p is beside every way from the street to a door, not in it: trash is no wall, but nobody
## puts it out in front of a shop.
func _off_ways(p: Vector2) -> bool:
	for from: Vector2 in _ways:
		if absf(from.x - p.x) < 20.0 and absf(from.y - p.y) < 20.0 and Geometry2D.get_closest_point_to_segment(p, from, _ways[from]).distance_to(p) < DOORWAY:
			return false
	return true

func _on_walk(p: Vector2) -> bool:
	var o: float = -_b.ground.to_curb(p)
	return o > 0.25 and o < 7.0 and _car_near(p) > 1.45

## Meters to the nearest car parked here, up to 8.
func _car_near(p: Vector2) -> float:
	var best := 8.0
	var c := Vector2i((p / 8.0).floor())
	for x in range(c.x - 1, c.x + 2):
		for y in range(c.y - 1, c.y + 2):
			for q: Vector2 in _parked.get(Vector2i(x, y), []):
				best = minf(best, q.distance_to(p))
	return best

func _put(small: Dictionary, kind: String, p: Vector2, turn: float, size: float, up := 0.0) -> void:
	if not small.has(kind):
		small[kind] = []
	small[kind].append(Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * size), Vector3(p.x, up, p.y)))

## Meters from the middle of the street to the building there, -1 if there is none near.
func _wall_at(p: Vector2, out: Vector2, hw: float) -> float:
	var d := hw + 1.5
	while d < hw + 11.0:
		if _b.in_building(p + out * d):
			return d
		d += 0.4
	return -1.0

## Whether a car can stand here: along a straight piece of curb that goes on far enough for no
## crossing, crosswalk or door to be blocked, and off everything the game has put there.
func _may_park(p: Vector2, dir: Vector2, out: Vector2) -> bool:
	for along in [-9.0, -5.5, -2.4, 0.0, 2.4, 5.5, 9.0]:
		var c: float = _b.ground.to_curb(p + dir * along + out * 0.95)
		if c < -0.35 or c > 0.75:
			return false
	for n in get_tree().get_nodes_in_group("parked_cars") if is_inside_tree() else []:
		if Vector2(n.global_position.x, n.global_position.z).distance_to(p) < PULL_OUT:
			return false
	for n in get_tree().get_nodes_in_group("drivable") if is_inside_tree() else []:
		if Vector2(n.global_position.x, n.global_position.z).distance_to(p) < 8.5:  # room to pull out
			return false  # one the player left here
	return _car_near(p) > 5.4 and _clear(p, 2.2) and _clear(p + dir * 2.3, 1.0) and _clear(p - dir * 2.3, 1.0) and not _b.in_building(p)

func _park(node: Node3D, p: Vector2, dir: Vector2, model: int, coat: int, rng: RandomNumberGenerator) -> void:
	var id: String = Cars.PARKED[model % Cars.PARKED.size()]
	if rng.randf() < 0.13:
		id = "van92" if rng.randf() < 0.6 else "box95"
	var car := Cars.make(id, Cars.PAINTS[coat % Cars.PAINTS.size()], Cars.plate_at(p))
	if car == null:
		return
	var cell := Vector2i((p / 8.0).floor())
	if not _parked.has(cell):
		_parked[cell] = []
	_parked[cell].append(p)
	var body := ParkedBody.new()
	body.car = car
	body.collision_layer = LAYER
	body.collision_mask = 0
	var box := Art._aabb(car, Transform3D.IDENTITY)
	var shape := CollisionShape3D.new()
	shape.shape = _shape(id, box)
	shape.position = Vector3(0, box.size.y * 0.5, box.get_center().z)
	body.add_child(shape)
	body.add_child(car)
	car.position.y = -Ground.CURB
	for mi: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = SEEN
	# A plain box throws its shadow: the car itself is too much to draw four times over.
	var shade := MeshInstance3D.new()
	shade.mesh = _shade(id, box)
	shade.position = Vector3(0, box.size.y * 0.46 - Ground.CURB, box.get_center().z)
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	shade.visibility_range_end = 80.0
	body.add_child(shade)
	body.position = Vector3(p.x, 0, p.y)
	body.rotation.y = atan2(dir.x, dir.y) + rng.randf_range(-0.025, 0.025)
	node.add_child(body)

static func _shape(id: String, box: AABB) -> BoxShape3D:
	if not _kept.has("shape " + id):
		var b := BoxShape3D.new()
		b.size = Vector3(minf(box.size.x, 1.9), box.size.y, box.size.z)
		_kept["shape " + id] = b
	return _kept["shape " + id]

static func _shade(id: String, box: AABB) -> BoxMesh:
	if not _kept.has("shade " + id):
		var b := BoxMesh.new()
		b.size = Vector3(minf(box.size.x, 1.9) * 0.88, box.size.y * 0.72, box.size.z * 0.93)
		_kept["shade " + id] = b
	return _kept["shade " + id]

# ---------------------------------------------------------------- fences

func _fence(node: Node3D, s: Dictionary, out: Vector2, hw: float, span: float) -> void:
	var l := minf(span - 2.2, 14.0)
	if l < 5.0:
		return
	var mid: Vector2 = s.p + out * (hw + 4.6)
	for along in [-0.5, -0.25, 0.0, 0.25, 0.5]:
		var p: Vector2 = mid + s.dir * along * l
		var o: float = -_b.ground.to_curb(p)
		if o < 4.0 or o > 5.4 or _b.in_building(p) or _b.in_building(p + out * 2.0) or not _clear(p, 3.0) or _b.on_grass(p + out):
			return
	var body := StaticBody3D.new()
	body.collision_layer = LAYER
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(l, 2.3, 0.12)
	shape.shape = b
	shape.position.y = 1.15
	body.add_child(shape)
	var mi := MeshInstance3D.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_piece(st, Vector3(-l * 0.5, 0, 0), Vector3.RIGHT * l, Vector3.UP * 2.3, 0.6)
	mi.mesh = st.commit()
	mi.material_override = _iron()
	mi.visibility_range_end = SEEN
	body.add_child(mi)
	body.position = Vector3(mid.x, 0, mid.y)
	body.rotation.y = -atan2(s.dir.y, s.dir.x)
	node.add_child(body)

## A flat piece of ironwork from a corner along x and y (shaders/iron.gdshader).
static func _piece(st: SurfaceTool, at: Vector3, x: Vector3, y: Vector3, kind: float) -> void:
	var size := Vector2(x.length(), y.length())
	st.set_normal(x.cross(y).normalized())
	st.set_color(Color(kind, 0, 0))
	st.set_uv2(size)
	for c in [Vector2(0, 0), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), Vector2(0, 1), Vector2(1, 1)]:
		st.set_uv(c * size)
		st.add_vertex(at + x * c.x + y * c.y)

static func _iron() -> ShaderMaterial:
	if not _kept.has("iron"):
		_kept.iron = _material("iron")
	return _kept.iron

static func _material(shader: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/%s.gdshader" % shader)
	return m

## The materials that show the street's light or get wet.
static func materials() -> Array:
	return [_iron(), _look(0), _look(1), _look(2), _steam_mat()] + ShopFront.materials()

static func _look(what: int) -> ShaderMaterial:
	var key := "look %d" % what
	if not _kept.has(key):
		var m := _material("awning" if what == 1 else "dressing")
		m.set_shader_parameter("what", what)
		var pic: Resource = Art.first([DIR + "props.webp"]) if what == 0 else Art.first([DIR + "neon.webp"]) if what == 2 else null
		if pic:
			m.set_shader_parameter("picture", pic)
		_kept[key] = m
	return _kept[key]

static func _steam_mat() -> ShaderMaterial:
	if not _kept.has("steam"):
		_kept.steam = _material("steam")
	return _kept.steam

# ---------------------------------------------------------------- pieces drawn many at once

static func _prop(kind: String) -> Mesh:
	if not _kept.has(kind):
		var path := DIR + kind + ".glb"
		var scene: Node = (load(path) as PackedScene).instantiate() if ResourceLoader.exists(path) else null
		var found := scene.find_children("*", "MeshInstance3D", true, false) if scene else []
		var mesh: Mesh = found[0].mesh.duplicate() if not found.is_empty() else BoxMesh.new()
		if mesh is ArrayMesh:
			mesh.surface_set_material(0, _look(0))
		if scene:
			scene.free()
		_kept[kind] = mesh
	return _kept[kind]

static func _many(node: Node3D, mesh: Mesh, at: Array, colors: Array, seen: float) -> MultiMeshInstance3D:
	if at.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = at.size()
	for i in at.size():
		mm.set_instance_transform(i, at[i])
		mm.set_instance_color(i, colors[i] if i < colors.size() else Color(fposmod(i * 0.37, 1.0), 0, 0))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if seen > 0.0:
		mi.visibility_range_end = seen + Tiles.SIZE * 0.5  # measured from the middle of them all
	node.add_child(mi)
	return mi

## Awnings and lit signs.
func _over_shops(node: Node3D, fronts: Array) -> void:
	var cloth := []
	var colors := []
	var signs := []
	var which := []
	var garages := get_tree().get_nodes_in_group("garages") if is_inside_tree() else []
	for f in fronts:
		var h := absi(hash(Vector3i(roundi(f.xz.x * 4.0), roundi(f.xz.y * 4.0), 5)))
		var b := Basis(Vector3.UP, atan2(f.n.x, f.n.y))
		# A garage has its own board and doors: no neighbor's awning over them.
		var bare := garages.any(func(g): return Vector2(g.global_position.x, g.global_position.z).distance_to(f.xz) < 6.5)
		if h % 100 < 34.0 * share(f.xz) and not bare and not f.has("look"):
			var c: Color = AWNINGS[(h / 100) % AWNINGS.size()]
			c.a = 1.0 if (h / 1000) % 5 < 2 else 0.0
			cloth.append(Transform3D(b, Vector3(f.xz.x, AWNING, f.xz.y)))
			colors.append(c)
		var k := neon_at(f)
		if k >= 0:
			signs.append(Transform3D(b, Vector3(f.xz.x, 3.35, f.xz.y) + b.x * 2.55))
			which.append(Color((k + 0.5) / 8.0, 0, 0))
	_many(node, _awning(), cloth, colors, 170.0)
	_many(node, _blade(), signs, which, 260.0)

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.set_normal((c - a).cross(b - a).normalized())
	for k in [[a, 0, 1], [c, 1, 0], [b, 1, 1], [a, 0, 1], [d, 0, 0], [c, 1, 0]]:
		st.set_uv(Vector2(k[1], k[2]))
		st.add_vertex(k[0])

## High enough that one sees the whole door under it from across the sidewalk.
static func _awning() -> Mesh:
	if not _kept.has("awning"):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var w := 2.6
		var out := 1.0
		var down := AWNING - UNDER_AWNING
		var edge := 0.17 - down  # it ends in a strip that hangs
		_quad(st, Vector3(-w, edge, out), Vector3(w, edge, out), Vector3(w, 0.0, 0.03), Vector3(-w, 0.0, 0.03))
		_quad(st, Vector3(-w, -down, out), Vector3(w, -down, out), Vector3(w, edge, out), Vector3(-w, edge, out))
		for x in [-w, w]:
			_quad(st, Vector3(x, edge, 0.03), Vector3(x, edge, out), Vector3(x, edge + 0.02, out), Vector3(x, 0.0, 0.03))
		var m := st.commit()
		m.surface_set_material(0, _look(1))
		_kept.awning = m
	return _kept.awning

## A sign that stands out from the wall, to be read from both ends of the street.
static func _blade() -> Mesh:
	if not _kept.has("blade"):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var a := 0.25
		var b := 1.2
		var t := 0.08
		_quad(st, Vector3(t, 0, b), Vector3(t, 0, a), Vector3(t, 1.9, a), Vector3(t, 1.9, b))
		_quad(st, Vector3(-t, 0, a), Vector3(-t, 0, b), Vector3(-t, 1.9, b), Vector3(-t, 1.9, a))
		var m := st.commit()
		m.surface_set_material(0, _look(2))
		_kept.blade = m
	return _kept.blade

## A platform with its railing at every upper floor, and the steps between them. `p` is on the
## wall, between two rows of windows; `w` is how wide both together are.
func _fire_escapes(node: Node3D, all: Array) -> void:
	for e in all:
		var street := false
		for d in [4.0, 7.0, 10.0]:
			street = street or _b.roads.on_road(e.p + e.n * d, 0.5)
		if not street or e.floors < 2:
			continue
		var at := []
		var turn := Basis(Vector3.UP, atan2(e.n.x, e.n.y))
		for fl in range(1, e.floors):
			# The steps go the other way on every other floor.
			var flip := 1.0 if fl % 2 == 0 else -1.0
			var b := turn * Basis(Vector3(e.w / 4.4 * flip, 0, 0), Vector3.UP, Vector3(0, 0, 1))
			at.append(Transform3D(b, Vector3(e.p.x, fl * 3.3 + 0.6, e.p.y)))
		var top := [at.pop_back()]
		# Bars and steps near by; from farther off flat pieces, whose bars don't flicker.
		var ladder: Transform3D = (at + top)[0]
		ladder.origin.y += 1.35  # drawn up, out of reach
		for k in [["landing", at], ["landing_top", top], ["ladder", [ladder]]]:
			var near := _kit(node, k[0], k[1], 0.0, k[1].map(func(_t): return BLACK_IRON))
			if near:
				near.name = "Escape"
				near.visibility_range_end = NEAR_IRON
				near.visibility_range_end_margin = IRON_FADE
				near.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		for mi in [_many(node, _landing(true), at, [], 200.0), _many(node, _landing(false), top, [], 200.0)]:
			if mi:
				mi.visibility_range_begin = NEAR_IRON - IRON_FADE * 2.0
				mi.visibility_range_begin_margin = IRON_FADE
				mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

## Air conditioners in the windows, as the shader lays those out (facade.gdshader), and a dish
## here and there; none behind a fire escape.
func _on_the_walls(node: Node3D, walls: Array, escapes: Array) -> void:
	var at := []
	var tints := []
	var dishes := []
	for w in walls:
		var mid: Vector2 = w.a + w.along * w.l * 0.5
		var off: float = -_b.ground.to_curb(mid + w.n * 1.0)
		if off < 0.0 or off > 9.0:  # only what a street sees
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([Vector2i((mid * 8.0).round()), "windows"])
		var many := rng.randf_range(0.03, 0.2)
		var bays := maxf(1.0, floorf(w.l / lerpf(2.0, 2.9, w.seed) + 0.35))
		var wide: float = w.l / bays
		var turn := Basis(Vector3.UP, atan2(w.n.x, w.n.y))
		for fl in range(1, int((w.h - 1.0) / 3.3)):
			for bay in int(bays):
				var roll := rng.randf()
				if roll > many:
					continue
				var p: Vector2 = w.a + w.along * (bay + 0.5) * wide
				if escapes.any(func(e): return e.p.distance_to(p) < e.w * 0.5 + 0.7 and e.n.dot(w.n) > 0.9):
					continue
				if roll < many * 0.06:
					dishes.append(Transform3D(turn, Vector3(p.x + w.along.x * wide * 0.5, fl * 3.3 + 1.2, p.y + w.along.y * wide * 0.5)))
					continue
				at.append(Transform3D(turn.scaled_local(Vector3(minf(0.52, wide * 0.36) * 2.0 / 1.02, 1, 1)), Vector3(p.x, fl * 3.3 + 0.88, p.y)))
				tints.append(Color.WHITE.lerp(Color(0.62, 0.55, 0.42), rng.randf()).darkened(rng.randf() * 0.3))
	_spread(node, "Coolers", StreetKit.mesh("ac"), at, tints, 110.0)
	_spread(node, "Dishes", StreetKit.mesh("dish"), dishes, [], 80.0)

static func _landing(steps: bool) -> Mesh:
	var key := "landing %s" % steps
	if not _kept.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var w := 2.2
		var out := 1.0
		_piece(st, Vector3(-w, 0, 0.04), Vector3(w * 2, 0, 0), Vector3(0, 0, out), 0.2)
		_piece(st, Vector3(-w, -0.1, out), Vector3(w * 2, 0, 0), Vector3(0, 0.12, 0), 0.8)
		_piece(st, Vector3(-w, 0, out + 0.03), Vector3(w * 2, 0, 0), Vector3(0, 0.92, 0), 0.0)
		for x in [-w, w]:
			_piece(st, Vector3(x, 0, 0.04), Vector3(0, 0, out), Vector3(0, 0.92, 0), 0.0)
			_piece(st, Vector3(x * 0.92 - 0.03, -0.75, 0.03), Vector3(0.06, 0, 0), Vector3(0, 0.75, out - 0.1), 0.8)
		if steps:
			_piece(st, Vector3(-1.5, 0, 0.42), Vector3(0, 0, 0.52), Vector3(2.7, 3.3, 0), 0.4)
			_piece(st, Vector3(-1.5, 0.75, 0.96), Vector3(0.05, -0.04, 0), Vector3(2.7, 3.3, 0), 0.8)
		var m := st.commit()
		m.surface_set_material(0, _iron())
		_kept[key] = m
	return _kept[key]

# ---------------------------------------------------------------- once for the whole city

## What stands on the roofs, tile by tile, each kind as far as it is made out.
func _roofs(tanks: Array, things: Array) -> void:
	var at := {}  # [tile, kind] -> [Transform3D]
	for t in tanks.map(func(k): return k.merged({"kind": "tank"})) + things:
		_sort_in(at, Vector2(t.p.x, t.p.z), t)
	for tile in at:
		var kinds := {}
		for t in at[tile]:
			if not kinds.has(t.kind):
				kinds[t.kind] = []
			kinds[t.kind].append(Transform3D(Basis(Vector3.UP, t.turn).scaled(Vector3.ONE * t.size), t.p))
		for kind in kinds:
			_spread(self, "Roof_" + kind, StreetKit.mesh(kind), kinds[kind], [], ROOF_SEEN[kind])

func _steam() -> void:
	var at := []
	for p: Vector2 in _b.ground.manholes():
		if absi(hash(Vector2i(p.round()))) % 100 < 26.0 * share(p) - 6.0:
			at.append(Transform3D(Basis(), Vector3(p.x, -Ground.CURB, p.y)))
	var quad := QuadMesh.new()
	quad.size = Vector2(2.2, 4.2)
	quad.center_offset = Vector3(0, 2.1, 0)
	quad.flip_faces = false
	var mesh := ArrayMesh.new()
	var a := quad.get_mesh_arrays()
	for i in a[Mesh.ARRAY_TEX_UV].size():
		a[Mesh.ARRAY_TEX_UV][i].y = 1.0 - a[Mesh.ARRAY_TEX_UV][i].y
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	mesh.surface_set_material(0, _steam_mat())
	var mi := _many(self, mesh, at, [], 0.0)
	if mi:
		mi.name = "Steam"
