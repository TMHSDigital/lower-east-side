extends RefCounted
## Task 26: the map screen and the minimap. The world-to-map transform and its inverse
## round trip, and the minimap's turn puts the camera's way straight up; a waypoint set
## on the map outranks everything the arrow points to, a job included, and clears itself
## within 10 m; blocks are tinted by who holds them; a click on the map sets the waypoint
## and a click on it clears it; the zoom holds to its range; the minimap stays inside its
## draw budget with cops, fighters, a job and a waypoint on it, on the whole map's streets
## and turf too; a block with a bend in it is tinted no further than it reaches; the two new
## settings default on.

const GROUP := "map_view"
const MapView := preload("res://scripts/ui/map_view.gd")
const Minimap := preload("res://scripts/ui/minimap.gd")
const MapScreen := preload("res://scripts/ui/map_screen.gd")
const RoadGrid := preload("res://scripts/road_grid.gd")
const WorldData := preload("res://scripts/world/world_data.gd")
const Zones := preload("res://scripts/world/zones.gd")
const Turf := preload("res://scripts/world/turf.gd")
const CrewCatalog := preload("res://scripts/catalog/crews.gd")
const Settings := preload("res://scripts/settings.gd")
const Strings := preload("res://scripts/ui/strings.gd")

## Streets every 100 m, as test_turf.gd's grid.
static func _grid_roads() -> RoadGrid:
	var g := RoadGrid.new()
	for k in 6:
		var c := k * 100.0
		g.segs.append([Vector2(c, -50.0), Vector2(c, 550.0), 6.0])
		g.segs.append([Vector2(-50.0, c), Vector2(550.0, c), 6.0])
	g.build()
	return g

static func run(t: SceneTree) -> void:
	_transform(t)
	_waypoint(t)
	_tints(t)
	_screen(t)
	await _minimap(t)
	t._check(Settings.DEFAULTS.get("top_arrow") == true and Settings.DEFAULTS.get("minimap") == true,
		"the Top arrow and Minimap settings exist and default on")
	t._check(Strings.t("legend_job") == "Job" and Strings.t("no_such_line") == "no_such_line", "the map's words come from one table")
	t._finished.append(GROUP)

static func _transform(t: SceneTree) -> void:
	var ok := true
	for rot in [0.0, 0.7, -2.3, PI]:
		for sc in [0.3, 1.0, 3.5]:
			for xz in [Vector2(12.5, -40.0), Vector2(-300.0, 220.0), Vector2.ZERO]:
				var c := Vector2(40.0, -15.0)
				var back := MapView.map_to_world(MapView.world_to_map(xz, c, sc, rot), c, sc, rot)
				ok = ok and back.distance_to(xz) < 0.001
	t._check(ok, "world_to_map and map_to_world round trip at any turn and zoom")
	t._check(MapView.world_to_map(Vector2(10, 5), Vector2(10, 5), 2.0, 1.0) == Vector2.ZERO, "the centre lands in the middle")
	t._check(MapView.world_to_map(Vector2(0, -10), Vector2.ZERO, 2.0, 0.0).is_equal_approx(Vector2(0, -20)),
		"unturned, north is up and the scale is pixels per metre")
	var up_ok := true
	for fwd in [Vector2(1, 0), Vector2(0, 1), Vector2(-0.6, -0.8), Vector2(0.28, 0.96)]:
		var on_screen := MapView.world_to_map(fwd * 50.0, Vector2.ZERO, 1.0, MapView.rot_for_heading(fwd))
		up_ok = up_ok and on_screen.is_equal_approx(Vector2(0, -50))
	t._check(up_ok, "the minimap's turn puts the camera's way straight up")
	t._check(Minimap.clamp_to_rim(Vector2(300, 150), 100.0).is_equal_approx(Vector2(100, 50)), "a target off the minimap slides to the rim along its line")
	t._check(Minimap.clamp_to_rim(Vector2(30, -20), 100.0) == Vector2(30, -20), "a target on it stays put")
	t._check(not Minimap.needs_redraw(0.0, 0.0, 0.05) and Minimap.needs_redraw(0.0, 0.0, Minimap.MAX_GAP)
		and Minimap.needs_redraw(2.0, 0.0, Minimap.MIN_GAP) and not Minimap.needs_redraw(2.0, 0.0, 0.01),
		"the minimap redraws when it moves (at most 30 times a second), else ten times a second")

