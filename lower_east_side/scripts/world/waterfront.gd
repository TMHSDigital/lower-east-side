extends RefCounted
## The river side of the city: the promenade and its railing, the water and the far shore, the
## three bridges, the raised part of the FDR Drive, the barriers that close them off, and the
## footbridges over the part of it you can drive. Where things go is data
## (catalog/waterfront.gd); this builds them, and answers what the rest of the game asks about
## the river: is a point in the water, where does someone who fell in stand again.
##
## Everything on land is in the tile it stands in (world/tiles.gd), one mesh and one body of
## each kind a tile, with its colliders always on. The water and the far shore are one each.
## The bridges, the viaduct and the footbridges are on a layer of their own (OVERHEAD), so
## that a look straight down at a street under one still finds the street.

const Data := preload("res://scripts/catalog/waterfront.gd")
const Outline := preload("res://scripts/world/outline.gd")
const Tiles := preload("res://scripts/world/tiles.gd")
const StreetTrim := preload("res://scripts/world/street_trim.gd")

const CROSSINGS := Data.CROSSINGS

const WORLD := 1  # what stands on the ground: solid to everyone
const OVERHEAD := 8  # decks overhead: solid to whoever could stand on one, not to looks down at the street
const LOW_WALL := 16  # the FDR's middle wall: solid to the player and driven cars; anyone on foot who chases them climbs it

const WATER_Y := -1.3
const DECK := 1.2  # metres thick
const FENCE := 1.0  # metres a deck's side walls stand up
const SHUT := 2.6  # metres high: a barrier, too high to jump
const RAIL_IN := 0.35  # metres from the shore line to the middle of the railing
const RAIL_HIGH := 1.15
const RAIL_THICK := 0.4
const WALK_IN := 3.8  # and to the middle of the promenade
const WALK_WIDE := 6.0
const BACK_IN := 3.0  # metres from the shore line someone is put back at, at least
const BACK_ALONG := 14  # and how far along the shore a free spot is looked for
const BOLLARD_OUT := 0.9  # metres from the middle of a footbridge to the bollards at its feet
const CLIMB := 2.0  # metres up from which someone counts as up on a footbridge
const RAIL_SEEN := 320.0  # metres to where the railing is too thin to see

const CONCRETE := Color(0.50, 0.49, 0.47)
const GRASS := Color(0.20, 0.60, 0.15)  # by these two the street shader knows grass and boards
const BOARDS := Color(0.75, 0.60, 0.30)
const STONE := Color(0.60, 0.56, 0.50)

## What something is made of goes into its color's alpha, for structure.gdshader.
const OF_STEEL := 0.8
const OF_STONE := 0.6
const OF_CONCRETE := 0.4
const OF_ASPHALT := 0.2
## The faces of a strip: which of them are drawn.
const TOP := 1
const SIDES := 2
const BOTTOM := 4
const ENDS := 8
const ALL := TOP | SIDES | BOTTOM | ENDS

const BAY := 6.0  # meters from one cross beam under a deck to the next, and between a ramp's pilasters
const BAYS_SEEN := 260.0  # meters to where what is under a deck can't be made out

static var _water := PackedVector2Array()
static var _clear := []
static var _foot := PackedVector2Array()
static var _built := {}  # the buildings (street_trim.gd index_of), from the last build()
static var _cars_only = null  # the FDR and its ramps (road_grid.gd), from the last build()

# ---------------------------------------------------------------- what the game asks

## The river, as one shape: from the shore to well past the far side.
static func water_area() -> PackedVector2Array:
	if _water.is_empty():
		_water = PackedVector2Array(Data.SHORE_NORTH) + Outline.SHORE + PackedVector2Array(Data.SHORE_WEST)
		_water.append_array([Vector2(-1700, 3400), Vector2(3200, 3400), Vector2(3200, -1000)])
	return _water

## True if p (map metres) is in the river.
static func is_wet(p: Vector2) -> bool:
	return not Outline.contains(p) and Geometry2D.is_point_in_polygon(p, water_area())

## True if p is on the river's side of the railing or too close to it to stand.
static func past_railing(p: Vector2) -> bool:
	if is_wet(p):
		return true
	var q := nearest_shore(p)
	return q.distance_to(p) < 1.0

## The nearest point to p of the shore line.
static func nearest_shore(p: Vector2) -> Vector2:
	var best := Outline.SHORE[0]
	for i in Outline.SHORE.size() - 1:
		var q := Geometry2D.get_closest_point_to_segment(p, Outline.SHORE[i], Outline.SHORE[i + 1])
		if q.distance_squared_to(p) < best.distance_squared_to(p):
			best = q
	return best

## Where someone who got into the water at p stands again: the nearest spot behind the railing
## that is open (`places`, placement.gd) and that `fits` them: (spot, the way along the shore)
## -> bool, for what else could be standing there. Should nothing near fit, the nearest open
## spot does: getting out of the water always works. With no `places`, by the shore line alone.
static func dry_spot(p: Vector2, places = null, fits := Callable()) -> Vector2:
	var at := nearest_shore(p)
	var spots := []
	for i in Outline.SHORE.size() - 1:
		var a := Outline.SHORE[i]
		var b := Outline.SHORE[i + 1]
		if Geometry2D.get_closest_point_to_segment(at, a, b).distance_to(at) > BACK_ALONG:
			continue
		var along := (b - a).normalized()
		var mid := along.dot(at - a)
		for step in range(-BACK_ALONG, BACK_ALONG + 1):
			var on := mid + step
			if on < 0.0 or on > a.distance_to(b):
				continue
			for back in [BACK_IN, BACK_IN + 2.0, BACK_IN + 4.0, BACK_IN + 7.0, BACK_IN + 10.0]:
				var q: Vector2 = a + along * on - Vector2(along.y, -along.x) * back
				spots.append([q.distance_squared_to(at), q, along])
	spots.sort_custom(func(x, y): return x[0] < y[0])
	var open := Vector2.INF
	for s in spots:
		var q: Vector2 = s[1]
		if not Outline.contains(q, -1.6) or nearest_shore(q).distance_to(q) < BACK_IN - 0.5 or (_cars_only != null and _cars_only.on_road(q, 0.4)):
			continue
		if (not _built.is_empty() and StreetTrim.inside(q, _built)) or (places != null and not places.is_open(q, true)):
			continue
		if open == Vector2.INF:
			open = q
		if not fits.is_valid() or fits.call(q, s[2]):
			return q
	return open if open != Vector2.INF else Outline.nearest_inside(p)

