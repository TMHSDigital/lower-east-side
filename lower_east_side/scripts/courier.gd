extends "res://scripts/jobs/contact.gd"
## The courier, Lenny (contacts.gd), contact 1: his package runs are the job "delivery"
## (catalog/jobs.gd), run by jobs/job_runner.gd like any other. A run goes to a
## drop-off ("@drop") 120 to 300 m away; get it there before the clock runs out and it
## pays $120 to $200, more for the longer walks. Run out of time or go down and the
## package is gone, with no pay. One run at a time, and a short wait between them.
## The walking graph and the formulas for a run's pay and time live here too.

const Things := preload("res://scripts/world/things.gd")
const MIN_DIST := 120.0  # metres from the contact to the drop-off
const MAX_DIST := 300.0
const MIN_PAY := 120
const MAX_PAY := 200
# Time allowed, by the walk along the streets (walk_length()): a sprint (8 m/s)
# makes it with time to spare; a stroll doesn't.
const TIME_BASE := 10.0
const TIME_PER_M := 0.2
const PICKUP_HEAT := 6.0  # carrying for a stranger is a small risk, less than half a car (jobs.gd start_heat)
const COOLDOWN := 45.0  # jobs.gd's cooldown for "delivery"
const SNAP := 1.0  # street segment ends this close together are one corner
const BLOCK_STEP := 3.0  # metres between the checks for buildings standing on a street

## The street network as a walking graph, from the road segments drop_spots() was
## given: time and pay go by the walk along it, not the straight line, which can be
## half the walk when the drop-off is round the back of a long block.
static var streets := {}

var _stuff: Array = []  # his hand truck and what is on it
var drops: Array = []  # open-sidewalk spots (Vector2) a package can go to; main.gd fills this
var _rng := RandomNumberGenerator.new()

func _init() -> void:
	contact_id = "lenny"
	_rng.randomize()

## A drop-off for a run taken here: a random spot MIN_DIST to MAX_DIST away, or null.
func next_drop(from: Vector2):
	return pick_drop(from, drops, _rng)

## Pay for a run of this many metres on foot (walk_length()).
static func pay_for(dist: float) -> int:
	var t := clampf((dist - MIN_DIST) / (MAX_DIST - MIN_DIST), 0.0, 1.0)
	return roundi(lerpf(MIN_PAY, MAX_PAY, t))

## Seconds allowed for a run of this many metres on foot (walk_length()).
static func time_for(dist: float) -> float:
	return TIME_BASE + dist * TIME_PER_M

## A random spot MIN_DIST to MAX_DIST from from, or null if none is in range.
static func pick_drop(from: Vector2, spots: Array, rng: RandomNumberGenerator):
	var ok := spots.filter(func(p): return p.distance_to(from) >= MIN_DIST and p.distance_to(from) <= MAX_DIST)
	if ok.is_empty():
		return null
	return ok[rng.randi() % ok.size()]

## A walking graph of street segments [a, b, half_width] (road_grid.gd's segs):
## corners where segment ends meet, and the segments between them. is_open(p),
## placement.gd's check, if given, keeps a walk from stepping out to a street on
## the far side of a building.
static func street_graph(segs: Array, is_open := Callable()) -> Dictionary:
	var nodes: Array[Vector2] = []
	var index := {}  # snapped cell -> node indices in it
	var adj: Array = []  # per node: [[other node, metres], ...]
	var ends: Array = []  # per segment: [node at a, node at b]
	for s in segs:
		var ij := [_corner(s[0], nodes, index, adj), _corner(s[1], nodes, index, adj)]
		var l: float = (s[0] as Vector2).distance_to(s[1])
		adj[ij[0]].append([ij[1], l])
		adj[ij[1]].append([ij[0], l])
		ends.append(ij)
	return {"segs": segs, "nodes": nodes, "adj": adj, "ends": ends, "is_open": is_open}

## The segments you can walk down: the map has some street surface with buildings
## standing on it, and a walk can't go through those. A segment is left out when
## two or more points along its middle, BLOCK_STEP apart, are not open ground
## (is_open(p) is placement.gd's check), so one stray post doesn't close a street. Nor can
## you walk along the FDR Drive: a fourth value false in a segment says so (road_grid.gd).
static func walkable_segs(segs: Array, is_open: Callable) -> Array:
	var out := []
	for s in segs:
		if s.size() > 3 and not s[3]:
			continue
		var a: Vector2 = s[0]
		var b: Vector2 = s[1]
		var n := maxi(int(a.distance_to(b) / BLOCK_STEP), 1)
		var blocked := 0
		for k in n + 1:
			if not is_open.call(a.lerp(b, float(k) / n)):
				blocked += 1
		if blocked < 2:
			out.append(s)
	return out

static func _corner(p: Vector2, nodes: Array[Vector2], index: Dictionary, adj: Array) -> int:
	var c := Vector2i((p / SNAP).floor())
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for i in index.get(c + Vector2i(dx, dy), []):
				if nodes[i].distance_to(p) <= SNAP:
					return i
	nodes.append(p)
	adj.append([])
	if not index.has(c):
		index[c] = []
	index[c].append(nodes.size() - 1)
	return nodes.size() - 1