static func _waypoint(t: SceneTree) -> void:
	var Waypoint = load("res://scripts/waypoint.gd")
	t._check(Waypoint.overlay("fence", true, true, true, true) == "map", "a map waypoint outranks a push, a job and everything else")
	t._check(Waypoint.overlay("bodega", false, true, false, true) == "map", "a map waypoint outranks a job target")
	t._check(Waypoint.overlay("bodega", false, true, false, false) == "job", "without one, the job still leads")
	t._check(Waypoint.map_reached(Vector2(0, 0), Vector2(9.9, 0)) and not Waypoint.map_reached(Vector2(0, 0), Vector2(10.5, 0))
		and not Waypoint.map_reached(Vector2.ZERO, null), "a map waypoint counts as reached within 10 m")
	# The node itself: the arrow's target follows a map waypoint, then drops it within 10 m.
	var wp: Control = Waypoint.new()
	var who := Node3D.new()
	t.root.add_child(who)
	t.root.add_child(wp)
	wp.player = who
	var job := FakeJobs.new()
	t.root.add_child(job)
	wp.places = {"jobs": job}
	wp._process(0.016)
	t._check(wp.target == "job" and wp.target_xz == Vector2(-80, 40), "with a job on the arrow points to it (%s)" % wp.target)
	wp.set_map_target(Vector2(60, 0))
	wp._process(0.016)
	t._check(wp.target == "map" and wp.target_xz == Vector2(60, 0), "a waypoint set on the map is what the arrow points to (%s)" % wp.target)
	wp.set_map_target(Vector2(0, 90))
	wp._process(0.016)
	t._check(wp.target_xz == Vector2(0, 90), "setting a new one replaces it")
	who.global_position = Vector3(0, 0, 82)
	wp._process(0.016)
	t._check(wp.map_target == null and wp.target == "job", "within 10 m it clears itself and the job leads again")
	wp.free()
	who.free()
	job.free()

## A job runner with a step 80 m west and 40 m south; it is its own marker.
class FakeJobs extends Node3D:
	var marker: Node3D = self
	func _init() -> void:
		position = Vector3(-80, 0, 40)
	func active() -> bool:
		return true
	func step_place():
		return Vector2(-80, 40)

## Turf with every third zone the player's.
class FakeTurf extends Node:
	var zones: Zones
	func owner_of(id: String) -> String:
		return "player" if id.trim_prefix("z").to_int() % 3 == 0 else ""

static func _tints(t: SceneTree) -> void:
	var crew: Dictionary = CrewCatalog.ALL[0]
	var mine := MapView.zone_tint("player")
	var theirs := MapView.zone_tint(crew.id)
	var nobody := MapView.zone_tint("")
	t._check(theirs.r == crew.color.r and theirs.g == crew.color.g and theirs.b == crew.color.b, "a crew's blocks wear the crew's colour")
	t._check(mine != theirs and mine.a > nobody.a and theirs.a > nobody.a, "your blocks and theirs stand out; nobody's are faint")
	# The blocks of a real zone set take their owner's tint in the mesh arrays.
	var z := Zones.new()
	z.build(_grid_roads(), Rect2(0, 0, 500, 500))
	var owners := {}
	owners[z.zones[0].id] = "player"
	owners[z.zones[1].id] = String(crew.id)
	var arr := MapView.block_arrays(z.blocks, z.zones, func(id): return owners.get(id, ""))
	var seen := {}
	for c in arr[1]:
		seen[c] = true
	t._check(seen.has(mine) and seen.has(theirs) and seen.has(nobody) and arr[2].size() % 3 == 0,
		"block tints follow the owner of each zone (%d colours)" % seen.size())
	# A block that bends, as the shore's do: the tint stays inside it.
	var bent := {"zone": 0, "poly": PackedVector2Array([Vector2(100, 0), Vector2(100, 20), Vector2(20, 20), Vector2(20, 100), Vector2(0, 100), Vector2(0, 0)])}
	var tint := MapView.block_arrays([bent], z.zones, func(_id): return "")
	var area := 0.0
	for k in range(0, tint[2].size(), 3):
		var a: Vector2 = tint[0][tint[2][k]]
		area += absf((tint[0][tint[2][k + 1]] - a).cross(tint[0][tint[2][k + 2]] - a)) * 0.5
	t._check(absf(area - 3600.0) < 0.1, "a block with a bend is filled just once and no further (%.0f m2 of 3600)" % area)
	var st := MapView.street_arrays(_grid_roads().segs)
	t._check(st[0].size() == 12 * 4 and st[2].size() == 12 * 6, "each street is one quad")