## The river and the promenade's boards, and `by` metres more inland: no street or path of the
## map goes in there. (It has the riverside walk as a path of its own; the boards are that.)
static func river_side(by: float) -> PackedVector2Array:
	var out := PackedVector2Array(Data.SHORE_NORTH) + _inside_line(WALK_IN + WALK_WIDE * 0.5 + by) + PackedVector2Array(Data.SHORE_WEST)
	out.append_array([Vector2(-1700, 3400), Vector2(3200, 3400), Vector2(3200, -1000)])
	return out

## The ground the bridges, the viaduct and the water take, for whatever else is to be built.
static func kept_clear() -> Array:
	if _clear.is_empty():
		_clear.append(water_area())
		for b in Data.BRIDGES + [Data.VIADUCT]:
			_clear.append(_ribbon(b.line, 0.0, INF, b.width * 0.5 + 2.0))
	return _clear

## Where the viaduct comes down to the ground. No road is laid under it.
static func viaduct_foot() -> PackedVector2Array:
	if _foot.is_empty():
		_foot = _ribbon(Data.VIADUCT.line, Data.VIADUCT.ramp[0] - 2.0, 175.0, 14.0)
	return _foot

## Where to head for next, for someone on foot at `from` chasing someone at `to`: `to` itself,
## unless they are up on a footbridge. Then the nearer end of it, and on along it.
static func way_to(from: Vector3, to: Vector3) -> Vector3:
	if to.y < CLIMB and from.y < CLIMB:
		return to
	var a := Vector2(from.x, from.z)
	var b := Vector2(to.x, to.z)
	for line: Array in Data.FOOTBRIDGES:
		var on_a := from.y > 0.3 and _off_line(a, line) < Data.FOOTBRIDGE_WIDTH
		var on_b := to.y >= CLIMB and _off_line(b, line) < Data.FOOTBRIDGE_WIDTH
		if on_a and (on_b or from.y >= CLIMB):
			# Up on it: along it to the other, or down the nearer end to them.
			if on_b:
				return to
			var end: Vector2 = line[0] if line[0].distance_to(b) < line[3].distance_to(b) else line[3]
			return Vector3(end.x, 0.0, end.y)
		if on_b:
			var foot: Vector2 = line[0] if line[0].distance_to(a) < line[3].distance_to(a) else line[3]
			var top: Vector2 = line[1] if foot == line[0] else line[2]
			# At the foot, or past it and in the way through between the bollards: on up.
			var started: bool = Geometry2D.get_closest_point_to_segment(a, foot, top).distance_to(a) < 0.5
			return Vector3(top.x, Data.FOOTBRIDGE_TOP, top.y) if started or on_a else Vector3(foot.x, 0.0, foot.y)
	return to

static func _off_line(p: Vector2, line: Array) -> float:
	var best := INF
	for i in line.size() - 1:
		best = minf(best, Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1]).distance_to(p))
	return best

## Clear stretches of the promenade's middle, as lines to walk along.
static func _promenade(builder) -> Array:
	var out := []
	var run := PackedVector2Array()
	var line := _inside_line(WALK_IN)
	for i in line.size() - 1:
		var n := maxi(1, int(line[i].distance_to(line[i + 1]) / 4.0))
		for k in n:
			var p := line[i].lerp(line[i + 1], float(k) / n)
			var side := (line[i + 1] - line[i]).normalized().orthogonal()
			if [p, p + side, p - side].all(func(q): return Outline.contains(q, -1.0) and not builder.in_building(q) and not builder.roads.on_road(q, 0.4)):
				run.append(p)
				continue
			if run.size() >= 6:
				out.append(run)
			run = PackedVector2Array()
	if run.size() >= 6:
		out.append(run)
	return out

## The shore line moved `by` metres inland.
static func _inside_line(by: float) -> PackedVector2Array:
	var n := _sides(Outline.SHORE)
	var out := PackedVector2Array()
	for i in n.size():
		out.append(Outline.SHORE[i] - n[i] * by)
	return out

# ---------------------------------------------------------------- flat ground (city_builder.gd's meshes)

## Lays the grass of the riverside parks and the promenade's boards, with the streets. Before
## the tiles are made; `parks` are the outlines of catalog/waterfront.gd's GREENS.
static func lay_ground(builder, parks: Array) -> void:
	for park in parks:
		for dry in Geometry2D.clip_polygons(park, water_area()):
			for bit in Geometry2D.intersect_polygons(dry, Outline.grown(100.0)):
				var tris := Geometry2D.triangulate_polygon(bit)
				for i in range(0, tris.size(), 3):
					builder.add_flat(PackedVector2Array([bit[tris[i]], bit[tris[i + 1]], bit[tris[i + 2]]]), 0.03, GRASS)
	var near := _inside_line(WALK_IN - WALK_WIDE * 0.5)
	var far := _inside_line(WALK_IN + WALK_WIDE * 0.5)
	for i in near.size() - 1:
		var quad := PackedVector2Array([near[i], near[i + 1], far[i + 1], far[i]])
		if not Geometry2D.triangulate_polygon(quad).is_empty() and near[i].distance_to(near[i + 1]) > 1.0:
			builder.add_flat(quad, 0.055, BOARDS)

# ---------------------------------------------------------------- building

