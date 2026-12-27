extends RefCounted
## The city in tiles (scripts/world/tiles.gd, city_builder.gd): every building is in one tile
## whole, streets are cut at the tile edges and nothing is lost or drawn twice, and only looks
## follow the player: the ground, the walls and the money are the same everywhere.

const WIDE := 2.5  # meters: a footpath
const GROUP := "tiles"
const Tiles := preload("res://scripts/world/tiles.gd")
const CityBuilder := preload("res://scripts/city_builder.gd")
const StreetTrim := preload("res://scripts/world/street_trim.gd")
const StreetLights := preload("res://scripts/street_lights.gd")
const Placement := preload("res://scripts/placement.gd")
const Signs := preload("res://scripts/signs.gd")
const Business := preload("res://scripts/business.gd")
const CarTarget := preload("res://scripts/car_target.gd")
const CardTable := preload("res://scripts/card_table.gd")
const HERE := Vector2(-150, 30)  # Delancey St, where the player starts
const ShopFront := preload("res://scripts/world/shop_front.gd")
const THERE := Vector2(700, 1000)  # by the river, about 1.3 km off
const FAR_OFF := Vector2(-1000, 700)  # Chatham Square: 1.7 km from there

static func run(t: SceneTree) -> void:
	_rules(t)
	_borders(t)
	_moved(t)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/les.json"))
	var cb := CityBuilder.new()
	var city := Node3D.new()
	t.root.add_child(city)
	cb.build(data, city)
	_buildings(t, data, cb)
	_streets(t, cb)
	await _live(t, cb, city)
	city.queue_free()
	await t.process_frame
	t._finished.append(GROUP)

static func _rules(t: SceneTree) -> void:
	t._check(Tiles.tile_of(Vector2(-1, 0)) == Vector2i(-1, 0) and Tiles.tile_of(Vector2(160, 0)) == Vector2i(1, 0) and Tiles.tile_of(Vector2(159.9, -160)) == Vector2i(0, -1), "tile edges")
	var D := Tiles.Detail
	var at := Vector2(80, 80)
	var near := 0
	for x in range(-9, 10):
		for y in range(-9, 10):
			near += 1 if Tiles.detail_for(Vector2i(x, y), at, D.FAR) == D.NEAR else 0
	t._check(near == 9 and Tiles.detail_for(Vector2i(-1, 1), at, D.FAR) == D.NEAR, "near is the player's tile and the 8 round it (%d)" % near)
	t._check(Tiles.detail_for(Vector2i(3, 0), at, D.FAR) == D.MID and Tiles.detail_for(Vector2i(4, 0), at, D.FAR) == D.FAR, "then mid up to 480 m, then far")
	# The tile two to the west stops being a neighbour when the player steps over x = 160.
	var west := Vector2i(-1, 0)
	t._check(Tiles.detail_for(west, Vector2(161, 80), D.NEAR) == D.NEAR, "slack at a border")
	t._check(Tiles.detail_for(west, Vector2(161, 80), D.MID) == D.MID, "which keeps a tile near but makes none near")
	t._check(Tiles.detail_for(west, Vector2(181, 80), D.NEAR) == D.MID, "and ends 20 m on")
	var six := Vector2i(6, 0)  # starts at x = 960
	t._check(Tiles.detail_for(six, Vector2(479, 80), D.FAR) == D.FAR and Tiles.detail_for(six, Vector2(481, 80), D.FAR) == D.MID, "mid starts at 480 m")
	t._check(Tiles.detail_for(six, Vector2(465, 80), D.MID) == D.MID and Tiles.detail_for(six, Vector2(459, 80), D.MID) == D.FAR, "and ends at 500 m")