static func _screen(t: SceneTree) -> void:
	t._check(MapScreen.zoomed(1.0, 100.0) == MapScreen.MAX_ZOOM and MapScreen.zoomed(1.0, -100.0) == MapScreen.MIN_ZOOM,
		"the zoom holds to its range")
	t._check(MapScreen.on_waypoint(Vector2(100, 100), Vector2(110, 108)) and not MapScreen.on_waypoint(Vector2(100, 100), Vector2(130, 100))
		and not MapScreen.on_waypoint(Vector2(1, 1), null), "a click near the waypoint is on it")
	var Waypoint = load("res://scripts/waypoint.gd")
	var wp = Waypoint.new()
	var screen := MapScreen.new()
	t.root.add_child(screen)
	screen.setup(_grid_roads(), null, {}, null, wp)
	screen.view.set_anchors_preset(Control.PRESET_TOP_LEFT)
	screen.view.size = Vector2(800, 600)
	screen.view.center = Vector2(250, 250)
	screen.view.px_per_m = 2.0
	t._check(screen.click(Vector2(500, 300)) and wp.map_target.is_equal_approx(Vector2(300, 250)), "a click sets the waypoint under it")
	t._check(not screen.click(Vector2(505, 296)) and wp.map_target == null, "a click on the waypoint clears it")
	screen.zoom_at(1.0, Vector2(600, 300))
	t._check(screen.view.view_to_world(Vector2(600, 300)).is_equal_approx(Vector2(350, 250)), "zooming keeps the point under the pointer still")
	screen.free()
	wp.free()

static func _minimap(t: SceneTree) -> void:
	var path := Settings.path
	Settings.path = "user://test_map_view_settings.cfg"
	Settings.load_file()
	Settings.set_value("minimap", true)
	var who := Node3D.new()
	t.root.add_child(who)
	var Waypoint = load("res://scripts/waypoint.gd")
	var wp = Waypoint.new()
	wp.set_map_target(Vector2(400, 400))  # well off the minimap: on the rim
	var mm := Minimap.new()
	var roads := _grid_roads()
	var z := Zones.new()
	z.build(roads, Rect2(0, 0, 500, 500))
	var holder := Node.new()
	t.root.add_child(holder)
	var made: Array[Node] = []
	for i in 12:  # a crowd: cops, patrol cars and fighters
		var n := Node3D.new()
		n.position = Vector3(10.0 * i - 60.0, 0, 20.0)
		n.add_to_group(["cops", "patrol", "fighters"][i % 3])
		if i % 3 == 2:
			n.set_meta("x", 1)
		holder.add_child(n)
		made.append(n)
	var job := FakeJobs.new()
	holder.add_child(job)
	mm.setup(roads, null, {"jobs": job}, who, wp)
	wp.player = who
	t.root.add_child(wp)
	var layer := CanvasLayer.new()
	t.root.add_child(layer)
	layer.add_child(mm)
	await t.process_frame
	await t.process_frame
	await t.process_frame
	t._check(mm.visible and mm.draw_ops > 0 and mm.draw_ops < Minimap.MAX_DRAWS,
		"the minimap draws in one _draw within %d draw calls (%d)" % [Minimap.MAX_DRAWS, mm.draw_ops])
	# The game's own turf, all of it, a third of it yours: still one mesh.
	var real := Zones.new()
	real.load_baked(WorldData.zones_data())
	var turf := FakeTurf.new()
	turf.zones = real
	holder.add_child(turf)
	mm.setup(roads, turf, {"jobs": job}, who, wp)
	who.position = Vector3(real.zones[-1].center.x, 0, real.zones[-1].center.y)
	await t.process_frame
	await t.process_frame
	t._check(mm.draw_ops > 0 and mm.draw_ops < Minimap.MAX_DRAWS and mm.map_mesh().get_surface_count() == 1,
		"and so it does on all %d zones (%d)" % [real.zones.size(), mm.draw_ops])
	who.position = Vector3.ZERO
	t._check(mm.threats()[0].size() == 8, "cops on foot and patrol cars show as dots (%d)" % mm.threats()[0].size())
	Settings.set_value("minimap", false)
	await t.process_frame
	t._check(not mm.visible, "the Minimap setting hides it")
	layer.free()
	holder.free()
	wp.free()
	who.free()
	DirAccess.remove_absolute(Settings.path)
	Settings.path = path
	Settings.load_file()