## The nearest segment you can step out to from a point, over open ground if the
## graph has is_open: [segment index, closest point on it], or [-1, p] with no segments.
static func _attach(p: Vector2, graph: Dictionary) -> Array:
	var segs: Array = graph.segs
	var near := []  # [squared distance, segment, closest point]
	for k in segs.size():
		var c := Geometry2D.get_closest_point_to_segment(p, segs[k][0], segs[k][1])
		near.append([c.distance_squared_to(p), k, c])
	if near.is_empty():
		return [-1, p]
	near.sort_custom(func(a, b): return a[0] < b[0])
	var is_open: Callable = graph.get("is_open", Callable())
	if is_open.is_valid():
		for cand in near.slice(0, 8):
			var c: Vector2 = cand[2]
			var n := ceili(p.distance_to(c) / 2.0)
			var clear := true
			for k in range(1, n + 1):
				if not is_open.call(p.lerp(c, float(k) / n)):
					clear = false
					break
			if clear:
				return [cand[1], c]
	return [near[0][1], near[0][2]]

## Metres on foot from one point to another along the streets of graph (from
## street_graph()), never less than the straight line. With no graph, or no way
## through it, the straight line.
static func walk_length(from: Vector2, to: Vector2, graph: Dictionary) -> float:
	var straight := from.distance_to(to)
	if graph.is_empty() or graph.segs.is_empty():
		return straight
	var a := _attach(from, graph)
	var b := _attach(to, graph)
	var ka: int = a[0]
	var kb: int = b[0]
	var ca: Vector2 = a[1]
	var cb: Vector2 = b[1]
	var off := from.distance_to(ca) + to.distance_to(cb)  # out to the street and back in
	if ka == kb:
		return maxf(straight, off + ca.distance_to(cb))
	# Dijkstra from both ends of the start segment, with a small binary heap.
	var nodes: Array[Vector2] = graph.nodes
	var dist := PackedFloat64Array()  # float64, like the heap keys, so a settled node compares equal
	dist.resize(nodes.size())
	dist.fill(INF)
	var heap: Array = []
	for n in graph.ends[ka]:
		var d0 := ca.distance_to(nodes[n])
		if d0 < dist[n]:
			dist[n] = d0
			_push(heap, [d0, n])
	var goal: Array = graph.ends[kb]
	while not heap.is_empty():
		var top: Array = _pop(heap)
		var n: int = top[1]
		if top[0] > dist[n]:
			continue
		if n == goal[0] and dist[goal[1]] <= top[0] or n == goal[1] and dist[goal[0]] <= top[0]:
			break  # both ends of the goal segment are settled
		for e in graph.adj[n]:
			var nd: float = top[0] + e[1]
			if nd < dist[e[0]]:
				dist[e[0]] = nd
				_push(heap, [nd, e[0]])
	var along := minf(dist[goal[0]] + nodes[goal[0]].distance_to(cb), dist[goal[1]] + nodes[goal[1]].distance_to(cb))
	if along == INF:
		return straight
	return maxf(straight, off + along)

static func _push(heap: Array, item: Array) -> void:
	heap.append(item)
	var i := heap.size() - 1
	while i > 0:
		var up := (i - 1) / 2
		if heap[up][0] <= heap[i][0]:
			break
		var t = heap[up]
		heap[up] = heap[i]
		heap[i] = t
		i = up

static func _pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var i := 0
	while true:
		var l := i * 2 + 1
		var r := l + 1
		var m := i
		if l < heap.size() and heap[l][0] < heap[m][0]:
			m = l
		if r < heap.size() and heap[r][0] < heap[m][0]:
			m = r
		if m == i:
			break
		var t = heap[m]
		heap[m] = heap[i]
		heap[i] = t
		i = m
	return top

## Spots on open sidewalk at the building line, with room to stand. Also keeps the
## street network from places, for walk_length().
static func drop_spots(places, samples: Array) -> Array:
	if places.get("roads") != null:
		streets = street_graph(walkable_segs(places.roads.segs, places.is_open), places.is_open)
	var out := []
	for s in samples:
		for side in [1.0, -1.0]:
			var r = places.curb_spot(s, side, 0.8)
			if r != null and places.clearance(r[0], 1.2) >= 3:
				out.append(r[0])
	return out

## Lenny and his hand truck of parcels.
func _build_look() -> void:
	super._build_look()
	var before := get_child_count()
	Things.put(self, "truck", Vector3(0.95, 0, -0.25))
	solid.block(Vector3(0.95, 0, 0.0), Vector3(0.62, 1.4, 0.7))
	Things.box(self, Vector3(0.95, 0.03, 0.03), 1.4)
	Things.box(self, Vector3(0.94, 0.365, 0.02), 1.15, 4.0)
	Things.box(self, Vector3(0.96, 0.64, 0.0), 0.85, -5.0)
	_stuff = get_children().slice(before).filter(func(n): return n != solid)

func knock_parts() -> Dictionary:
	var out := super()
	for i in _stuff.size():
		out.things.append(["truck", _stuff[i], 1] if i == 0 else ["parcel", _stuff[i], -1])
	return out
