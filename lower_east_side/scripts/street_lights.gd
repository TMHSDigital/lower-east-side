extends Node3D
## Street lamps along the sidewalks of the main streets. Their heads glow at night
## and are off by day, fading with day_night.gd's darkness. The light
## each throws on the street and the houses is in the map of world/street_glow.gd.
## The lamps are drawn in batches: all the heads in one, since they show across the city, and the posts in blocks of 3 by 3 tiles (world/tiles.gd), which go
## when the whole block is far. Only the few lamps nearest the player get a real OmniLight3D,
## so a street of them stays cheap.
## A real light stays on its lamp while that lamp is still among the nearest; when
## it isn't, the light fades out before it moves, and fades in at its new lamp.

const Knocks := preload("res://scripts/world/knocks.gd")
const Tiles := preload("res://scripts/world/tiles.gd")
const BLOCK := 3  # tiles along each side of a block of posts
const CURB := 0.5  # metres outside the roadway edge
const HEIGHT := 5.6  # top of the post
const ARM := 1.4  # how far the head reaches out over the street
const MIN_GAP := 12.0  # no two lamps closer than this
const AVOID := 3.5  # and none this close to a sign post, a business or a parked car
const REAL_LIGHTS := 5  # lamps nearest the player that light the scene for real
const LIGHT_RANGE := 14.0
const LIGHT_ENERGY := 2.2
const HEAD_GLOW := 5.0  # emission strength of a lit head at full night
const WARM := Color(1.0, 0.58, 0.2)  # sodium
const POOL := 14.0  # meters: how far its light reaches in the map of world/street_glow.gd
const POOL_LIGHT := 0.95
const SETTLE := 0.12  # seconds a bent lamp has to be still before its light goes after it
const FADE := 0.4  # seconds for a real light to fade out, or in at a new lamp

## How lit the lamps are, 0 by day to 1 at night. day_night.gd sets it through glow().
static var lit := 0.0
static var _head_mat: StandardMaterial3D

var player: Node3D
var heads: Array[Vector3] = []  # where each lamp's light hangs
var looked_at := 0  # how many lamps nearest() has gone through, for the tests
var _heads_by_tile := {}  # tile -> [Vector3], the same heads by the tile they hang in
var spots: Array = []  # what build() was given: [{p, to_road}]
var pools: RefCounted  # the map the lamps' light is in (world/street_glow.gd), once there is one
var _bent := {}  # lamp -> [where its light hangs now, seconds]: a car just moved it
var _lights: Array[OmniLight3D] = []
var _at: Array = []  # per real light: the lamp head (Vector3) it hangs at, or null
var _fade: Array[float] = []  # per real light: 0 (out) to 1 (full)
var _wanted: Array[Vector3] = []  # the lamps that should have a real light now
var by_tile := {}  # tile -> the MultiMeshInstance3D its lamps' posts are in, with the rest of the block's
var _near := {}  # that batch -> {tile of the block that isn't far: true}
var _posts: Node3D  # holds the blocks of posts
var _heads: Node3D  # and this one batch
var _retarget := 0.0

## Sets how lit every lamp is, from 0 (day, off) to 1 (night).
static func glow(d: float) -> void:
	lit = d
	_materials()
	_head_mat.emission_energy_multiplier = HEAD_GLOW * d

static func _materials() -> void:
	if _head_mat:
		return
	_head_mat = StandardMaterial3D.new()
	_head_mat.albedo_color = Color(0.55, 0.55, 0.52)
	_head_mat.emission_enabled = true
	_head_mat.emission = WARM
	_head_mat.emission_energy_multiplier = 0.0

## A soft white-to-black round glow, for additive pools of light.
static func radial_glow(centre: Vector2, edge: Vector2) -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color.WHITE)
	g.set_color(1, Color.BLACK)
	g.add_point(0.45, Color(0.4, 0.4, 0.4))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = centre
	t.fill_to = edge
	t.width = 64
	t.height = 64
	return t

## Lamp spots along the street samples: at the curb, alternating sides, never on a
## road (so not in a crossing), never in a building, and spaced apart. is_open(p)
## and on_road(p, margin) are placement.gd's checks. Returns [{p, to_road}].
static func lamp_spots(samples: Array, is_open: Callable, on_road: Callable, avoid: Array) -> Array:
	var out := []
	# Lamps placed so far and the points to avoid, in grids of MIN_GAP metres, so each
	# spot is checked against its neighborhood instead of every lamp (#90).
	var placed := {}
	var avoid_grid := {}
	for q: Vector2 in avoid:
		var k := Vector2i(floori(q.x / MIN_GAP), floori(q.y / MIN_GAP))
		if not avoid_grid.has(k):
			avoid_grid[k] = []
		avoid_grid[k].append(q)
	for i in samples.size():
		var s: Dictionary = samples[i]
		var side := 1.0 if int(s.get("i", i)) % 2 == 0 else -1.0  # city_builder.gd numbers its samples
		for sd in [side, -side]:
			var perp: Vector2 = Vector2(-s.dir.y, s.dir.x) * sd
			var p: Vector2 = s.p + perp * (s.w * 0.5 + CURB)
			if on_road.call(p, 0.2) or not is_open.call(p):
				continue
			var clear := true
			var c := Vector2i(floori(p.x / MIN_GAP), floori(p.y / MIN_GAP))
			for dx in [-1, 0, 1]:
				for dy in [-1, 0, 1]:
					var k := c + Vector2i(dx, dy)
					for q: Vector2 in placed.get(k, []):
						if q.distance_to(p) < MIN_GAP:
							clear = false
					for q: Vector2 in avoid_grid.get(k, []):
						if q.distance_to(p) < AVOID:
							clear = false
			if clear:
				out.append({"p": p, "to_road": -perp})
				if not placed.has(c):
					placed[c] = []
				placed[c].append(p)
				break
	return out