## What one tile holds of all this, being put together.
class Bits extends RefCounted:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()  # meters along a face, and down from its top
	var sizes := PackedVector2Array()  # how tall it is there, how long all of it (structure.gdshader)
	var measured := false  # whether these two are wanted
	var shapes := {}  # collision layer -> [Shape3D]

	## A flat four-sided face; `out` says which side of it is seen. It starts `from` meters along
	## something `whole` meters long.
	func face(a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3, col: Color, from := 0.0, whole := 0.0) -> void:
		var n := (c - a).cross(b - a).normalized()
		if n == Vector3.ZERO:
			n = (d - a).cross(c - a).normalized()
		var turned := n.dot(out) < 0.0
		var pts := PackedVector3Array([a, c, b, a, d, c] if turned else [a, b, c, a, c, d])
		if turned:
			n = -n
		verts.append_array(pts)
		normals.append_array(PackedVector3Array([n, n, n, n, n, n]))
		colors.append_array(PackedColorArray([col, col, col, col, col, col]))
		if not measured:
			return
		var far := from + a.distance_to(b)
		var left := a.distance_to(d)
		var right := b.distance_to(c)
		var long := maxf(maxf(whole, far), 0.01) * (1.0 if (b - a).dot(Vector3.UP.cross(n)) >= 0.0 else -1.0)
		var ua := Vector2(from, 0)
		var ub := Vector2(far, 0)
		var uc := Vector2(far, right)
		var ud := Vector2(from, left)
		var l := Vector2(left, long)
		var r := Vector2(right, long)
		if turned:
			uvs.append_array(PackedVector2Array([ua, uc, ub, ua, ud, uc]))
			sizes.append_array(PackedVector2Array([l, r, r, l, l, r]))
		else:
			uvs.append_array(PackedVector2Array([ua, ub, uc, ua, uc, ud]))
			sizes.append_array(PackedVector2Array([l, r, r, l, r, l]))

	## An upright box from a to b, `d` to either side.
	func post(a: Vector2, b: Vector2, d: Vector2, from_y: float, to_y: float, col: Color, seen: int) -> void:
		var c: Array[Vector2] = [a + d, b + d, b - d, a - d]
		var out: Array[Vector2] = [d, b - a, -d, a - b]
		for i in 4:
			if seen & (SIDES if i % 2 == 0 else ENDS):
				var p := c[i]
				var q := c[(i + 1) % 4]
				face(Vector3(p.x, to_y, p.y), Vector3(q.x, to_y, q.y), Vector3(q.x, from_y, q.y), Vector3(p.x, from_y, p.y), Vector3(out[i].x, 0, out[i].y), col.darkened(0.12 if i % 2 == 0 else 0.06))
		for y: float in ([to_y] if seen & TOP else []) + ([from_y] if seen & BOTTOM else []):
			face(Vector3(c[0].x, y, c[0].y), Vector3(c[1].x, y, c[1].y), Vector3(c[2].x, y, c[2].y), Vector3(c[3].x, y, c[3].y), Vector3.UP if y == to_y else Vector3.DOWN, col if y == to_y else col.darkened(0.35))

	## A box round `mid`, given by its three half sides.
	func box(mid: Vector3, x: Vector3, y: Vector3, z: Vector3, col: Color) -> void:
		for s in [1.0, -1.0]:
			face(mid + z * s - x + y, mid + z * s + x + y, mid + z * s + x - y, mid + z * s - x - y, z * s, col)
			face(mid + x * s - z + y, mid + x * s + z + y, mid + x * s + z - y, mid + x * s - z - y, x * s, col)
			face(mid + y * s - x + z, mid + y * s + x + z, mid + y * s + x - z, mid + y * s - x - z, y * s, col)

	func mesh(mat: Material) -> ArrayMesh:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = verts
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_COLOR] = colors
		if measured:
			a[Mesh.ARRAY_TEX_UV] = uvs
			a[Mesh.ARRAY_TEX_UV2] = sizes
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		m.surface_set_material(0, mat)
		return m

## Builds all of it into the finished city of `builder` (city_builder.gd): what stands on land
## into its tiles, the water and the far shore straight into `city`.
static func build(builder, city: Node3D) -> void:
	var t0 := Time.get_ticks_msec()
	var solid := {}  # tile -> Bits
	var bays := {}  # tile -> {bridge -> [Transform3D]}
	var rail := {}
	for b in Data.BRIDGES:
		_deck(builder, solid, b, bays)
		_towers(solid, b)
	_deck(builder, solid, Data.VIADUCT, bays)
	for line: Array in Data.FOOTBRIDGES:
		_footbridge(solid, line)
	_wall_across(solid, Data.NORTH_END[0], Data.NORTH_END[1])
	_strip(solid, _flat(Data.MEDIAN, 0.85, 30.0), 0.22, 0.85, made(CONCRETE, OF_CONCRETE), LOW_WALL)
	_sea_wall(solid)
	_railing(rail)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.85
	var made_of := ShaderMaterial.new()
	made_of.shader = load("res://shaders/structure.gdshader")
	made_of.set_shader_parameter("grain_tex", load("res://assets/tex/concrete_color.jpg"))
	made_of.set_shader_parameter("graffiti_tex", load("res://assets/tex/graffiti.webp"))
	builder.street_materials.append(made_of)  # weather.gd tells it about the rain, main.gd of the lamps
	for tile in solid:
		_put(builder.tile_node(tile), solid[tile], made_of, "Structures")
	_put_bays(builder, bays, made_of)
	for tile in rail:
		var mi := _put(builder.tile_node(tile), rail[tile], mat, "Railing")
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = RAIL_SEEN
		mi.visibility_range_end_margin = 20.0
	_add_water(builder, city)
	_add_far_shore(builder, city)
	_cars_only = builder.no_foot
	_built = builder._walls
	var stretches := _promenade(builder)
	for line in stretches:
		builder.foot_paths.append({"pts": line, "w": 0.0, "oneway": false, "fast": false, "foot": true})
	builder.promenade = stretches
	print("WATERFRONT tiles=%d promenade=%d ms=%d" % [solid.size(), stretches.size(), Time.get_ticks_msec() - t0])

static func _put(node: Node3D, bits: Bits, mat: Material, called: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = called
	mi.mesh = bits.mesh(mat)
	node.add_child(mi)
	for layer in bits.shapes:
		var body := StaticBody3D.new()
		body.name = "%sBody%d" % [called, layer]
		body.collision_layer = layer
		body.collision_mask = 0
		for shape in bits.shapes[layer]:
			var cs := CollisionShape3D.new()
			cs.shape = shape
			body.add_child(cs)
		node.add_child(body)
	return mi

static func _bits(all: Dictionary, at: Vector3) -> Bits:
	var tile := Tiles.tile_of(Vector2(at.x, at.z))
	if not all.has(tile):
		all[tile] = Bits.new()
		all[tile].measured = true
	return all[tile]

static func made(col: Color, of: float) -> Color:
	return Color(col, of)

## For each point of a line, which way is out to its side (to the right along it on the map, so
## out over the water along SHORE), as long as it takes for the sides to meet at the bends.
static func _sides(line) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var n: int = line.size()
	for i in n:
		var a: Vector2 = (line[i] - line[maxi(i - 1, 0)]).normalized()
		var b: Vector2 = (line[mini(i + 1, n - 1)] - line[i]).normalized()
		if a == Vector2.ZERO:
			a = b
		if b == Vector2.ZERO:
			b = a
		var na := Vector2(a.y, -a.x)
		var mid := (na + Vector2(b.y, -b.x)).normalized()
		out.append(mid / maxf(mid.dot(na), 0.4))
	return out

## A band round a line, `half` metres either side, from `from` to `to` metres along it.
static func _ribbon(line: Array, from: float, to: float, half: float) -> PackedVector2Array:
	var length := StreetTrim.length_of(PackedVector2Array(line))
	var mid := PackedVector2Array()
	for at in _marks(line, [], maxf(from, 0.0), minf(to, length), INF):
		mid.append(_point(line, at))
	var n := _sides(mid)
	var out := PackedVector2Array()
	for i in mid.size():
		out.append(mid[i] + n[i] * half)
	for i in range(mid.size() - 1, -1, -1):
		out.append(mid[i] - n[i] * half)
	return out

static func _point(line: Array, at: float) -> Vector2:
	for i in line.size() - 1:
		var l: float = line[i].distance_to(line[i + 1])
		if at <= l or i == line.size() - 2:
			return line[i] + (line[i + 1] - line[i]).normalized() * at
		at -= l
	return line[0]

## Metres along `line` to p.
static func _along(line: Array, p: Vector2) -> float:
	var best := 0.0
	var best_d := INF
	var at := 0.0
	for i in line.size() - 1:
		var q := Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])
		if q.distance_to(p) < best_d:
			best_d = q.distance_to(p)
			best = at + line[i].distance_to(q)
		at += line[i].distance_to(line[i + 1])
	return best