## One street across a corner where four tiles meet, and one along a border.
static func _borders(t: SceneTree) -> void:
	var cb := CityBuilder.new()
	var city := Node3D.new()
	var way := func(pts: Array, id: int) -> Dictionary:
		return {"type": "way", "id": id, "tags": {"highway": "footway"}, "geometry": pts.map(func(p):
			# Not to_lat_lon(): a Vector2 holds degrees to about half a metre.
			return {"lat": cb.ORIGIN.lat - p.y / cb.M_PER_LAT, "lon": cb.ORIGIN.lon + p.x / cb._m_per_lon})}
	cb.build({"elements": [way.call([Vector2(100, 90), Vector2(220, 230)], 1), way.call([Vector2(20, 160), Vector2(140, 160)], 2)]}, city)
	var out := []
	var dashes := []  # places where the paint doesn't run on
	var area := 0.0
	for tile in cb.tiles:
		var roads := cb.tiles[tile].get_node_or_null("Roads") as MeshInstance3D
		if roads == null:
			continue
		var a := roads.mesh.surface_get_arrays(0)
		var box := Rect2(Vector2(tile) * Tiles.SIZE, Vector2.ONE * Tiles.SIZE).grow(0.001)
		var along := (Vector2(220, 230) - Vector2(100, 90)).normalized()
		for i in a[Mesh.ARRAY_VERTEX].size():
			var p := Vector2(a[Mesh.ARRAY_VERTEX][i].x, a[Mesh.ARRAY_VERTEX][i].z)
			if not box.has_point(p):
				out.append(p)
			var want: float = (p - Vector2(100, 90)).dot(along)
			if absf(p.y - 160.0) > WIDE * 0.5 + 0.01 and absf(a[Mesh.ARRAY_TEX_UV][i].x - want) > 0.02:
				dashes.append(p)
		area += _road_area(a)
	t._check(cb.tiles.size() >= 4 and out.is_empty(), "each tile's paths end at its edges (%s)" % [out.slice(0, 3)])
	t._check(dashes.is_empty(), "the pattern on them runs on across them (%s)" % [dashes.slice(0, 3)])
	var full := (Vector2(100, 90).distance_to(Vector2(220, 230)) + 120.0) * WIDE
	t._check(absf(area - full) < 0.5, "with no gap and no overlap (%.1f of %.1f m2)" % [area, full])
	city.free()

## The area of a street mesh's straight runs, without the square caps at the joints.
static func _road_area(a: Array) -> float:
	var area := 0.0
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	for i in range(0, v.size(), 3):
		if a[Mesh.ARRAY_TEX_UV2][i].x > 0.0:
			area += (v[i + 1] - v[i]).cross(v[i + 2] - v[i]).length() * 0.5
	return area

static func _buildings(t: SceneTree, data: Dictionary, cb) -> void:
	var sum := 0
	var corners := {}  # tile -> its wall and roof corners
	var solid := 0
	var drawn := 0
	for tile in cb.tiles:
		var node: Node3D = cb.tiles[tile]
		sum += int(node.get_meta("buildings", 0))
		corners[tile] = {}
		var mesh := node.get_node_or_null("Buildings") as MeshInstance3D
		if mesh != null:
			for p in mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				corners[tile][p] = true
				drawn += 1
			var shapes := node.find_children("*", "CollisionShape3D", true, false)
			if shapes.size() == 1:
				solid += shapes[0].shape.get_faces().size()
	t._check(sum == cb.stats.buildings and sum > 1800, "each building is in exactly one tile (%d of %d)" % [sum, cb.stats.buildings])
	t._check(solid == drawn and drawn > 50000, "each tile has one collider, as solid as it looks (%d corners, %d drawn)" % [solid, drawn])
	var split := []
	for el in data.elements:
		if not el.tags.has("building") or el.tags.building in ["roof", "canopy", "carport"] or StreetTrim.is_underground(el.tags):
			continue
		var pts: PackedVector2Array = cb._way_points(el.geometry)
		var tile := Tiles.tile_of(StreetTrim.box_of(pts).get_center())
		var h: float = cb._building_height(el.tags, int(el.id))
		if cb.tiles.has(tile) and not Array(pts).all(func(p): return corners[tile].has(Vector3(p.x, h, p.y))):
			split.append(el.id)
	# A few outlines have a corner twice, so a wall of no length; the rest are all there.
	t._check(split.size() < 3, "whole, in the tile its middle is in (not %s)" % [split.slice(0, 5)])