## Spots along the riverside walk's clear stretches (city_builder.gd's promenade), about 32 m
## apart, just inside the railing with the arm over the walk.
static func promenade_spots(lines: Array) -> Array:
	var out := []
	for line in lines:
		for i in range(4, line.size() - 1, 8):
			var to_river: Vector2 = (line[i + 1] - line[i]).normalized().orthogonal()
			out.append({"p": line[i] + to_river * 2.5, "to_road": -to_river})
	return out

## Adds the lamps at these spots (from lamp_spots) to the scene.
func build(at: Array) -> void:
	spots = at
	_materials()
	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color(0.12, 0.13, 0.13)
	post_mat.metallic = 0.4
	post_mat.roughness = 0.5
	var pole := CylinderMesh.new()
	pole.top_radius = 0.07
	pole.bottom_radius = 0.1
	pole.height = HEIGHT
	pole.radial_segments = 8
	pole.rings = 1
	var arm := BoxMesh.new()
	arm.size = Vector3(0.08, 0.08, ARM)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(pole, 0, Transform3D(Basis(), Vector3(0, HEIGHT * 0.5, 0)))
	st.append_from(arm, 0, Transform3D(Basis(), Vector3(0, HEIGHT - 0.1, ARM * 0.5)))
	var post := st.commit()
	post.surface_set_material(0, post_mat)
	var head := BoxMesh.new()
	head.size = Vector3(0.4, 0.14, 0.7)
	head.material = _head_mat
	var all: Array[Transform3D] = []
	var nth := []  # which of its block's posts each one is
	var blocks := {}  # block -> its lamps' transforms
	var tiles := {}  # tile -> its block
	heads.clear()
	_heads_by_tile.clear()
	for s in spots:
		var b := Basis(Vector3.UP, atan2(s.to_road.x, s.to_road.y))
		var x := Transform3D(b, Vector3(s.p.x, 0, s.p.y))
		var tile := Tiles.tile_of(s.p)
		var block := Vector2i((Vector2(tile) / BLOCK).floor())
		if not blocks.has(block):
			blocks[block] = [] as Array[Transform3D]
		nth.append([block, blocks[block].size()])
		blocks[block].append(x)
		tiles[tile] = block
		all.append(x)
		var hang: Vector3 = x * Vector3(0, HEIGHT - 0.25, ARM)
		heads.append(hang)
		var over := Tiles.tile_of(Vector2(hang.x, hang.z))
		if not _heads_by_tile.has(over):
			_heads_by_tile[over] = []
		_heads_by_tile[over].append(hang)
	_posts = _holder("Posts")
	_heads = _holder("Heads")
	var lit_ones := _batch(_heads, head, all, Vector3(0, HEIGHT - 0.12, ARM), false)
	for block in blocks:
		blocks[block] = _batch(_posts, post, blocks[block], Vector3.ZERO, true)
		_near[blocks[block]] = {}
	if Knocks.now:  # a car bends them
		for i in all.size():
			Knocks.now.add("lamp", all[i], AABB(Vector3(-0.1, 0, -0.1), Vector3(0.2, HEIGHT, 0.2)), _draw_at.bind(blocks[nth[i][0]], nth[i][1], lit_ones, i), null, self)
	for tile in tiles:
		by_tile[tile] = blocks[tiles[tile]]
		_near[by_tile[tile]][tile] = true
	for i in REAL_LIGHTS:
		var l := OmniLight3D.new()
		l.light_color = WARM
		l.omni_range = LIGHT_RANGE
		l.omni_attenuation = 1.3
		l.shadow_enabled = false
		l.visible = false
		add_child(l)
		_lights.append(l)
		_at.append(null)
		_fade.append(0.0)
	_update(true)

func _draw_at(at: Transform3D, posts: MultiMeshInstance3D, nth: int, tops: MultiMeshInstance3D, i: int) -> void:
	posts.multimesh.set_instance_transform(nth, at)
	tops.multimesh.set_instance_transform(i, at * Transform3D(Basis(), Vector3(0, HEIGHT - 0.12, ARM)))
	_bent[i] = [at * Vector3(0, HEIGHT - 0.25, ARM), 0.0]