## The places along a line, in metres, where a shape over it needs a joint: its bends, the
## knots of its profile, and at least every `step`.
static func _marks(line: Array, profile: Array, from: float, to: float, step: float) -> Array:
	var knots := [from, to]
	var at := 0.0
	for i in line.size():
		knots.append(at)
		if i < line.size() - 1:
			at += line[i].distance_to(line[i + 1])
	for k in profile:
		knots.append(k[0])
	knots = knots.filter(func(k): return k >= from and k <= to)
	knots.sort()
	var out := [knots[0]]
	for k in knots.slice(1):
		var last: float = out[-1]
		if k - last < 0.5:
			continue
		var n := maxi(1, ceili((k - last) / step)) if step != INF else 1
		for j in n:
			out.append(lerpf(last, k, float(j + 1) / n))
	return out

static func height_at(profile: Array, at: float) -> float:
	for i in profile.size() - 1:
		if at <= profile[i + 1][0]:
			return lerpf(profile[i][1], profile[i + 1][1], clampf(inverse_lerp(profile[i][0], profile[i + 1][0], at), 0.0, 1.0))
	return profile[-1][1]

## A line at one height, with a joint at least every `step` metres.
static func _flat(line, y: float, step: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for at in _marks(Array(line), [], 0.0, StreetTrim.length_of(PackedVector2Array(line)), step):
		var p := _point(Array(line), at)
		out.append(Vector3(p.x, y, p.y))
	return out

## `line` moved `by` metres to its right.
static func _beside(line: Array[Vector3], by: float) -> Array[Vector3]:
	var n := _sides(line.map(func(p): return Vector2(p.x, p.z)))
	var out: Array[Vector3] = []
	for i in line.size():
		out.append(line[i] + Vector3(n[i].x, 0, n[i].y) * by)
	return out

## A solid strip whose top runs along `line`, `half` metres either side and `thick` deep (down
## to the ground with 0). `layer` 0 is only for looks, and `seen` 0 only solid.
static func _strip(all: Dictionary, line: Array[Vector3], half: float, thick: float, col: Color, layer: int, seen := ALL) -> void:
	var n := _sides(line.map(func(p): return Vector2(p.x, p.z)))
	var whole := 0.0
	for i in line.size() - 1:
		whole += line[i].distance_to(line[i + 1])
	var at := 0.0
	for i in line.size() - 1:
		var bits := _bits(all, (line[i] + line[i + 1]) * 0.5)
		var s0 := Vector3(n[i].x, 0, n[i].y) * half
		var s1 := Vector3(n[i + 1].x, 0, n[i + 1].y) * half
		var a := line[i]
		var b := line[i + 1]
		var a0 := Vector3(a.x, a.y - thick if thick > 0.0 else 0.0, a.z)
		var b0 := Vector3(b.x, b.y - thick if thick > 0.0 else 0.0, b.z)
		if seen & TOP:
			bits.face(a + s0, b + s1, b - s1, a - s0, Vector3.UP, col, at, whole)
		if seen & SIDES:
			bits.face(a + s0, b + s1, b0 + s1, a0 + s0, s0, col.darkened(0.12), at, whole)
			bits.face(a - s0, b - s1, b0 - s1, a0 - s0, -s0, col.darkened(0.12), at, whole)
		if thick > 0.0 and seen & BOTTOM:
			bits.face(a0 + s0, b0 + s1, b0 - s1, a0 - s0, Vector3.DOWN, col.darkened(0.35), at, whole)
		at += a.distance_to(b)
		if i == 0 and seen & ENDS:
			bits.face(a + s0, a - s0, a0 - s0, a0 + s0, a - b, col.darkened(0.06))
		if i == line.size() - 2 and seen & ENDS:
			bits.face(b + s1, b - s1, b0 - s1, b0 + s1, b - a, col.darkened(0.06))
		if layer != 0:
			var shape := ConvexPolygonShape3D.new()
			shape.points = PackedVector3Array([a + s0, a - s0, b + s1, b - s1, a0 + s0, a0 - s0, b0 + s1, b0 - s1])
			if not bits.shapes.has(layer):
				bits.shapes[layer] = []
			bits.shapes[layer].append(shape)

## An upright box between two points of the ground, `half` metres thick either side.
static func _block(all: Dictionary, a: Vector2, b: Vector2, half: float, from_y: float, to_y: float, col: Color, layer: int, seen := ALL) -> void:
	if layer == 0:
		var d := (b - a).normalized().orthogonal() * half
		_bits(all, Vector3((a.x + b.x) * 0.5, 0, (a.y + b.y) * 0.5)).post(a, b, d, from_y, to_y, col, seen)
		return
	var line: Array[Vector3] = [Vector3(a.x, to_y, a.y), Vector3(b.x, to_y, b.y)]
	_strip(all, line, half, to_y - from_y, col, layer, seen)

## A beam from a to b, `half` meters thick either side.
static func _beam(all: Dictionary, a: Vector3, b: Vector3, half: float, col: Color) -> void:
	var way := (b - a).normalized()
	var side := way.cross(Vector3.UP if absf(way.y) < 0.95 else Vector3.RIGHT).normalized()
	_bits(all, (a + b) * 0.5).box((a + b) * 0.5, (b - a) * 0.5, side.cross(way) * half, side * half, col)

# ---------------------------------------------------------------- bridges and the viaduct

## A bridge's or the viaduct's road, up its solid ramp and out on its piers, with its side
## walls, and the barrier at its foot.
static func _deck(builder, all: Dictionary, b: Dictionary, bays: Dictionary) -> void:
	var length := StreetTrim.length_of(PackedVector2Array(b.line))
	var from: float = b.ramp[0] if not b.ramp.is_empty() else 0.0
	var stands: float = b.ramp[1] if not b.ramp.is_empty() else 0.0
	var half: float = b.width * 0.5
	var ground: Array[Vector3] = []
	var over: Array[Vector3] = []
	for at in _marks(b.line, b.profile + [[stands, 0.0]], from, length, 24.0):
		var p := _point(b.line, at)
		var top := Vector3(p.x, height_at(b.profile, at), p.y)
		if at <= stands:
			ground.append(top)
		if at >= stands:
			over.append(top)
	var steel := made(steel_of(b), OF_STEEL)
	var road := made(CONCRETE, OF_ASPHALT)
	var rail := made(CONCRETE, OF_CONCRETE) if b.id == "viaduct" else steel
	var sides := [half - 0.2, 0.2 - half]
	if ground.size() > 1:
		# The ramp is masonry: walls up to the parapet, with a coping and a pilaster every so often.
		var stone := made(CONCRETE, OF_CONCRETE) if b.id == "viaduct" else made(STONE, OF_STONE)
		_strip(all, ground, half, 0.0, stone, WORLD, ENDS)
		_strip(all, ground, half - 0.4, 0.0, road, 0, TOP)
		for side in sides:
			var wall := _beside(ground, side)
			for i in wall.size():
				wall[i].y = maxf(wall[i].y + FENCE, SHUT)
			_strip(all, wall, 0.2, 0.0, stone, WORLD)
			var coping: Array[Vector3] = []
			for p in wall:
				coping.append(p + Vector3.UP * 0.1)
			_strip(all, coping, 0.32, 0.34, stone.lightened(0.1), 0)
			_pilasters(all, wall, signf(side), stone)
	_strip(all, over, half, DECK, steel, OVERHEAD, SIDES | ENDS)
	_strip(all, over, half - 0.4, DECK, road, 0, TOP)
	_strip(all, over, half - 0.05, DECK, made(CONCRETE, OF_CONCRETE), 0, BOTTOM)
	for side in sides:
		var wall := _beside(over, side)
		var foot := _beside(over, side)
		for i in wall.size():
			wall[i].y += FENCE
			foot[i].y += 0.04 - DECK
		_strip(all, wall, 0.2, FENCE, rail, 0, TOP | SIDES | ENDS)
		_strip(all, foot, 0.36, 0.09, steel, 0)  # the girder's flange
	_lay_bays(bays, b, stands, length)
	if b.closed >= 0.0:
		var p := _point(b.line, b.closed)
		var out := (_point(b.line, b.closed + 1.0) - p).orthogonal() * half
		_wall_across(all, p - out, p + out)
	_piers(builder, all, b, stands)

## The Brooklyn Bridge is of stone, but not what its road lies on.
static func steel_of(b: Dictionary) -> Color:
	return Color(0.44, 0.40, 0.35) if b.get("stone", false) else b.color

static func _pilasters(all: Dictionary, wall: Array[Vector3], side: float, stone: Color) -> void:
	var line := wall.map(func(p): return Vector2(p.x, p.z))
	var at := BAY
	var length := StreetTrim.length_of(PackedVector2Array(line))
	while at < length - 1.0:
		var p := _point(line, at)
		var way := (_point(line, at + 0.3) - _point(line, at - 0.3)).normalized()
		var i := 0
		while i < wall.size() - 2 and _along(line, line[i + 1]) < at:
			i += 1
		var high := lerpf(wall[i].y, wall[i + 1].y, clampf(line[i].distance_to(p) / line[i].distance_to(line[i + 1]), 0.0, 1.0)) - 0.24
		var out := Vector2(way.y, -way.x) * side * 0.2
		_block(all, p + out - way * 0.38, p + out + way * 0.38, 0.14, 0.0, high, stone, 0, SIDES | ENDS)
		at += BAY

## Where the bays under a deck go, tile by tile.
static func _lay_bays(bays: Dictionary, b: Dictionary, from: float, to: float) -> void:
	var at := from + BAY * 0.5
	while at < to - BAY * 0.5:
		var p := _point(b.line, at)
		var e := _point(b.line, at - BAY * 0.5)
		var f := _point(b.line, at + BAY * 0.5)
		var way := Vector3(f.x - e.x, height_at(b.profile, at + BAY * 0.5) - height_at(b.profile, at - BAY * 0.5), f.y - e.y).normalized()
		var side := Vector3.UP.cross(way).normalized()
		var tile := Tiles.tile_of(p)
		bays.get_or_add(tile, {}).get_or_add(b.id, []).append(Transform3D(Basis(side, way.cross(side), way), Vector3(p.x, height_at(b.profile, at) - DECK, p.y)))
		at += BAY

## What carries the road, one bay of it: a cross beam, the stringers that lie over it from bay
## to bay, and the stiffeners on the girders at its sides. Only for looks.
static func _bay(b: Dictionary) -> Bits:
	var bits := Bits.new()
	bits.measured = true
	var half: float = b.width * 0.5
	var col := made(steel_of(b).darkened(0.1), OF_STEEL)
	bits.box(Vector3(0, -0.24, 0), Vector3(half - 0.3, 0, 0), Vector3(0, 0.24, 0), Vector3(0, 0, 0.03), col)
	bits.box(Vector3(0, -0.5, 0), Vector3(half - 0.3, 0, 0), Vector3(0, 0.025, 0), Vector3(0, 0, 0.2), col)
	var n := roundi((b.width - 2.0) / 3.2)
	for i in n + 1:
		var x := lerpf(1.0 - half, half - 1.0, float(i) / n)
		bits.box(Vector3(x, -0.14, 0), Vector3(0.025, 0, 0), Vector3(0, 0.14, 0), Vector3(0, 0, BAY * 0.5), col)
		bits.box(Vector3(x, -0.29, 0), Vector3(0.13, 0, 0), Vector3(0, 0.02, 0), Vector3(0, 0, BAY * 0.5), col)
	for side in [1.0, -1.0]:
		for z in [-2.0, 0.0, 2.0]:
			bits.box(Vector3(side * (half + 0.07), DECK * 0.5, z), Vector3(0.07, 0, 0), Vector3(0, DECK * 0.5, 0), Vector3(0, 0, 0.03), col)
	return bits

static func _put_bays(builder, bays: Dictionary, mat: Material) -> void:
	var meshes := {}
	for b in Data.BRIDGES + [Data.VIADUCT]:
		meshes[b.id] = _bay(b).mesh(mat)
	for tile in bays:
		for id in bays[tile]:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = meshes[id]
			mm.instance_count = bays[tile][id].size()
			for i in mm.instance_count:
				mm.set_instance_transform(i, bays[tile][id][i])
			var mi := MultiMeshInstance3D.new()
			mi.name = "Bays_" + id
			mi.multimesh = mm
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = BAYS_SEEN
			mi.visibility_range_end_margin = 20.0
			builder.tile_node(tile).add_child(mi)

## Pairs of piers under a deck with a beam across them, stood where they are on no road and in
## no building; a pair with no room for it is left out.
static func _piers(builder, all: Dictionary, b: Dictionary, from: float) -> void:
	var length := StreetTrim.length_of(PackedVector2Array(b.line))
	var half: float = b.width * 0.5
	var step := 24.0 if half < 10.0 else 34.0
	var at := from + 10.0
	while at < length:
		var p := _point(b.line, at)
		var top := height_at(b.profile, at) - DECK
		if is_wet(p) and b.has("towers"):
			break
		var across := (_point(b.line, at + 0.5) - _point(b.line, at - 0.5)).normalized().orthogonal()
		var feet := []
		for side in [1.0, -1.0]:
			for off in [0.7, 0.55, 0.85, 0.4, 1.0, 1.15, 1.3, 0.25]:
				var q: Vector2 = p + across * side * half * off
				if pier_fits(builder, q):
					feet.append(half * off * side)
					break
		at += step
		if feet.size() < 2:
			continue
		for off in feet:
			var q: Vector2 = p + across * off
			var along := across.orthogonal() * 0.8
			if b.id == "viaduct" or b.stone:
				var col := made(STONE, OF_STONE) if b.get("stone", false) else made(CONCRETE, OF_CONCRETE)
				_block(all, q - along, q + along, 0.8, -3.0, top - 0.9, col, WORLD, SIDES | ENDS)
				_block(all, q - along * 1.3, q + along * 1.3, 1.04, top - 1.35, top - 0.9, col, 0)
			else:
				_block(all, q - along, q + along, 0.8, -3.0, top - 0.9, b.color, WORLD, 0)
				_column(all, q, across, 1.1, top - 0.9, made(b.color.darkened(0.1), OF_STEEL))
				# A knee from it to the beam.
				var knee := Vector3(q.x, top - 3.2, q.y) - Vector3(across.x, 0, across.y) * signf(off) * 0.5
				_beam(all, knee, knee + Vector3(-across.x * signf(off), 1.0, -across.y * signf(off)) * 2.3, 0.14, made(b.color.darkened(0.1), OF_STEEL))
		var beam := made(CONCRETE, OF_CONCRETE) if b.id == "viaduct" else made(steel_of(b).darkened(0.1), OF_STEEL)
		_block(all, p + across * (feet[0] + 1.0), p + across * (feet[1] - 1.0), 0.8, top - 0.9, top, beam, OVERHEAD)
		if b.id != "viaduct":
			_block(all, p + across * (feet[0] + 1.0), p + across * (feet[1] - 1.0), 0.95, top - 0.98, top - 0.9, beam, 0)

## A column of plates and rivets on a block of stone, no thicker than what is solid there.
static func _column(all: Dictionary, q: Vector2, across: Vector2, from_y: float, to_y: float, col: Color) -> void:
	var fwd := across.orthogonal()
	_block(all, q - fwd * 0.8, q + fwd * 0.8, 0.8, -3.0, from_y, made(STONE, OF_STONE), 0)
	_block(all, q - fwd * 0.74, q + fwd * 0.74, 0.74, from_y, from_y + 0.08, col, 0)
	for side in [1.0, -1.0]:
		_block(all, q + across * side * 0.55 - fwd * 0.62, q + across * side * 0.55 + fwd * 0.62, 0.06, from_y, to_y, col, 0, SIDES | ENDS)
	_block(all, q - across * 0.5, q + across * 0.5, 0.05, from_y, to_y, col, 0, SIDES)
	_block(all, q - fwd * 0.78, q + fwd * 0.78, 0.78, to_y - 0.12, to_y, col, 0)

static func pier_fits(builder, p: Vector2) -> bool:
	if builder.roads.on_road(p, 1.6):
		return false
	for k in 8:
		if builder.in_building(p + Vector2.RIGHT.rotated(TAU * k / 8.0) * 1.8):
			return false
	return true

## The two towers over the river, and the cables: down to the deck in the middle of the
## bridge, and down to it again on the way to either shore.
static func _towers(all: Dictionary, b: Dictionary) -> void:
	var half: float = b.width * 0.5
	var line: Array = b.line
	var high: float = b.tower_height
	var stand := []
	for t: Vector2 in b.towers:
		var at := _along(line, t)
		stand.append(at)
		var p := _point(line, at)
		var fwd := (_point(line, at + 1.0) - p).normalized()
		var across := fwd.orthogonal()
		var deck := height_at(b.profile, at)
		var legs := [half + 1.5, -half - 1.5]
		if b.stone:
			legs.append(0.0)
		var thick := 4.5 if b.stone else 2.6
		var col := made(STONE if b.stone else b.color, OF_STONE if b.stone else OF_STEEL)
		for off in legs:
			var q: Vector2 = p + across * off
			_block(all, q - fwd * thick, q + fwd * thick, 2.6 if b.stone else 1.8, -4.0, high, col, 0)
		var beams := [[high - 12.0, high + 2.0]] if b.stone else [[high - 4.0, high + 1.0], [deck + (high - deck) * 0.45, deck + (high - deck) * 0.45 + 3.0], [deck - 7.0, deck - 2.0]]
		for beam in beams:
			_block(all, p + across * (half + 3.0), p - across * (half + 3.0), thick * 0.9, beam[0], beam[1], col.darkened(0.05), 0)
		if b.stone:
			for side in [1.0, -1.0]:
				_pointed(all, p + across * side * (half + 1.5) * 0.5, across, fwd * thick * 0.9, (half + 1.5) * 0.5 - 2.6, high - 24.0, high - 12.0, col)
		else:
			# Crossed beams between the legs, over the road.
			var mid := deck + (high - deck) * 0.45
			for part in [[deck + 6.5, mid], [mid + 3.0, high - 4.0]]:
				for side in [1.0, -1.0]:
					var foot: Vector2 = p + across * side * (half - 0.3)
					var head: Vector2 = p - across * side * (half - 0.3)
					_beam(all, Vector3(foot.x, part[0], foot.y), Vector3(head.x, part[1], head.y), 0.6, col)
		_block(all, p - across * (half + 6.0), p + across * (half + 6.0), 8.0, -4.0, 3.0, made(STONE, OF_STONE), 0)
	var length := StreetTrim.length_of(PackedVector2Array(line))
	var reach: float = (stand[1] - stand[0]) * 0.42
	for span in [[stand[0], stand[1], 0.5], [stand[0], maxf(stand[0] - reach, 2.0), 1.0], [stand[1], minf(stand[1] + reach, length - 2.0), 1.0]]:
		for side in [half - 0.6, 0.6 - half]:
			var cable: Array[Vector3] = []
			for k in 17:
				var u := k / 16.0
				var at := lerpf(span[0], span[1], u)
				var p := _point(line, at)
				var out: Vector2 = (_point(line, at + 1.0) - _point(line, at - 1.0)).normalized().orthogonal() * -side
				var low := height_at(b.profile, at) + (3.0 if span[2] == 0.5 else 0.5)
				# Down from the tower's top as a hanging cable goes, flat where it meets the deck.
				var sag := pow(1.0 - minf(u, 1.0 - u) * 2.0, 2.0) if span[2] == 0.5 else pow(1.0 - u, 1.6)
				var top := Vector3(p.x + out.x, lerpf(low, high, sag), p.y + out.y)
				cable.append(top)
				if k % 16 != 0 and top.y - low > 3.0:
					var foot := Vector2(top.x, top.z)
					var along := (_point(line, at + 1.0) - p).normalized() * 0.12
					_block(all, foot - along, foot + along, 0.12, low - 1.0, top.y, b.color.lightened(0.15), 0, SIDES | ENDS)
			_strip(all, cable, 0.35, 0.7, b.color.lightened(0.05), 0)

## The pointed top of a gateway through a stone tower, `half` meters wide either side of `mid`: the
## wall over it, from where the arch springs up to the beam above.
static func _pointed(all: Dictionary, mid: Vector2, across: Vector2, deep: Vector2, half: float, from_y: float, to_y: float, col: Color) -> void:
	var bits := _bits(all, Vector3(mid.x, 0, mid.y))
	var d := Vector3(deep.x, 0, deep.y)
	for side in [1.0, -1.0]:
		var last := Vector3(mid.x + across.x * half * side, from_y, mid.y + across.y * half * side)
		for k in range(1, 9):
			var x := 1.0 - k / 8.0
			# A circle round the far foot of the arch, as pointed arches are drawn.
			var y := sqrt(4.0 - (1.0 + x) * (1.0 + x)) / sqrt(3.0)
			var here := Vector3(mid.x + across.x * half * side * x, lerpf(from_y, to_y - 1.5, y), mid.y + across.y * half * side * x)
			var a := Vector3(last.x, to_y, last.z)
			var b := Vector3(here.x, to_y, here.z)
			for s in [1.0, -1.0]:
				bits.face(a + d * s, b + d * s, here + d * s, last + d * s, d * s, col)
			bits.face(last + d, here + d, here - d, last - d, Vector3.DOWN - Vector3(across.x, 0, across.y) * side, col)
			last = here

## A barrier from a to b: a concrete foot, and striped boards over it.
static func _wall_across(all: Dictionary, a: Vector2, b: Vector2) -> void:
	_block(all, a, b, 0.35, 0.0, 0.95, made(CONCRETE, OF_CONCRETE), 0)
	var n := maxi(2, int(a.distance_to(b) / 1.6))
	for i in n:
		var p := a.lerp(b, float(i) / n)
		var q := a.lerp(b, float(i + 1) / n)
		for row in 2:
			var col := Color(0.85, 0.32, 0.08) if (i + row) % 2 == 0 else Color(0.9, 0.9, 0.88)
			_block(all, p, q, 0.08, 1.15 + row * 0.75, 1.75 + row * 0.75, col, 0)
	for i in 1 + n / 3:
		var p := a.lerp(b, minf(float(i) * 3.0 / n, 1.0))
		var along := (b - a).normalized() * 0.08
		_block(all, p - along, p + along, 0.14, 0.9, SHUT, Color(0.25, 0.25, 0.26), 0)
	# One solid block for the lot.
	var bits := _bits(all, Vector3((a.x + b.x) * 0.5, 0, (a.y + b.y) * 0.5))
	var side := (b - a).normalized().orthogonal() * 0.35
	var shape := ConvexPolygonShape3D.new()
	var pts := PackedVector3Array()
	for p in [a + side, a - side, b + side, b - side]:
		pts.append(Vector3(p.x, 0.0, p.y))
		pts.append(Vector3(p.x, SHUT, p.y))
	shape.points = pts
	if not bits.shapes.has(WORLD):
		bits.shapes[WORLD] = []
	bits.shapes[WORLD].append(shape)

# ---------------------------------------------------------------- footbridges

static func _footbridge(all: Dictionary, line: Array) -> void:
	var half := Data.FOOTBRIDGE_WIDTH * 0.5
	var col := made(Color(0.36, 0.44, 0.40), OF_STEEL)
	var pts: Array[Vector3] = []
	for i in 4:
		pts.append(Vector3(line[i].x, Data.FOOTBRIDGE_TOP if i in [1, 2] else 0.0, line[i].y))
	for k in 3:
		var part: Array[Vector3] = [pts[k], pts[k + 1]]
		var layer := OVERHEAD if k == 1 else WORLD
		_strip(all, part, half, 0.4 if k == 1 else 0.0, made(CONCRETE, OF_CONCRETE), layer)
		for side in [half + 0.06, -half - 0.06]:
			var wall := _beside(part, side)
			for i in 2:
				wall[i].y += 1.15
			_strip(all, wall, 0.06, 1.55 if k == 1 else 1.15, col, layer)
	for foot in [[line[0], line[1]], [line[3], line[2]]]:
		# Two bollards at either foot, with one way through between them: wide enough for
		# people, too narrow for a car.
		var way: Vector2 = (foot[1] - foot[0]).normalized()
		for side in [BOLLARD_OUT, -BOLLARD_OUT]:
			var p: Vector2 = foot[0] + way * 0.3 + way.orthogonal() * side
			var d := way.rotated(PI / 4.0) * 0.1
			_block(all, p - d, p + d, 0.1, 0.0, 1.1, Color(0.85, 0.62, 0.10), WORLD)
	for k in [1, 2]:
		# A pier under either end of the deck, where the ramp already stands.
		var out: Vector2 = (line[2] - line[1]).normalized().orthogonal() * half
		_block(all, line[k] - out, line[k] + out, 0.3, 0.0, Data.FOOTBRIDGE_TOP - 0.4, made(CONCRETE.darkened(0.1), OF_CONCRETE), WORLD)

# ---------------------------------------------------------------- the river's edge

static func _sea_wall(all: Dictionary) -> void:
	var edge := PackedVector2Array(Data.SHORE_NORTH) + Outline.SHORE + PackedVector2Array(Data.SHORE_WEST)
	var line := _flat(edge, 0.0, 60.0)
	var n := _sides(line.map(func(p): return Vector2(p.x, p.z)))
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		_bits(all, (a + b) * 0.5).face(a, b, b + Vector3.DOWN * 3.0, a + Vector3.DOWN * 3.0, Vector3(n[i].x, 0, n[i].y), made(CONCRETE.darkened(0.25), OF_CONCRETE))

static func _railing(all: Dictionary) -> void:
	var col := Color(0.16, 0.19, 0.20)
	var base := _flat(_inside_line(RAIL_IN), 0.18, 24.0)
	_strip(all, base, 0.16, 0.0, CONCRETE, 0)
	for y in [RAIL_HIGH, 0.82, 0.5]:
		var bar: Array[Vector3] = []
		for p in base:
			bar.append(Vector3(p.x, y, p.z))
		_strip(all, bar, 0.045 if y == RAIL_HIGH else 0.02, 0.07 if y == RAIL_HIGH else 0.035, col, 0)
	for i in base.size() - 1:
		var a := Vector2(base[i].x, base[i].z)
		var b := Vector2(base[i + 1].x, base[i + 1].z)
		var along := (b - a).normalized() * 0.04
		var n := maxi(1, roundi(a.distance_to(b) / 2.4))
		for k in n:
			var p := a.lerp(b, float(k) / n)
			_block(all, p - along, p + along, 0.04, 0.1, RAIL_HIGH, col, 0, SIDES | ENDS)
		# What stops you is one plain slab a stretch.
		var bits := _bits(all, (base[i] + base[i + 1]) * 0.5)
		var side := (b - a).normalized().orthogonal() * RAIL_THICK * 0.5
		var pts := PackedVector3Array()
		for p in [a + side, a - side, b + side, b - side]:
			pts.append(Vector3(p.x, -0.5, p.y))
			pts.append(Vector3(p.x, RAIL_HIGH, p.y))
		var shape := ConvexPolygonShape3D.new()
		shape.points = pts
		if not bits.shapes.has(WORLD):
			bits.shapes[WORLD] = []
		bits.shapes[WORLD].append(shape)

static func _add_water(builder, city: Node3D) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/water.gdshader")
	builder.street_materials.append(mat)  # weather.gd tells it about the rain
	var bits := Bits.new()
	var area := water_area()
	var tris := Geometry2D.triangulate_polygon(area)
	for i in range(0, tris.size(), 3):
		var p := []
		for k in 3:
			var q := area[tris[i + k]]
			p.append(Vector3(q.x, WATER_Y, q.y))
		bits.face(p[0], p[1], p[2], p[2], Vector3.UP, Color.WHITE)
	var mi := MeshInstance3D.new()
	mi.name = "Water"
	mi.mesh = bits.mesh(mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	city.add_child(mi)

## Low blocks along the other bank, in the city's own building material, so their windows light
## up at night with the rest.
static func _add_far_shore(builder, city: Node3D) -> void:
	var bits := Bits.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 515
	var line := Data.FAR_SHORE
	var length := StreetTrim.length_of(PackedVector2Array(line))
	var at := 0.0
	while at < length - 60.0:
		var wide := rng.randf_range(28.0, 80.0)
		for row in 2:
			var a := _point(line, at + row * 12.0)
			var b := _point(line, at + wide * 0.9 + row * 12.0)
			var back := (b - a).normalized().orthogonal()
			if back.dot(a - Vector2(300, 600)) < 0.0:
				back = -back
			var near := 14.0 + row * 60.0 + rng.randf_range(0.0, 10.0)
			var deep := rng.randf_range(22.0, 40.0)
			var high := rng.randf_range(9.0, 26.0) + row * rng.randf_range(0.0, 22.0)
			if rng.randf() < 0.08:
				high += rng.randf_range(25.0, 60.0)
			var col: Color = builder.FACADE_COLORS[rng.randi() % builder.FACADE_COLORS.size()]
			_box_up(bits, a + back * near, b + back * near, back * deep, high, col)
		at += wide + rng.randf_range(0.0, 14.0)
	var mi := MeshInstance3D.new()
	mi.name = "FarShore"
	mi.mesh = bits.mesh(builder.facade_material if builder.facade_material != null else StandardMaterial3D.new())
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	city.add_child(mi)
	# The bank it all stands on.
	var bank := Bits.new()
	for i in line.size() - 1:
		var out := (line[i + 1] - line[i]).normalized().orthogonal()
		if out.dot(line[i] - Vector2(300, 600)) < 0.0:
			out = -out
		var a := Vector3(line[i].x, 0.5, line[i].y)
		var b := Vector3(line[i + 1].x, 0.5, line[i + 1].y)
		var o := Vector3(out.x, 0, out.y) * 260.0
		bank.face(a, b, b + o, a + o, Vector3.UP, Color(0.30, 0.33, 0.27))
		bank.face(a, b, b + Vector3.DOWN * 3.0, a + Vector3.DOWN * 3.0, -o, Color(0.32, 0.31, 0.29))
	var ground := StandardMaterial3D.new()
	ground.vertex_color_use_as_albedo = true
	ground.vertex_color_is_srgb = true
	ground.roughness = 1.0
	var bi := MeshInstance3D.new()
	bi.name = "FarBank"
	bi.mesh = bank.mesh(ground)
	bi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	city.add_child(bi)

static func _box_up(bits: Bits, a: Vector2, b: Vector2, deep: Vector2, high: float, col: Color) -> void:
	var c := [a, b, b + deep, a + deep]
	var mid := (a + b + deep) * 0.5
	for i in 4:
		var p: Vector2 = c[i]
		var q: Vector2 = c[(i + 1) % 4]
		var out := (p + q) * 0.5 - mid
		bits.face(Vector3(p.x, 0, p.y), Vector3(q.x, 0, q.y), Vector3(q.x, high, q.y), Vector3(p.x, high, p.y), Vector3(out.x, 0, out.y), col)
	bits.face(Vector3(a.x, high, a.y), Vector3(b.x, high, b.y), Vector3(c[2].x, high, c[2].y), Vector3(c[3].x, high, c[3].y), Vector3.UP, col.darkened(0.35))