static func _streets(t: SceneTree, cb) -> void:
	var length := 0.0
	var out := 0
	for tile in cb.tiles:
		var roads := cb.tiles[tile].get_node_or_null("Roads") as MeshInstance3D
		if roads == null:
			continue
		var a := roads.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var box := Rect2(Vector2(tile) * Tiles.SIZE, Vector2.ONE * Tiles.SIZE).grow(0.001)
		for i in range(0, v.size(), 3):
			out += 0 if box.has_point(Vector2(v[i].x, v[i].z)) and box.has_point(Vector2(v[i + 1].x, v[i + 1].z)) and box.has_point(Vector2(v[i + 2].x, v[i + 2].z)) else 1
			var w: float = a[Mesh.ARRAY_TEX_UV2][i].x * 2.0
			if w > 0.0:
				length += (v[i + 1] - v[i]).cross(v[i + 2] - v[i]).length() * 0.5 / w
	t._check(absf(length - cb.stats.path_length) < cb.stats.path_length * 0.0001 and length > 5000.0,
		"paths are split, not lost or doubled (%.1f m in the tiles, %.1f m in all)" % [length, cb.stats.path_length])
	t._check(out == 0, "and none sticks out of its tile (%d triangles)" % out)

## Everything that isn't followed step by step: a jump of any kind is noticed by itself.
static func _moved(t: SceneTree) -> void:
	t._check(Tiles.jumped(Vector2.ZERO, Vector2(400, 0)) and not Tiles.jumped(Vector2.ZERO, Vector2(28, 0)), "a teleport isn't taken for a second of driving")

