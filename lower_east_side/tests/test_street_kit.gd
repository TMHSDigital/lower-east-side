extends RefCounted
## The street's furniture and what is thrown out on the curb (scripts/world/street_kit.gd, laid by
## world/dressing.gd): solid to the player, in the strip by the curb where no walker's line runs,
## off the doors and the ways to them, and gone when the game needs the place.

const GROUP := "street_kit"
const StreetKit := preload("res://scripts/world/street_kit.gd")
const Dressing := preload("res://scripts/world/dressing.gd")
const Solid := preload("res://scripts/world/solid.gd")
const Pedestrian := preload("res://scripts/pedestrian.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const START := Vector2(-213, -152)

static func run(t: SceneTree) -> void:
	for id in StreetKit.SOLID:
		var m := StreetKit.mesh(id)
		var box := m.get_aabb() if m else AABB()
		var size: Vector3 = StreetKit.SOLID[id]
		t._check(m != null and m.surface_get_material(0) == StreetKit.look(id in StreetKit.CLOSED), "%s is in the file and shares its material" % id)
		t._check(absf(box.position.y) < 0.03 and absf(box.size.x - size.x) < 0.15 and box.size.y > size.y - 0.05 and absf(box.size.z - size.z) < 0.16, "%s stands on the ground and is as big as its shape (%s, %s)" % [id, box.size, size])
	var flat := StreetKit.mesh("litter")
	t._check(flat != null and flat.get_aabb().size.y < 0.12, "litter lies flat")
	for id in ["ac", "dish", "antenna", "hut", "chimney", "vent", "tank", "landing", "landing_top", "ladder"]:
		t._check(StreetKit.mesh(id) != null, "%s is in the file" % id)
	_laid(t)
	_walls(t)
	t._finished.append(GROUP)

static func _laid(t: SceneTree) -> void:
	var b = t.les().builder
	var d: Node3D = Dressing.new()
	var door: Vector2 = START
	d.setup(b, [], [], [door])
	t.root.add_child(d)
	d.set_process(false)
	d.finish(START)
	var all := _pieces(d)
	var kinds := {}
	var bad := []
	var by_door := []
	var close := []
	var heaps := []
	for n in all:
		var id: String = n.get_meta("piece")[0]
		var p := Vector2(n.position.x, n.position.z)
		kinds[id] = kinds.get(id, 0) + 1
		var size: Vector3 = StreetKit.SOLID[id]
		var inner: float = -b.ground.to_curb(p) + size.z * 0.5
		if id == StreetKit.DUMPSTER:  # in the street, where the cars park
			if b.ground.to_curb(p) < size.z * 0.5 or b.ground.to_curb(p) > 1.4 or absf(n.position.y) < 0.05:
				bad.append([id, p.round(), inner])
			continue
		if -b.ground.to_curb(p) > 6.0:  # a heap off the street: nobody's way there
			heaps.append(p)
			if b.in_building(p) or b.roads.on_road(p, 2.0):
				bad.append([id, p.round(), inner])
			continue
		if inner > Pedestrian.CURB - Pedestrian.BODY - Pedestrian.PASS or b.ground.to_curb(p) > -0.1 or b.in_building(p):
			bad.append([id, p.round(), inner])
		if Geometry2D.get_closest_point_to_segment(p, door, d._ways[door]).distance_to(p) < Dressing.DOORWAY:
			by_door.append(id)
		for o in all:
			if o != n and Vector2(o.position.x, o.position.z).distance_to(p) < (minf(size.x, StreetKit.SOLID[o.get_meta("piece")[0]].x)) * 0.8:
				close.append([id, o.get_meta("piece")[0]])
	var in_way := all.filter(func(n):
		var s: Vector3 = StreetKit.SOLID[n.get_meta("piece")[0]]
		return not d._off_lines(Vector2(n.position.x, n.position.z), minf(s.x, s.z) * 0.4))
	t._check(in_way.size() <= all.size() * 0.01, "walkers have their way free, at the corners too (%d of %d stand in it)" % [in_way.size(), all.size()])
	t._check(heaps.size() >= 5, "there are heaps in the gaps and on the lots (%d things)" % heaps.size())
	t._check(kinds.size() >= 22 and all.size() > 150, "the streets round the start are furnished (%s)" % [kinds])
	t._check(bad.is_empty(), "all of it stands in the strip by the curb: two walkers can pass each other behind it (%s)" % [bad.slice(0, 5)])
	t._check(by_door.is_empty(), "none on the way to a door (%s)" % [by_door])
	t._check(close.is_empty(), "nor one in the other (%s)" % [close.slice(0, 5)])
	t._check(all.all(func(n): return n.collision_layer == Solid.LAYER) and DrivableCar.SOLID & Solid.LAYER == 0, "it stops the player, but no car")

	var colors := {}
	for n in all:
		if n.get_meta("piece")[0] == "milk":  # without a GPU the drawn ones don't tell
			colors[StreetKit.color("milk", Vector2(n.position.x, n.position.z))] = true
	t._check(colors.size() >= 3, "crates come in several colors (%d)" % colors.size())

	# The same again: the numbers are the street's own.
	var twin: Node3D = Dressing.new()
	twin.setup(b, [], [], [door])
	t.root.add_child(twin)
	twin.set_process(false)
	twin.finish(START)
	t._check(_pieces(twin).map(func(n): return n.transform) == all.map(func(n): return n.transform), "a street looks the same each time")
	twin.free()

	# What is taken away goes out of the picture too, and what stands next to it stays.
	var one: Node3D = all[0]
	var which: Array = one.get_meta("piece")
	var drawn: Array = one.get_parent().get_meta("Kit_" + which[0])
	var by := {}
	for k in drawn:
		by[k[0]] = by.get(k[0], 0) + 1
	t._check(drawn.size() == which[2].size() and by.keys().all(func(mi): return mi.multimesh.instance_count == by[mi]), "each of them is drawn once")
	t._check(range(drawn.size()).all(func(i): return drawn[i][0].get_meta("at")[drawn[i][1]] == which[2][i]), "and each where it stands")
	d.clear_around(Vector2(one.position.x, one.position.z), Dressing.PULL_OUT)
	var left := _pieces(d).filter(func(n): return n.position.distance_to(one.position) < Dressing.PULL_OUT)
	t._check(one.is_queued_for_deletion() and which[2][which[1]].basis.x.length() < 0.01, "one that is in the way goes, with its picture")
	t._check(left.all(func(n): return n.position.distance_to(one.position) >= 2.5), "and only what is right there (%d left near)" % left.size())
	d.free()

	# Nobody finds a sofa on top of them when the street round them is dressed.
	var who := Node3D.new()
	t.root.add_child(who)
	d = Dressing.new()
	d.setup(b, [], [], [door])
	t.root.add_child(d)
	d.set_process(false)
	d.finish(START)
	var sofa: Vector3 = _pieces(d)[1].position
	d.free()
	d = Dressing.new()
	d.setup(b, [], [], [door])
	t.root.add_child(d)
	d.set_process(false)
	who.position = sofa
	d.player = who
	d.finish(START)
	t._check(_pieces(d).all(func(n): return n.position.distance_to(sofa) > 0.5), "none is put where the player stands")
	d.free()
	who.free()

	# Lamps where the first forty along the curb stood: they move along or stay away, the others don't care.
	d = Dressing.new()
	d.setup(b, [], [], [door])
	t.root.add_child(d)
	d.set_process(false)
	d.finish(START)
	var before := _pieces(d).size()
	var posts := _pieces(d).map(func(n): return Vector2(n.position.x, n.position.z)).filter(func(p): return -b.ground.to_curb(p) < 1.5).slice(0, 40)
	d.free()
	d = Dressing.new()
	d.setup(b, [], [], [door], [], posts)
	t.root.add_child(d)
	d.set_process(false)
	d.finish(START)
	var in_post := []
	for n in _pieces(d):
		var size: Vector3 = StreetKit.SOLID[n.get_meta("piece")[0]]
		for p in posts:
			var to: Vector3 = n.global_transform.affine_inverse() * Vector3(p.x, n.position.y, p.y)
			if absf(to.x) < size.x * 0.5 + 0.1 and absf(to.z) < size.z * 0.5 + 0.1:
				in_post.append([n.get_meta("piece")[0], p])
	t._check(in_post.is_empty(), "nothing stands in a street lamp (%s)" % [in_post.slice(0, 5)])
	t._check(_pieces(d).size() > before - 40, "and what would have mostly moves along (%d of %d)" % [_pieces(d).size(), before])
	d.free()

## What hangs on the walls and stands on the roofs.
static func _walls(t: SceneTree) -> void:
	var b = t.les().builder
	var d: Node3D = Dressing.new()
	d.setup(b, [], [])
	t.root.add_child(d)
	d.set_process(false)
	d.finish(START)
	var code := FileAccess.get_file_as_string("res://shaders/facade.gdshader")
	t._check(code.contains("mix(2.0, 2.9, seed) + 0.35") and code.contains("float y0 = 0.88") and code.contains("bay_w * 0.36"), "the shader lays the windows out as _on_the_walls takes them to be")
	var coolers := 0
	var low := 0
	var caught := 0
	for mi: MultiMeshInstance3D in d.find_children("Coolers*", "MultiMeshInstance3D", true, false):
		coolers += mi.multimesh.instance_count
		low += 1 if _lowest(mi) < 3.8 else 0
	t._check(coolers > 60 and low == 0, "there are air conditioners in the windows, over everybody's head (%d)" % coolers)
	for e in d.find_children("Escape*", "MultiMeshInstance3D", true, false):
		caught += 1 if _lowest(e) < 2.4 else 0
	# From the bars to the flat ones and back, one of the two is always there in full.
	var near: MultiMeshInstance3D = d.find_children("Escape*", "MultiMeshInstance3D", true, false)[0]
	var flat: MultiMeshInstance3D = near.get_parent().get_children().filter(func(n): return n is MultiMeshInstance3D and n.visibility_range_begin > 0.0)[0]
	t._check(flat.visibility_range_begin + flat.visibility_range_begin_margin <= near.visibility_range_end - near.visibility_range_end_margin, "a fire escape is never half gone")
	t._check(caught == 0, "no fire escape hangs down to where people walk (%d)" % caught)
	var kinds := {}
	for r in b.roof_things:
		kinds[r.kind] = kinds.get(r.kind, 0) + 1
	t._check(kinds.size() == 5 and b.roof_things.size() > 500, "the roofs have something on them (%s)" % [kinds])
	t._check(d.find_children("*", "StaticBody3D", true, false).all(func(n): return n.position.y < 3.0), "none of it is solid")
	d.free()

static func _lowest(mi: MultiMeshInstance3D) -> float:
	var low := INF
	for at: Transform3D in mi.get_meta("at"):
		low = minf(low, (at * mi.multimesh.mesh.get_aabb()).position.y)
	return low

static func _pieces(d: Node) -> Array:
	return d.find_children("*", "StaticBody3D", true, false).filter(func(n): return n.has_meta("piece") and not n.is_queued_for_deletion())