## Takes the light of the lamps that a car bent, or that stand again, to where their heads are now.
func _follow(delta: float) -> void:
	for i in _bent.keys():
		_bent[i][1] += delta
		if _bent[i][1] < SETTLE:
			continue
		var to: Vector3 = _bent[i][0]
		var from := heads[i]
		_bent.erase(i)
		if to.is_equal_approx(from):
			continue
		heads[i] = to
		_heads_by_tile[Tiles.tile_of(Vector2(from.x, from.z))].erase(from)
		_heads_by_tile.get_or_add(Tiles.tile_of(Vector2(to.x, to.z)), []).append(to)
		for k in _at.size():
			if _at[k] == from:
				_at[k] = to
		var w := _wanted.find(from)
		if w >= 0:
			_wanted[w] = to
		if pools:
			pools.move(Vector2(from.x, from.z), Vector2(to.x, to.z), POOL, WARM, POOL_LIGHT)

func _holder(what: String) -> Node3D:
	var n := Node3D.new()
	n.name = what
	add_child(n)
	return n

## Tells a tile's lamps whether they are far off, where the posts are under a pixel wide.
func set_far(tile: Vector2i, far: bool) -> void:
	if not by_tile.has(tile):
		return
	var block: MultiMeshInstance3D = by_tile[tile]
	if far:
		_near[block].erase(tile)
	else:
		_near[block][tile] = true
	block.visible = not _near[block].is_empty()

func _batch(holder: Node3D, mesh: Mesh, xforms: Array[Transform3D], offset: Vector3, shadow: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i] * Transform3D(Basis(), offset))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(mi)
	return mi

## The lamps nearest a point, nearest first, at most count of them. Takes the tiles round it
## ring by ring, only as far as a nearer lamp could still be: the city has thousands, and
## sorting them all took a long frame four times a second.
func nearest(to: Vector3, count: int) -> Array[Vector3]:
	var nearer := func(a, b): return a.distance_squared_to(to) < b.distance_squared_to(to)
	var xz := Vector2(to.x, to.z)
	var c := Tiles.tile_of(xz)
	var in_tile := xz - Vector2(c) * Tiles.SIZE
	var edge := minf(minf(in_tile.x, in_tile.y), minf(Tiles.SIZE - in_tile.x, Tiles.SIZE - in_tile.y))
	var by := []
	var ring := 0
	while by.size() < heads.size():
		for x in range(c.x - ring, c.x + ring + 1):
			# The whole column at the ring's two sides, else just its two ends.
			for y in range(c.y - ring, c.y + ring + 1, 1 if absi(x - c.x) == ring else ring * 2):
				by.append_array(_heads_by_tile.get(Vector2i(x, y), []))
		if by.size() >= count:
			by.sort_custom(nearer)
			# Every lamp not taken yet is further than the edge of the rings so far.
			if by[count - 1].distance_to(to) <= edge + ring * Tiles.SIZE:
				break
		ring += 1
	looked_at += by.size()
	by.sort_custom(nearer)
	var out: Array[Vector3] = []
	out.assign(by.slice(0, count))
	return out

## Whether the lamps are burning (they are only at night).
func burning() -> bool:
	return lit > 0.01

## How many of the few real lights are on right now.
func lit_count() -> int:
	return _lights.filter(func(l): return l.visible).size()

func _ready() -> void:
	process_priority = 1  # after day_night.gd, so the lamps follow it in the same frame

func _process(delta: float) -> void:
	_retarget -= delta
	if not _bent.is_empty():
		_follow(delta)
	_update(false, delta)

## Which lamp each real light should hang at, given where each is now (at, a lamp
## or null), how lit each is (fades, 0 to 1) and the lamps that should be lit
## (wanted). A light already at a wanted lamp stays. A light at a lamp no longer
## wanted stays while it fades out. A free or faded-out light takes a wanted lamp
## no other light holds, nearest first, or is left free (null).
static func reassign(at: Array, fades: Array, wanted: Array) -> Array:
	var out := at.duplicate()
	var held := []
	for a in out:
		if a != null and wanted.has(a):
			held.append(a)
	for i in out.size():
		if out[i] != null and (wanted.has(out[i]) or fades[i] > 0.0):
			continue
		out[i] = null
		for w in wanted:
			if not held.has(w):
				out[i] = w
				held.append(w)
				break
	return out

## Picks the lamps nearest the player at most 4 times a
## second unless forced, and moves and fades the real lights toward them.
func _update(force: bool, delta := 0.0) -> void:
	var on := burning()
	if not on:
		_retarget = 0.0  # so the lights find their lamps on the first frame they come back on
		for i in _lights.size():
			_lights[i].visible = false
			_at[i] = null
			_fade[i] = 0.0
		return
	if player and (force or _retarget <= 0.0):
		_retarget = 0.25
		_wanted = nearest(player.global_position, REAL_LIGHTS)
	_at = reassign(_at, _fade, _wanted)
	for i in _lights.size():
		var l := _lights[i]
		if _at[i] == null:
			l.visible = false
			_fade[i] = 0.0
			continue
		l.global_position = _at[i]
		l.visible = true
		_fade[i] = move_toward(_fade[i], 1.0 if _wanted.has(_at[i]) else 0.0, delta / FADE)
		l.light_energy = LIGHT_ENERGY * lit * _fade[i]