static func _live(t: SceneTree, cb, city: Node3D) -> void:
	await t.physics_frame
	await t.physics_frame
	var corners: Array = Signs.corner_signs(Placement.new(city.get_world_3d(), cb.roads, cb.street_samples), cb.sign_spots)
	t._check(corners.size() > 100, "there is a street name on a corner (%d)" % corners.size())
	var shop := Business.new()
	shop.configure("bodega")
	var car := CarTarget.new()
	var cards := CardTable.new()
	for n in [shop, car, cards]:
		city.add_child(n)
		n.global_position = Vector3(FAR_OFF.x, 0, FAR_OFF.y)
	shop.owned = true
	shop.tick = 0.05
	car.restore_looted(50.0)
	var fronts: Array = Signs.shop_fronts(cb.roads, cb.shop_edges)
	# What is in a window goes with the name over it, and with the business that is there.
	var pictures: Image = load("res://assets/tex/shop_goods.webp").get_image()
	if pictures.is_compressed():
		pictures.decompress()
	var cell := pictures.get_width() / 8
	var none := []
	for kind in Signs.KINDS.values():
		if kind == 5 or kind >= 25:  # nothing in the window
			continue
		for i in 8:
			var seen := 0
			for x in range(4, cell, 8):
				for y in range(cell / 2, cell, 8):
					seen += 1 if pictures.get_pixel(i * cell + x, (kind - 1) * cell + y).a > 0.5 else 0
			if seen < 6:
				none.append([kind, i, seen])
	t._check(pictures.get_height() == 24 * cell and none.is_empty(), "each kind of shop has eight pictures of its goods (%s)" % [none])
	t._check(Signs.SHOP_NAMES.all(func(n): return int(Signs.KINDS.get(n, 0)) > 0), "every shop name has its goods")
	var mat := ShaderMaterial.new()
	Signs.stock(mat, fronts, cb.shop_edges)
	var goods: Image = mat.get_shader_parameter("shop_kinds").get_image()
	var from: Vector2 = mat.get_shader_parameter("kinds_from")
	var odd := fronts.filter(func(f): return goods.get_pixelv(Vector2i(((f.xz - from) / Signs.KIND_CELL).floor())).r8 != Signs.KINDS[f.text] + (0 if not f.shut else Signs.NAMED if f.look.how == "paint" else Signs.SHUT))
	t._check(odd.size() * 100 <= fronts.size(), "the windows know their signs (%d of %d don't)" % [odd.size(), fronts.size()])
	# A place of the game's own has its goods in every window it took the sign from, whichever
	# part of a storefront it stands before.
	var alone := 0
	var once := 0
	for i in 13:
		var f: Dictionary = fronts[i * 200]
		var along := Vector2(-f.n.y, f.n.x)
		var place: Vector2 = f.xz + f.n * 0.45 + along * (i * 0.5 - 3.0)
		var own := [[place, 7, f.n]]
		var mine := Signs.own_fronts(cb.shop_edges, own)
		Signs.stock(mat, fronts, cb.shop_edges, own)
		var now: Image = mat.get_shader_parameter("shop_kinds").get_image()
		var base: Vector2 = mat.get_shader_parameter("kinds_from")
		var ok := not mine.is_empty()
		var staffed := {}
		for x in [-3.0, 0.0, 3.0]:  # the windows at its door and to both sides
			var u: float = (place + along * x).dot(along)
			var mid: Vector2 = f.xz + along * ((floorf(u / 6.0) + 0.5) * 6.0 - f.xz.dot(along))
			if mid.distance_to(place) < Signs.CLEAR:
				var told := now.get_pixelv(Vector2i(((mid - base) / Signs.KIND_CELL).floor())).r8
				ok = ok and told & ~Signs.EMPTY == 7 + Signs.OPEN
				if told & Signs.EMPTY == 0:
					staffed[mid.round()] = true  # two of the three can be the same window
		alone += int(ok)
		once += int(staffed.size() == 1)
	t._check(alone == 13, "a place of the game's own has only its own goods beside its door (%d of 13)" % alone)
	t._check(once == 13, "and whoever works there in one window only (%d of 13)" % once)
	t._check(fronts.size() > 3000 and fronts.all(func(f): return f.xz is Vector2 and f.n is Vector2 and f.text != ""), "every shop front in the city is known as data (%d)" % fronts.size())
	var who := Node3D.new()
	city.add_child(who)
	who.global_position = Vector3(HERE.x, 0.3, HERE.y)
	var lamps := StreetLights.new()
	city.add_child(lamps)
	lamps.player = who
	lamps.build(cb.street_samples.map(func(s): return {"p": s.p, "to_road": Vector2.RIGHT}))
	var tiles := Tiles.new()
	t.root.add_child(tiles)
	tiles.start(city, cb.tiles, corners + fronts, lamps, who)
	var D := Tiles.Detail
	t._check(_posed(cards), "a dealer the run starts far from stands in a pose, not with their arms out as the model comes")
	t._check(tiles.live_at(HERE), "the player starts on live ground")
	t._check(_signs_near(city) == _fronts_near(fronts, HERE), "with every sign up in the tiles round them (%d)" % _signs_near(city))
	await t.physics_frame
	await t.physics_frame

	# Review Focus 2: a respawn, a continue or a teleport to a far place.
	who.global_position = Vector3(THERE.x, 0.3, THERE.y)
	tiles.focus(THERE)
	t._check(tiles.live_at(THERE), "after focus() on a point 1.3 km away its nine tiles are near at once, with their signs")
	var space := city.get_world_3d().direct_space_state
	var holes := []
	for i in 25:
		var p := THERE + Vector2(i % 5 - 2, i / 5 - 2) * 60.0
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x, 200, p.y), Vector3(p.x, -5, p.y), 1))
		if hit.is_empty() or hit.position.y < -0.1:
			holes.append(p)
	t._check(holes.is_empty(), "and there is ground at 25 points round it (not at %s)" % [holes])

	var gone := Tiles.tile_of(FAR_OFF)
	t._check(tiles.detail_at(gone) == D.FAR, "a shop 1.7 km off is in a far tile")
	var off := []
	for tile in cb.tiles:
		var node: Node3D = cb.tiles[tile]
		if not node.visible or not node.find_children("*", "MeshInstance3D", false, false).all(func(m): return m.visible):
			off.append(tile)
	t._check(off.is_empty(), "far tiles still show their buildings and streets (not %s)" % [off])
	# Rays, as traffic, cops and placement cast them, find the walls of a far tile.
	var wall := 0
	for e in cb.shop_edges:
		var mid: Vector2 = (e[0] + e[1]) * 0.5
		if Tiles.tile_of(mid) == gone and not space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(mid.x + e[2].x * 0.5, 1, mid.y + e[2].y * 0.5), Vector3(mid.x - e[2].x * 0.5, 1, mid.y - e[2].y * 0.5), 1)).is_empty():
			wall += 1
	t._check(wall > 5, "and their walls are still solid (%d hit)" % wall)
	var had: int = shop.register
	var left: float = car.time_left()
	for i in 30:
		await t.physics_frame
	t._check(tiles.detail_at(gone) == D.FAR and shop.register > had, "a business in a far tile still fills its register ($%d to $%d)" % [had, shop.register])
	t._check(car.time_left() < left - 0.1, "and a car there still counts down to its return (%.2f s to %.2f s)" % [left, car.time_left()])
	var still := Art.anim_player(cards)
	t._check(still == null or not still.active, "the dealer there doesn't fidget with nobody to see it")

	# Walking on: one change a frame, and never more than a few signs.
	var most := 0
	var changes := 0
	var signs_most := 0
	for i in 200:
		who.global_position.x -= 1.0
		var was: Dictionary = tiles.details()
		var n0 := _signs_near(city)
		await t.process_frame
		var now: Dictionary = tiles.details()
		var n := 0
		for tile in now:
			n += 1 if now[tile] != was.get(tile) else 0
		changes += n
		most = maxi(most, n)
		signs_most = maxi(signs_most, absi(_signs_near(city) - n0))
	t._check(changes > 3 and most == 1, "on the move, tiles change one a frame (%d changes, at most %d at once)" % [changes, most])
	t._check(signs_most <= Tiles.SIGNS_PER_FRAME, "and a few signs at a time (%d)" % signs_most)

	# A jump nobody announced is noticed by the next frame.
	who.global_position = Vector3(FAR_OFF.x, 0.3, FAR_OFF.y)
	await t.process_frame
	await t.process_frame
	t._check(tiles.live_at(FAR_OFF) and (still == null or still.active), "a jump nobody announced makes the ground live too, and the dealer moves again")

	_nearest_lamps(t, lamps)
	_reading_signs(t, tiles, corners + fronts, who)
	who.global_position = Vector3(FAR_OFF.x, 0.3, FAR_OFF.y)
	tiles.focus(FAR_OFF)

	# The lamps: posts stop where they are too thin to see; the light they give never does.
	StreetLights.glow(1.0)
	lamps._update(true)
	var all: int = lamps.heads.size()
	t._check(_drawn(lamps._heads) == all and lamps.burning(), "at night every lamp in the city glows (%d of %d)" % [_drawn(lamps._heads), all])
	t._check(lamps._heads.get_child_count() == 1, "in one draw for all the heads")
	StreetLights.glow(0.0)
	lamps._update(true)
	var bare: Array = lamps.by_tile.keys().filter(func(k): return tiles.detail_at(k) != D.FAR and not lamps.by_tile[k].visible)
	t._check(bare.is_empty(), "every lamp up to 480 m off has its post (%d tiles bare)" % bare.size())
	t._check(_drawn(lamps._posts) < all / 2 and lamps._posts.get_child_count() < 30, "most of the posts further off aren't drawn (%d of %d, in %d sets)" % [_drawn(lamps._posts), all, lamps._posts.get_child_count()])
	tiles.free()
	await t.physics_frame

## Whether a person's bones have left the pose the model comes in.
static func _posed(person: Node) -> bool:
	for sk in person.find_children("*", "Skeleton3D", true, false):
		for i in sk.get_bone_count():
			if not sk.get_bone_pose_rotation(i).is_equal_approx(sk.get_bone_rest(i).basis.get_rotation_quaternion()):
				return true
	return person.find_children("*", "Skeleton3D", true, false).is_empty()

## How many lamps the visible batches under `holder` draw.
static func _drawn(holder: Node3D) -> int:
	var n := 0
	for m in holder.get_children():
		n += m.multimesh.instance_count if m.visible else 0
	return n

## nearest() looks round the player only, and must find the very lamps a search of the whole
## city would, in the middle of it, off its edge and with more asked for than are close by.
static func _nearest_lamps(t: SceneTree, lamps: Node) -> void:
	var wrong := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 60:
		var at := Vector3(rng.randf_range(-1500, 1500), 1.0, rng.randf_range(-1200, 1500))
		var by: Array = lamps.heads.map(func(h): return h.distance_squared_to(at))
		by.sort()
		var count: int = [4, 4, 40][i % 3]
		var got: Array = lamps.nearest(at, count)
		if got.size() != count or not range(count).all(func(k): return is_equal_approx(got[k].distance_squared_to(at), by[k])):
			wrong.append(at)
	t._check(wrong.is_empty(), "the nearest lamps are the nearest in the whole city (wrong at %s)" % [wrong.slice(0, 3)])
	t._check(lamps.nearest(Vector3.ZERO, lamps.heads.size() + 5).size() == lamps.heads.size(), "asking for more lamps than there are gives them all")
	lamps.looked_at = 0
	lamps.nearest(Vector3(HERE.x, 1.0, HERE.y), StreetLights.REAL_LIGHTS)
	t._check(lamps.looked_at > 0 and lamps.looked_at < lamps.heads.size() / 5, "without looking at them all (%d of %d)" % [lamps.looked_at, lamps.heads.size()])

## At a car's top speed, for 20 s: every sign close enough to be seen is up in time, and none
## goes up that is much too far off.
static func _reading_signs(t: SceneTree, tiles: Node, fronts: Array, who: Node3D) -> void:
	tiles.set_process(false)
	who.global_position = Vector3(-500, 0.3, 500)
	tiles.focus(Vector2(-500, 500))
	var late := 0
	var early := 0
	var at := {}  # tile -> its fronts, in the order they go up
	for f in fronts:
		var tile := Tiles.tile_of(f.xz)
		if not at.has(tile):
			at[tile] = []
		at[tile].append(f)
	var up: Dictionary = tiles._made.duplicate()
	for i in 1200:
		who.global_position += Vector3(28.0, 0, -14.0).limit_length(28.0) / 60.0
		tiles._process(1.0 / 60.0)
		var p := Vector2(who.global_position.x, who.global_position.z)
		for tile in at:
			var made: int = tiles._made.get(tile, 0)
			if made > up.get(tile, 0) and Tiles.gap(tile, p) > 300.0:
				early += 1
			if i % 20 == 0 and Tiles.gap(tile, p) < 220.0:
				for k in range(made, at[tile].size()):
					# A street's name shows from further off than a shop's.
					var shows: float = ShopFront.RANGE if at[tile][k].has("n") else Signs.STREET_SIGN_RANGE
					late += 1 if at[tile][k].xz.distance_to(p) < shows + Signs.FADE + 20.0 else 0
		up = tiles._made.duplicate()
	t._check(late == 0, "at top speed every sign is up before it can be seen (%d late)" % late)
	t._check(early == 0, "and none goes up more than 300 m off (%d did)" % early)
	tiles.set_process(true)

static func _signs_near(city: Node3D) -> int:
	return city.get_tree().get_nodes_in_group("shop_front").filter(func(n): return not n.is_queued_for_deletion()).size()

static func _fronts_near(fronts: Array, xz: Vector2) -> int:
	var c := Tiles.tile_of(xz)
	return fronts.filter(func(f):
		var off := Tiles.tile_of(f.xz) - c
		return maxi(absi(off.x), absi(off.y)) <= 1).size()
