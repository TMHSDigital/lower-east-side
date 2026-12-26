extends RefCounted
## The screenshot poses (--pose=...): stand somewhere useful and, with --screenshot,
## save a frame and quit. Run by debug_tools.gd once the gameplay objects are in place.

const Strings := preload("res://scripts/ui/strings.gd")

## Stands the player 0.8 m from the nearest facade, with the camera arm grazing the
## wall at a shallow angle, where a thin camera ray let the view clip into it.
## Looks from where the player stands first; if no wall is within 12 m there (the
## autotest comes here from a courier drop-off, which can be out in the open), it
## looks from each business, the fence and the hustles, which stand by building lines.
## Returns the wall's face as a plane, or null if no wall is within 12 m of any of them.
static func stand_by_wall(dt: Node):
	var player: CharacterBody3D = dt.player
	var space := player.get_world_3d().direct_space_state
	var starts: Array[Vector3] = [player.global_position]
	for key in ["pizzeria", "laundromat", "bodega", "fence", "cards", "dice"]:
		var n = dt._placed.get(key)
		if n is Node3D:
			starts.append(Vector3(n.global_position.x, player.global_position.y, n.global_position.z))
	for start in starts:
		var from := start + Vector3(0, 1.6, 0)
		for i in 16:
			var a := TAU * i / 16.0
			var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(sin(a), 0, cos(a)) * 12.0, 1, [player.get_rid()])
			var hit := space.intersect_ray(q)
			if hit.is_empty() or absf(hit.normal.y) > 0.3:
				continue
			var n: Vector3 = hit.normal
			var along := n.cross(Vector3.UP)
			player.global_position = Vector3(hit.position.x, start.y, hit.position.z) + n * 0.8
			var arm := along * cos(0.2) - n * sin(0.2)  # the way the camera hangs back from the player
			if player.has_method("face_yaw"):
				player.face_yaw(atan2(arm.x, arm.z))
			return Plane(n, hit.position)
	return null

## Puts a training dummy `dist` m in front of the player, turning them to the first of
## sixteen directions with `clear` m of open ground at chest height, and the camera to
## look along it. Debug only: the dummy never appears in normal play. Returns it, or null.
static func place_dummy(dt: Node, dist := 1.1, clear := 3.0) -> Node3D:
	var player: CharacterBody3D = dt.player
	var space := player.get_world_3d().direct_space_state
	var from := player.global_position + Vector3(0, 1.2, 0)
	for i in 16:
		var a := TAU * i / 16.0
		var dir := Vector3(sin(a), 0, cos(a))
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * clear, 1, [player.get_rid()])
		if not space.intersect_ray(q).is_empty():
			continue
		var dummy: Node3D = load("res://scripts/combat/training_dummy.gd").new()
		dt.get_parent().add_child(dummy)
		dummy.global_position = player.global_position + dir * dist
		var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(dummy.global_position + Vector3.UP * 2.0,
			dummy.global_position + Vector3.DOWN * 3.0, 1, [player.get_rid()]))
		if not down.is_empty():
			dummy.global_position.y = down.position.y
		player.face_yaw(atan2(-dir.x, -dir.z))
		return dummy
	return null

## Puts a fighter (scripts/npc/fighter.gd) `dist` m from the player, in the first of
## sixteen directions with `clear` m of open ground at chest height, starting the search
## `turn` of the way round so several can be spread out; it faces the player.
## `opts`: hostile (bool), melee and gun (weapon ids), crew, and script (another
## fighter script, such as res://scripts/cop.gd, which sets its own side and weapons).
## Debug only: in normal play the cop and crew spawners make fighters. Returns it, or null.
static func place_fighter(dt: Node, dist := 3.0, clear := 4.0, opts := {}, turn := 0.0) -> Node3D:
	var player: CharacterBody3D = dt.player
	var space := player.get_world_3d().direct_space_state
	var from := player.global_position + Vector3(0, 1.2, 0)
	for i in 16:
		var a := TAU * (turn + i / 16.0)
		var dir := Vector3(sin(a), 0, cos(a))
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * clear, 1, [player.get_rid()])
		if not space.intersect_ray(q).is_empty():
			continue
		var at := player.global_position + dir * dist
		var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.0,
			at + Vector3.DOWN * 3.0, 1, [player.get_rid()]))
		if not down.is_empty():
			at.y = down.position.y
		var f: Node3D = load(opts.get("script", "res://scripts/npc/fighter.gd")).new()
		f.hostile_to_player = opts.get("hostile", false)
		f.crew = opts.get("crew", "")
		f.loadout = {"melee": opts.get("melee", ""), "gun": opts.get("gun", "")}
		f.position = at
		f.rotation.y = atan2(-dir.x, -dir.z)  # facing the player
		dt.get_parent().add_child(f)
		f.target = player
		return f
	return null

## Saves the frame and quits, when --screenshot is given.
static func _shoot(dt: Node) -> void:
	if dt.switches.has("--screenshot"):
		dt.get_viewport().get_texture().get_image().save_png(dt.switches["--screenshot"])
		dt.get_tree().quit()

## Views of the map itself, by pose: {at: map metres, look: map direction} stands the player
## on the nearest wide-street sidewalk, looking that way; {stand, look} on that very spot,
## `up` metres up if it is on something; {at, from: metres up, tilt:
## degrees down} looks from the air, facing north.
const VIEWS := {
	"area_bowery": {"at": Vector2(-560, -100), "look": Vector2(0.3, -1)},
	"area_chatham": {"at": Vector2(-930, 520), "look": Vector2(1, -0.6)},
	"area_two_bridges": {"at": Vector2(-560, 850), "look": Vector2(1, -0.2)},
	"area_east_broadway": {"at": Vector2(100, 520), "look": Vector2(1, -0.3)},
	"area_coop": {"at": Vector2(640, 420), "look": Vector2(0.4, 1)},
	"area_columbia": {"at": Vector2(700, 60), "look": Vector2(0.4, -1)},
	"area_river": {"at": Vector2(880, 700), "look": Vector2(1, 0.4)},
	"area_seam_south": {"at": Vector2(-150, 390), "look": Vector2(-0.45, 1)},
	"area_seam_west": {"at": Vector2(-430, -20), "look": Vector2(-1, -0.4)},
	"area_delancey": {"at": Vector2(-165, 5), "look": Vector2(1, 0.38)},
	"area_delancey_essex": {"at": Vector2(-60, 47), "look": Vector2(1, 0.38)},
	"area_essex": {"at": Vector2(-98, 92), "look": Vector2(0.4, -1)},
	"area_delancey_end": {"stand": Vector2(196, 170), "look": Vector2(1, 0.38)},
	"waterfront": {"stand": Vector2(1012, 497), "look": Vector2(0.5, 1)},
	"fdr": {"stand": Vector2(877, 523), "up": 5.7, "look": Vector2(0.42, -1)},
	"viaduct": {"stand": Vector2(250, 948), "look": Vector2(-1, 0.05)},
	"bridge": {"stand": Vector2(-330, 1119), "look": Vector2(-1, 0.3)},
	"aerial_river": {"at": Vector2(760, 640), "from": 260.0, "tilt": 40.0},
	"aerial_houston_end": {"at": Vector2(1030, 100), "from": 180.0, "tilt": 60.0},
	"aerial_viaduct": {"at": Vector2(330, 930), "from": 200.0, "tilt": 45.0},
	"aerial_williamsburg": {"at": Vector2(330, 230), "from": 220.0, "tilt": 45.0},
	"aerial_bridges": {"at": Vector2(-700, 1050), "from": 420.0, "tilt": 38.0},
	"aerial_seam": {"at": Vector2(-250, 390), "from": 420.0, "tilt": 90.0},
	"aerial_delancey": {"at": Vector2(-20, 40), "from": 300.0, "tilt": 90.0},
	"aerial_tiles": {"at": Vector2(-60, 60), "from": 600.0, "tilt": 50.0},
	"aerial_roofs": {"at": Vector2(-60, 60), "from": 110.0, "tilt": 14.0},
	"aerial_houston": {"at": Vector2(300, -380), "from": 260.0, "tilt": 45.0},
}

func _view_area(dt: Node, samples: Array, v: Dictionary) -> void:
	var player: CharacterBody3D = dt.player
	if v.has("from"):
		var cam := Camera3D.new()
		cam.far = 6000.0
		dt.get_parent().add_child(cam)
		cam.global_position = Vector3(v.at.x, v.from, v.at.y + v.from / tan(deg_to_rad(v.tilt)))
		cam.rotation.x = -deg_to_rad(v.tilt)
		cam.make_current()
		dt.hud.visible = false
		return
	if v.has("stand"):
		player.global_position = Vector3(v.stand.x, v.get("up", 0.1), v.stand.y)
		player.face_yaw(atan2(-v.look.x, -v.look.y))
		return
	var best = null
	for ss in samples:
		if best == null or ss.p.distance_to(v.at) < best.p.distance_to(v.at):
			best = ss
	if best == null:
		return
	for side in [1.0, -1.0]:
		var sp: Vector2 = best.p + Vector2(-best.dir.y, best.dir.x) * side * (best.w * 0.5 + 1.5)
		if dt.get_parent().can_stand_at(sp) or side < 0.0:
			player.global_position = Vector3(sp.x, 0.6, sp.y)
			break
	player.face_yaw(atan2(-v.look.x, -v.look.y))
	print("POSE %s at (%.0f,%.0f)" % [dt.switches["--pose"], player.global_position.x, player.global_position.z])

## The poses that only move the player: edge, street, lamp, traffic. They run before
## the autotest or continue check starts.
func run_view(dt: Node, street_samples: Array, bmax: Vector2) -> void:
	var player: CharacterBody3D = dt.player
	if VIEWS.has(dt.switches.get("--pose")):
		_view_area(dt, street_samples, VIEWS[dt.switches["--pose"]])
	match dt.switches.get("--pose"):
		"edge":
			# Debug view: from the street sample nearest the east map edge, look outward.
			var best = street_samples[0]
			for ss in street_samples:
				if ss.p.x > best.p.x and ss.p.x < bmax.x - 25.0:
					best = ss
			player.global_position = Vector3(best.p.x, 0.6, best.p.y)
			player.face_yaw(-PI / 2)
		"street", "street_fight":
			# Debug view: the same sidewalk every run, on the wide street nearest the map
			# centre, looking down the street (for comparing lighting before and after).
			var best_s = null
			for ss in street_samples:
				if ss.w >= 12.0 and (best_s == null or ss.p.length() < best_s.p.length()):
					best_s = ss
			if best_s != null:
				var side := Vector2(-best_s.dir.y, best_s.dir.x)
				var sp: Vector2 = best_s.p + side * (best_s.w * 0.5 + 1.5)
				player.global_position = Vector3(sp.x, 0.6, sp.y)
				player.face_yaw(atan2(-best_s.dir.x, -best_s.dir.y))
		"lamp":
			# Debug view: across the street from the lamp nearest the start, looking at it.
			var lamps = dt.get_parent().find_child("StreetLights", true, false)
			if lamps and not lamps.spots.is_empty():
				var best_l = lamps.spots[0]
				var from := Vector2(player.global_position.x, player.global_position.z)
				for sp in lamps.spots:
					if sp.p.distance_to(from) < best_l.p.distance_to(from):
						best_l = sp
				var along := Vector2(-best_l.to_road.y, best_l.to_road.x)
				var stand: Vector2 = best_l.p + best_l.to_road * 9.0 + along * 7.0
				player.global_position = Vector3(stand.x, 0.6, stand.y)
				var look: Vector2 = best_l.p - stand
				player.face_yaw(atan2(-look.x, -look.y))
		"traffic":
			# Debug view: stand on the sidewalk beside a moving car, camera on it.
			var cars_t: Array = dt.get_tree().get_nodes_in_group("traffic")
			if not cars_t.is_empty():
				var tc: Node3D = cars_t[0]
				var hw: float = tc.half_width
				var e: Array = tc.seg_ends()
				var fwd: Vector2 = (e[1] - e[0]).normalized()
				var right := Vector2(-fwd.y, fwd.x)
				for held in cars_t:
					held.set_physics_process(false)  # hold still for the screenshot
				var pp: Vector2 = e[0] + fwd * (tc.distance_along() + 9.0) + right * (hw + 1.2)
				player.global_position = Vector3(pp.x, 0.6, pp.y)
				var look := tc.global_position - player.global_position
				player.face_yaw(atan2(-look.x, -look.z) + 0.25)

## The poses that set a scene up (a courier, a witness, cards, pigeons, a wall, cops, a
## tag). The patrol poses are run by cop_director.gd, given the pose by main.gd.
func run(dt: Node) -> void:
	var player: CharacterBody3D = dt.player
	var placed: Dictionary = dt._placed
	var pose = dt.switches.get("--pose")
	if pose in ["courier", "package"] and placed.has("courier"):
		# Stand on the sidewalk in front of the courier, a little to one side, facing him.
		# "package" also takes a run, to show the HUD timer and the arrow.
		var cs: Vector2 = placed.courier.get_meta("to_street")
		var cp: Vector3 = placed.courier.global_position
		var side := Vector3(-cs.y, 0, cs.x)
		player.global_position = cp + Vector3(cs.x, 0, cs.y) * 3.0 + side * 1.5 + Vector3(0, 0.5, 0)
		var look := cp - player.global_position
		player.face_yaw(atan2(-look.x, -look.z) - 0.35)
		if pose == "package":
			await dt.get_tree().create_timer(0.3).timeout
			placed.courier.use(player)  # talk
			placed.courier.use(player)  # take the run
	if pose == "order" and placed.has("courier"):
		await _pose_order(dt)
	if pose == "garage" and placed.has("garage"):
		var g: Node3D = placed.garage
		player.global_position = g.global_position + g.global_basis.z * 7.0 + g.global_basis.x * 2.0 + Vector3(0, 0.5, 0)
		var look_g := g.global_position + Vector3(0, 1.5, 0) - player.global_position
		player.face_yaw(atan2(-look_g.x, -look_g.z))
	if pose == "witness" and not placed.cars.is_empty():
		await _pose_witness(dt)
	if pose == "cards" and placed.has("cards"):
		await _pose_cards(dt)
	if pose in ["pigeons", "pigeons_fly"]:
		await _pose_pigeons(dt, pose == "pigeons_fly")
	if pose == "wall":
		stand_by_wall(dt)
	if pose in ["cop_alert", "manhunt"]:
		await _pose_cop_alert(dt, pose == "manhunt")
	if pose in ["tag", "tagged"]:
		await _pose_tag(dt, pose == "tagged")
	if pose == "pause_keys":
		await _pose_pause_keys(dt)
	if pose == "pause_unsaved":
		await _pose_pause_unsaved(dt)
	if pose == "ledger":
		await _pose_ledger(dt)
	if pose in ["upkeep", "for_sale", "protection"]:
		await _pose_income(dt, pose)
	if pose == "map":
		await _pose_map(dt)
	if pose in ["title", "title_confirm", "title_unreadable", "title_no_zones"]:
		_pose_title(dt, pose)
	if pose == "milestone":
		await _pose_milestone(dt)
	if pose == "stash":
		await _pose_stash(dt)
	if pose in ["anims", "moves"]:
		await _pose_anims(dt, pose == "moves")
	if str(pose).begins_with("wardrobe_"):
		await _pose_wardrobe(dt, str(pose).trim_prefix("wardrobe_"))
	if str(pose).begins_with("visit_"):
		await _pose_visit(dt, str(pose).trim_prefix("visit_"))
		return
	if str(pose).begins_with("creator_"):
		await _pose_creator(dt, str(pose).trim_prefix("creator_"))
	if pose == "brawl":
		await _pose_brawl(dt)
	if pose == "aim":
		await _pose_aim(dt)
	if pose == "fight":
		await _pose_fight(dt)
	if pose == "street_fight":
		await _pose_street_fight(dt)
	if pose == "turf":
		await _pose_turf(dt)
	if pose == "push":
		await _pose_push(dt)
	if pose in ["drive", "driver"]:
		await _pose_drive(dt)
	if pose == "driver":
		_look_at_driver(dt)
	if pose == "fast_drive":
		await _pose_fast_drive(dt)
	if pose == "chase":
		await _pose_chase(dt)
	if pose == "chase_drive":
		await _pose_chase_drive(dt)

## --pose=title: the title screen over its camera pan (main.gd opens it for this pose),
## with Continue and a sample run's summary, as a returning player sees it. Best with
## -Time dusk or night. The pose's run isn't saved, so the summary is made up here.
## --pose=title_confirm also opens New Empire's confirm panel, and --pose=title_unreadable
## shows it with a save that can't be opened, --pose=title_no_zones with the turf map missing.
func _pose_title(dt: Node, pose: String) -> void:
	var title = dt.get_parent().title
	if title == null:
		push_warning("--pose=title: no title screen")
		return
	if pose == "title_unreadable":
		title.set_unreadable(true)
		return
	if pose == "title_no_zones":
		title.set_notice(Strings.t("no_zones"))
		return
	title.set_save(true, title.summary_text({"cash": 1540, "stash": 800, "rep_level": 2, "businesses": 2,
		"blocks": 1, "elapsed": 2052.0}))
	if pose == "title_confirm":
		title.choose_new_empire()

## --pose=milestone: the "established" milestone's banner (and its toast) over the street,
## shown by the HUD as play shows it, held up long enough for the frame.
func _pose_milestone(dt: Node) -> void:
	await dt.get_tree().create_timer(0.3).timeout
	dt.hud.show_milestone("established", 30.0)

## --pose=stash: the HUD's top-right block at its fullest, to check it doesn't overlap:
## five-figure cash, money in the stash (the STASH line between the cash and the heat
## bar) and the heat at Wanted.
func _pose_stash(dt: Node) -> void:
	await dt.get_tree().create_timer(0.3).timeout
	GameState.add_cash(88888 - GameState.cash)
	GameState.stash = 12500
	GameState.stash_changed.emit(GameState.stash)
	GameState.heat = 60.0
	GameState.heat_changed.emit(GameState.heat)
	await dt.get_tree().create_timer(1.5).timeout  # the cash readout finishes counting
	_shoot(dt)

## --pose=chase: at the wheel, stopped on the drive pose's street while Hunted, a
## patrol car with its lights going right behind the car, the camera swung round in
## front to show both. Best with -Time night.
func _pose_chase(dt: Node) -> void:
	await _pose_drive(dt)
	var player: CharacterBody3D = dt.player
	var car: Node3D = player.get("vehicle")
	if car == null:
		return
	car.scripted = func(_c, _dl): return [0.0, 0.0, true]
	GameState.heat = 80.0
	GameState.heat_changed.emit(GameState.heat)
	var patrol := await _wait_for_patrol(dt)
	if patrol == null:
		push_warning("--pose=chase: no patrol car")
		return
	var f: Vector3 = car.global_basis.z
	f.y = 0.0
	f = f.normalized()
	var side: Vector3 = car.global_basis.x
	patrol.pinned = true
	patrol.global_transform = Transform3D(Basis(Vector3.UP, atan2(f.x, f.z) + 0.12),
		Vector3(car.global_position.x, 0.08, car.global_position.z) - f * 6.9 + side * 0.7)
	patrol.set_lights(true)
	var cam = player.get("_car_cam")
	if cam:
		cam.look(2.55, 0.12)
	await dt.get_tree().create_timer(0.5).timeout
	print("POSE chase patrol %.1f m behind, lights %s" % [patrol.global_position.distance_to(car.global_position), patrol.lights])
	_shoot(dt)

## --pose=chase_drive (for -Bench): the drive pose's lap in a Manhunt, with all three
## patrol cars out at once and the first one on the street behind the car. No cops on
## foot (the director is given no places), so the number prices the patrol cars.
func _pose_chase_drive(dt: Node) -> void:
	await _pose_drive(dt)
	var player: CharacterBody3D = dt.player
	var car: Node3D = player.get("vehicle")
	if car == null:
		return
	GameState.heat = 110.0
	GameState.heat_changed.emit(GameState.heat)
	var patrol := await _wait_for_patrol(dt)
	var director: Node = dt.get_parent().get("_cops")
	if patrol == null or director == null:
		push_warning("--pose=chase_drive: no patrol car")
		return
	var f: Vector3 = car.global_basis.z
	var back := car.global_position - Vector3(f.x, 0, f.z).normalized() * 30.0
	patrol.global_position = Vector3(back.x, 0.08, back.z)
	patrol.rotation.y = atan2(f.x, f.z)
	patrol.snap_to_road()
	director.places = null
	for c in dt.get_tree().get_nodes_in_group("cops"):
		c.queue_free()
	director._keep_extras()
	director._keep_extras()
	print("POSE chase_drive patrol cars %d" % director.patrol_cars().size())

## The director's patrol car, once it is on the streets (within a second or two).
static func _wait_for_patrol(dt: Node) -> Node3D:
	for i in 40:
		var ps := dt.get_tree().get_nodes_in_group("patrol")
		if not ps.is_empty():
			return ps[0]
		await dt.get_tree().create_timer(0.1).timeout
	return null

## --pose=drive (and -Bench -Pose drive): the player at the wheel on the longest wide
## street, a scripted driver taking the car along it at about 30 mph with the chase
## camera behind: a lap that runs well past the benchmark's 500 frames.
func _pose_drive(dt: Node) -> void:
	var player: CharacterBody3D = dt.player
	var tcars := dt.get_tree().get_nodes_in_group("traffic")
	if tcars.is_empty():
		return
	var network: Array = tcars[0].network
	# The wide street points nearest the middle of the map first, each way along, until
	# one has 400 m of street clear of buildings ahead (some mapped streets run into
	# one): the same lap every run, well clear of the map's edge.
	var DriveRoute := load("res://scripts/debug/drive_route.gd")
	var cands := []
	for st in network:
		if st.w < 12.0:
			continue
		for i in st.pts.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(Vector2.ZERO, st.pts[i], st.pts[i + 1])
			cands.append([q, (st.pts[i + 1] - st.pts[i]).normalized()])
	cands.sort_custom(func(a, b): return a[0].length() < b[0].length())
	var space := player.get_world_3d().direct_space_state
	var route := PackedVector2Array()
	for c in cands.slice(0, 24):
		for way in [c[1], -c[1]]:
			var r: PackedVector2Array = DriveRoute.along_streets(network, c[0], way, 900.0)
			if r.size() >= 2 and DriveRoute.clear_length(r, space) >= 400.0:
				route = r
				break
		if not route.is_empty():
			break
	if route.size() < 2:
		push_warning("--pose=drive: no clear street found")
		return
	var car: Node3D = load("res://scripts/vehicles/drivable_car.gd").new()
	var f := (route[1] - route[0]).normalized()
	car.transform = Transform3D(Basis(Vector3.UP, atan2(f.x, f.y)), Vector3(route[0].x, 0.02, route[0].y))
	tcars[0].get_parent().add_child(car)
	await dt.get_tree().physics_frame
	player.enter_car(car)
	var driver = DriveRoute.new()
	driver.route = route
	driver.cruise = 14.0
	car.scripted = func(c, dl): return driver.controls(c, dl)  # the lambda keeps the driver alive


## --pose=driver: the drive pose's car standing still, seen from close by its door, to check
## how whoever is at the wheel sits.
func _look_at_driver(dt: Node) -> void:
	var car: Node3D = dt.player.vehicle
	if car == null:
		return
	car.scripted = func(_c, _dl): return [0.0, 0.0, true]
	var cam := Camera3D.new()
	cam.fov = 45.0
	car.add_child(cam)
	cam.position = Vector3(2.6, 1.7, 1.9)
	cam.look_at(car.global_transform * Vector3(0.3, 0.8, 0.0))
	cam.make_current()

## --pose=fast_drive (for -Bench): at the wheel at top speed along the longest clear run of
## streets on the map, with the traffic gone, to see what crossing the city costs. bench.gd
## times the whole drive and its worst frame.
func _pose_fast_drive(dt: Node) -> void:
	var player: CharacterBody3D = dt.player
	var tcars := dt.get_tree().get_nodes_in_group("traffic")
	if tcars.is_empty():
		return
	var network: Array = tcars[0].network
	var city: Node = tcars[0].get_parent()
	var DriveRoute := load("res://scripts/debug/drive_route.gd")
	var space := player.get_world_3d().direct_space_state
	var route := PackedVector2Array()
	var best := 0.0
	for st in network:
		if st.w < 12.0:
			continue
		for way in [1, -1]:
			var a: Vector2 = st.pts[0 if way == 1 else -1]
			var b: Vector2 = st.pts[1 if way == 1 else -2]
			var r: PackedVector2Array = DriveRoute.along_streets(network, a, (b - a).normalized(), 1600.0)
			# As the crow flies too, so it doesn't pick one that turns round and round.
			var far := 0.0
			var clear: float = DriveRoute.clear_length(r, space)
			var gone := 0.0
			for i in r.size() - 1:
				gone += r[i].distance_to(r[i + 1])
				if gone <= clear:
					far = maxf(far, r[0].distance_to(r[i + 1]))
			if far > best:
				best = far
				route = r
	if route.size() < 2:
		return
	for c in tcars:
		c.queue_free()
	var car: Node3D = load("res://scripts/vehicles/drivable_car.gd").new()
	var f := (route[1] - route[0]).normalized()
	car.transform = Transform3D(Basis(Vector3.UP, atan2(f.x, f.y)), Vector3(route[0].x, 0.02, route[0].y))
	city.add_child(car)
	await dt.get_tree().physics_frame
	player.enter_car(car)
	var driver = DriveRoute.new()
	driver.route = route
	driver.cruise = car.MAX_SPEED
	car.scripted = func(c, dl): return driver.controls(c, dl)
	print("POSE fast_drive from %s, %.0f m clear as the crow flies" % [route[0].round(), best])

## --pose=turf: on the sidewalk in the rival crew's home zone, a few metres down from
## one of its corners, looking at the corner guys standing there (rep 0, so they leave
## the player be). For screenshots and for -Bench, to price a manned corner.
func _pose_turf(dt: Node) -> void:
	var turf = dt.get_parent().turf
	var zone := String(load("res://scripts/catalog/crews.gd").ALL[0].home_zone)
	if turf != null and not turf.crew_held(zone) and not turf.crew_zone_ids().is_empty():
		zone = turf.crew_zone_ids()[0]
	var spots: Array = turf.corner_spots(zone) if turf != null else []
	if spots.is_empty():
		print("POSE turf: no corner in ", zone)
		_shoot(dt)
		return
	var p = dt.player
	var corner: Vector2 = spots[0][0]
	var to_street: Vector2 = spots[0][1]
	var along := Vector2(-to_street.y, to_street.x)
	var stand := corner + along * 7.0
	if not dt.get_parent().can_stand_at(stand):
		stand = corner - along * 7.0
	p.global_position = Vector3(stand.x, 0.6, stand.y)
	var look := corner - stand + to_street * 0.8
	p.face_yaw(atan2(-look.x, -look.y))
	var made: int = turf.debug_refill(zone)
	await dt.get_tree().create_timer(1.2).timeout
	print("POSE turf zone=%s guys=%d in_crew=%s" % [zone, made, turf.in_crew_zone])
	_shoot(dt)

## --pose=push: a zone next to the crew's turf is made the player's, and the crew
## pushes on it: the player stands 8 m from the gather point, looking at the members
## squaring up, and can't be downed. For screenshots and for -Bench (a push is priced
## against street_fight).
func _pose_push(dt: Node) -> void:
	var main = dt.get_parent()
	var turf = main.turf
	var pushes = main.pushes
	var zone := ""
	var home := String(load("res://scripts/catalog/crews.gd").ALL[0].home_zone)
	for z in turf.zones.zones:
		if turf.owner_of(z.id) == "" and turf.crew_next_to(z.id) != "":
			if zone == "" or z.neighbors.has(home):
				zone = z.id
	if zone == "":
		print("POSE push: no zone borders the crew")
		_shoot(dt)
		return
	turf.add_control(zone, 100.0, &"pose")
	var p = dt.player
	p.health.max_hp = 1e9
	p.health.hp = 1e9
	var at: Vector2 = pushes.gather_point(zone)
	var stand := at
	for k in 16:
		var q: Vector2 = at + Vector2.RIGHT.rotated(TAU * k / 16.0) * 8.0
		if main.can_stand_at(q):
			stand = q
			break
	p.global_position = Vector3(stand.x, 0.6, stand.y)
	var look := at - stand
	p.face_yaw(atan2(-look.x, -look.y))
	await dt.get_tree().create_timer(0.3).timeout
	pushes.start_push(zone)
	await dt.get_tree().create_timer(1.0).timeout
	print("POSE push zone=%s members=%d fighters=%d street=%s" % [zone, pushes.standing().size(),
		dt.get_tree().get_nodes_in_group("fighters").size(), pushes.active.get("street", "")])
	_shoot(dt)

## --pose=fight: a rival with a bat mid-swing at the player, who has the guard up; the
## camera off to one side so both show.
func _pose_fight(dt: Node) -> void:
	await dt.get_tree().create_timer(0.5).timeout
	for g in ["pedestrians", "traffic"]:
		for n in dt.get_tree().get_nodes_in_group(g):
			if n.global_position.distance_to(dt.player.global_position) < 12.0:
				n.visible = false
				n.process_mode = Node.PROCESS_MODE_DISABLED
	var f := place_fighter(dt, 1.5, 3.0, {"hostile": true, "melee": "bat"})
	if f == null:
		print("POSE fight: no open ground")
		_shoot(dt)
		return
	f.set_physics_process(false)  # hold the frame: no brain, no steps
	var to: Vector3 = f.global_position - dt.player.global_position
	dt.player.face_yaw(atan2(-to.x, -to.z) + 1.0)  # look across the swing
	await dt.get_tree().create_timer(0.3).timeout
	dt.player.set_blocking(true)
	var model: Node3D = f._model
	if model:
		var ap := Art.anim_player(model)
		Art.play(model, &"swing_1", 1.0, 0.0)
		ap.seek(ap.get_animation(&"swing_1").length * 0.38, true)
		ap.pause()
	await dt.get_tree().create_timer(0.4).timeout
	print("POSE fight fighter=", f.state_name(), " blocking=", dt.player.blocking)
	_shoot(dt)
	dt.player.set_blocking(false)

## --pose=street_fight: the street pose with eight hostile fighters (two with handguns)
## around the player, who can't be downed: for -Bench, to price a brawl against the
## quiet street. Fighters spread over 5 to 14 m and come in.
func _pose_street_fight(dt: Node) -> void:
	var p = dt.player
	p.health.max_hp = 1e9
	p.health.hp = 1e9
	var made := 0
	for i in 8:
		var opts := {"hostile": true, "crew": "bench", "melee": ["", "bat", "knuckles"][i % 3],
			"gun": "handgun" if i % 4 == 3 else ""}
		if place_fighter(dt, 5.0 + i * 1.2, 5.0 + i * 1.2, opts, i / 8.0) != null:
			made += 1
	print("POSE street_fight fighters=", made)

## --pose=aim: the handgun raised over the shoulder at a training dummy 7 m off, locked
## on, so the aiming camera and the lock brackets show.
func _pose_aim(dt: Node) -> void:
	await dt.get_tree().create_timer(0.5).timeout
	for g in ["pedestrians", "traffic"]:
		for n in dt.get_tree().get_nodes_in_group(g):
			if n.global_position.distance_to(dt.player.global_position) < 15.0:
				n.visible = false
				n.process_mode = Node.PROCESS_MODE_DISABLED
	var dummy := place_dummy(dt, 7.0, 8.0)
	if dummy == null:
		print("POSE aim: no open ground")
		_shoot(dt)
		return
	dt.player.inventory.give("handgun")
	await dt.get_tree().create_timer(0.3).timeout
	Input.action_press("aim")
	await dt.get_tree().create_timer(0.8).timeout
	var hud = dt.get_tree().get_first_node_in_group("hud")
	print("POSE aim aiming=", dt.player.aiming, " locked=", dt.player.locked == dummy,
		" marker=", hud != null and hud.aim_reticle.showing_lock())
	_shoot(dt)
	Input.action_release("aim")

## --pose=brawl: the player mid-punch beside a training dummy, the camera off to one
## side so both show.
func _pose_brawl(dt: Node) -> void:
	await dt.get_tree().create_timer(0.5).timeout
	for g in ["pedestrians", "traffic"]:
		for n in dt.get_tree().get_nodes_in_group(g):
			if n.global_position.distance_to(dt.player.global_position) < 12.0:
				n.visible = false
				n.process_mode = Node.PROCESS_MODE_DISABLED
	var dummy := place_dummy(dt)
	if dummy == null:
		print("POSE brawl: no open ground")
		_shoot(dt)
		return
	var to: Vector3 = dummy.global_position - dt.player.global_position
	dt.player.face_yaw(atan2(-to.x, -to.z) + 0.9)  # look across the swing, not down its back
	await dt.get_tree().create_timer(0.4).timeout
	dt.player.attack()
	await dt.get_tree().create_timer(0.5).timeout
	dt.player.attack()
	await dt.get_tree().create_timer(0.18).timeout
	print("POSE brawl dummy_hp=", dummy.health.hp)
	_shoot(dt)

## --pose=anims: four people in a row ahead of the camera, frozen mid-punch, mid-swing,
## aiming a pistol and falling, to check the retargeted animations (assets/anims) read
## right: no T-pose, no twisted limbs, feet on the ground. --pose=moves shows four others:
## walking, running, sitting at a wheel and lying down, people from crowd.gd.
func _pose_anims(dt: Node, moves := false) -> void:
	await dt.get_tree().create_timer(0.5).timeout
	for g in ["pedestrians", "traffic"]:
		for n in dt.get_tree().get_nodes_in_group(g):
			n.visible = false
			n.process_mode = Node.PROCESS_MODE_DISABLED
	var cam: Camera3D = dt.get_viewport().get_camera_3d()
	var f := -cam.global_basis.z
	f = Vector3(f.x, 0, f.z).normalized()
	var right := Vector3(-f.z, 0, f.x)
	var space: PhysicsDirectSpaceState3D = dt.player.get_world_3d().direct_space_state
	var base: Vector3 = dt.player.global_position + f * 0.6
	dt.player.visible = false  # the camera stays behind where they stand
	# [clip, how far through it (0..1)]
	var shots := [["walk", 0.25], ["run", 0.25], ["sit_drive", 0.5], ["fall_ko", 1.0]] if moves \
		else [["punch_2", 0.45], ["swing_1", 0.3], ["pistol_aim", 0.5], ["fall_ko", 0.55]]
	var Look := load("res://scripts/look.gd")
	for i in shots.size():
		var guy: Node3D = Art.player(Look.DEFAULT) if not moves else load("res://scripts/crowd.gd").person(["Female_Adult_11", "Male_Adult_05", "Male_Adult_08", "Female_Adult_03"][i])
		dt.get_parent().add_child(guy)
		var at: Vector3 = base + right * (-1.8 + i * 1.2)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 3.0, at + Vector3.DOWN * 3.0, 1, [dt.player.get_rid()]))
		if not hit.is_empty():
			at.y = hit.position.y
		guy.global_position = at
		# Three-quarters on to the camera, alternately left and right, so the arms show.
		var facing := (-f).rotated(Vector3.UP, -1.0 if i % 2 == 0 else 1.0)
		guy.rotation.y = atan2(facing.x, facing.z)
		var ap := Art.anim_player(guy)
		Art.play(guy, shots[i][0], 1.0, 0.0)
		ap.seek(ap.get_animation(shots[i][0]).length * shots[i][1], true)
		ap.pause()
	print("POSE anims ", shots.map(func(s): return s[0]))
	await dt.get_tree().create_timer(0.4).timeout
	_shoot(dt)

## --pose=wardrobe_m1|m2|f1|f2: six people in a row who together wear half of the player's clothes and
## hair, on the body m or f, to see that every part fits. wardrobe_m1b shows them from behind.
const OUTFITS := [["top_tee 7a2f2b", "bot_shorts", "shoe_sneakers e8e4da", "short01"], ["top_long 2f5d62", "bot_leggings 232327", "shoe_black", "bob01"],
	["top_stripe", "bot_skirt", "shoe_leather", "long01"], ["top_jacket", "bot_jeans", "shoe_boots", "afro01"],
	["top_suit", "bot_slacks", "shoe_dress", "short02"], ["top_blouse", "bot_jeans 232327", "shoe_black", "ponytail01"],
	["top_slimtee d8c9a3", "bot_slacks", "shoe_sneakers 9a9a9a", "bob02"], ["all_denim", "shoe_boots", "braid01"],
	["all_overalls", "shoe_leather", "short03"], ["top_suit 6b2230", "bot_skirt 2f3d5d", "shoe_dress", "hat_fedora", "short04"],
	["top_stripe c08a2e", "bot_shorts 4d5b3a", "shoe_leather", ""], ["top_jacket 8a6a45", "bot_leggings 5d2a4a", "shoe_boots", "bob02"]]

func _pose_wardrobe(dt: Node, which: String) -> void:
	await dt.get_tree().create_timer(0.5).timeout
	for g in ["pedestrians", "traffic"]:
		for n in dt.get_tree().get_nodes_in_group(g):
			n.visible = false
			n.process_mode = Node.PROCESS_MODE_DISABLED
	var cam: Camera3D = dt.get_viewport().get_camera_3d()
	var f := -cam.global_basis.z
	f = Vector3(f.x, 0, f.z).normalized()
	var right := Vector3(-f.z, 0, f.x)
	dt.player.visible = false
	for i in 6:
		var n := i + (6 if "2" in which else 0)
		var look: Dictionary = load("res://scripts/look.gd").DEFAULT.duplicate(true)
		look.merge({"base": which[0], "height": 1.75, "skin": n % 9 + 1, "hair": OUTFITS[n][-1], "wear": {},
			"brow": ["01", "02", "03", "06", "09", "12"][i], "eyes": ["blue", "bluegreen", "brown", "green", "grey", "ice"][i],
			"hair_color": ["2a1c15", "6b4226", "b98a4a", "161212", "8a3a1c", "9a9a9a"][i]}, true)
		for w: String in OUTFITS[n].slice(0, -1):
			look.wear[w.get_slice("_", 0)] = [w.get_slice(" ", 0).get_slice("_", 1), w.get_slice(" ", 1) if " " in w else ""]
		var guy := Art.player(look)
		dt.get_parent().add_child(guy)
		guy.global_position = dt.player.global_position - Vector3(0, dt.player.global_position.y, 0) + right * (-1.75 + i * 0.7) + f * 1.0
		var facing := f if "b" in which else -f
		guy.rotation.y = atan2(facing.x, facing.z)
	var high := Camera3D.new()
	dt.get_parent().add_child(high)
	high.fov = 34
	high.look_at_from_position(dt.player.global_position * Vector3(1, 0, 1) - f * 2.9 + Vector3(0, 1.15, 0), dt.player.global_position * Vector3(1, 0, 1) + f + Vector3(0, 0.9, 0))
	high.make_current()
	await dt.get_tree().create_timer(0.4).timeout
	_shoot(dt)

## --pose=creator_street: the character creator on its block, and creator_shop: in the thrift
## shop there. creator_mirror, creator_build and creator_hair are the barber's pages, and
## creator_skin the pharmacy.
func _pose_creator(dt: Node, what: String) -> void:
	var main := dt.get_parent()
	GameState.on_title = true
	main.hud.visible = false
	main._hold_still()
	main._make_creator()
	main._open_creator()
	var creator: CanvasLayer = main.creator
	creator.enter({"shop": 2, "skin": 1}.get(what, 0)) if what != "street" else null
	if what in ["build", "hair"]:
		creator.show_tab(["face", "build", "hair"].find(what))
	await dt.get_tree().create_timer(1.5).timeout
	_shoot(dt)

## --pose=visit_barber and visit_thrift: a shop of the run, with a few new things on and the
## bill; visit_ask: the question before paying; visit_far: the shops on the creator's block;
## visit_free: an old save's one free visit; visit_door: the prompt outside.
func _pose_visit(dt: Node, what: String) -> void:
	var main := dt.get_parent()
	var doors: Array = dt._placed.shops
	var door: Node3D = doors[4] if what == "far" else doors[2] if what == "farbarber" else doors[0] if what in ["barber", "free", "door"] else doors[1]
	GameState.look_offered = what != "free"
	GameState.add_cash(100)
	dt.player.global_position = door.global_position + Vector3(0, 0.2, 0)
	main._tiles.watch(dt.player)
	await dt.get_tree().create_timer(0.4).timeout
	if what == "door":
		dt.player.face_yaw(door.rotation.y + 0.5)
		await dt.get_tree().create_timer(1.2).timeout
		_shoot(dt)
		return
	door.use(dt.player)
	var creator: CanvasLayer = main.creator
	if what != "free":
		creator.choose(0, 5 if door.kind == "barber" else 0)
		creator.choose(1, 7)
	if door.kind == "thrift":
		creator.choose(2, 2)
	if what == "ask":
		creator.start()
	await dt.get_tree().create_timer(1.5).timeout
	_shoot(dt)

## --pose=pause_keys: the pause menu open, to see that the keys list fits the screen.
func _pose_pause_keys(dt: Node) -> void:
	await dt.get_tree().create_timer(0.5).timeout
	var menu := dt.get_tree().get_first_node_in_group("pause_menu")
	if menu:
		menu.open()
		await dt.get_tree().process_frame
		await dt.get_tree().process_frame
		# Scroll the keys heading to the top, so every rebind row, the mouse labels and
		# Reset keys show (all of them fit at 1600x900; a smaller window shows less).
		var first: Control = menu._key_buttons.values()[0]
		var heading: Control = first.get_parent().get_parent().get_child(first.get_parent().get_index() - 1)
		menu._scroll.scroll_vertical += int(heading.global_position.y - menu._scroll.global_position.y)
	await dt.get_tree().create_timer(0.5).timeout
	_shoot(dt)

## --pose=pause_unsaved: the pause menu's three ways out as they read after a failed
## save, to see that the longer labels fit. Nothing is saved, or tried.
func _pose_pause_unsaved(dt: Node) -> void:
	await dt.get_tree().create_timer(0.5).timeout
	var menu := dt.get_tree().get_first_node_in_group("pause_menu")
	if menu:
		menu.open()
		menu._new_run.text = Strings.t("pause_new_run_save_failed")
		menu._quit_title.text = Strings.t("pause_save_failed")
		menu._quit.text = Strings.t("pause_save_failed")
		menu._quit.grab_focus.call_deferred()  # scrolls to it
	await dt.get_tree().create_timer(0.5).timeout
	_shoot(dt)

## --pose=ledger: the pause menu open on the ledger tab, with something in every
## section: the bodega at level 2 and the laundromat owned with money in their registers,
## the bodega's zone held, a zone next to the crew held and under a push, protection
## waiting, and some cash and stash.
func _pose_ledger(dt: Node) -> void:
	var placed: Dictionary = dt._placed
	var main = dt.get_parent()
	var turf = main.turf
	await dt.get_tree().create_timer(0.3).timeout
	for key in ["bodega", "laundromat"]:
		var b = placed.get(key)
		if b != null:
			b.restore(true, 0)
			GameState.add_business(b.id)
	var bodega = placed.get("bodega")
	if bodega != null:
		GameState.add_cash(bodega.upgrade_cost())
		bodega.upgrade()
		bodega.register = 140
		var bz: String = turf.zone_at(Vector2(bodega.global_position.x, bodega.global_position.z))
		turf.add_control(bz, 100.0, &"pose")
	if placed.get("laundromat") != null:
		GameState.bills["laundromat"] = {"owed": 72, "day": 0}  # a short day: it still owes
	var pushed := ""
	for z in turf.zones.zones:
		if turf.owner_of(z.id) == "" and turf.crew_next_to(z.id) != "":
			pushed = z.id
			break
	if pushed != "":
		turf.add_control(pushed, 100.0, &"pose")
		dt.player.health.max_hp = 1e9
		dt.player.health.hp = 1e9
		main.pushes.start_push(pushed)
	for id in GameState.turf:
		if turf.owner_of(id) == "player":
			GameState.protection[id] = 40
	GameState.add_cash(340 - GameState.cash)
	GameState.stash = 1200
	GameState.stash_changed.emit(GameState.stash)
	await dt.get_tree().create_timer(1.2).timeout  # the HUD's cash readout finishes counting
	var menu := dt.get_tree().get_first_node_in_group("pause_menu")
	if menu:
		menu.open()
		menu.show_ledger()
	print("POSE ledger push=%s rows=%d" % [pushed, menu.ledger.get_child_count() if menu else 0])
	await dt.get_tree().create_timer(0.5).timeout
	_shoot(dt)

## --pose=upkeep: at the door of your bodega as a day ends with little in its register, with
## the longest prompt it has (upkeep owed, heat, an upgrade, both stash lines), the day's
## line, and the notice an old save opens with. --pose=for_sale: the same door before you
## buy it. --pose=protection: at an empty protection point.
func _pose_income(dt: Node, pose: String) -> void:
	var player: CharacterBody3D = dt.player
	var at: Node3D = dt._placed.bodega
	var turf = dt.get_parent().turf
	await dt.get_tree().create_timer(0.3).timeout
	GameState.add_cash(700 - GameState.cash)
	if pose == "protection":
		var zone: String = turf.zone_at(Vector2(at.global_position.x, at.global_position.z))
		turf.add_control(zone, 100.0, &"pose")
		at = dt.get_parent().pushes.points[zone]
	elif pose == "upkeep":
		at.restore(true, 40)
		GameState.add_business("bodega")
		GameState.stash = 1200
		GameState.stash_changed.emit(GameState.stash)
		GameState.add_heat(20.0)
	var out := at.global_basis.z
	player.global_position = at.global_position + out * 1.2 + Vector3(0, 0.5, 0)
	player.face_yaw(atan2(out.x, out.z))
	await dt.get_tree().create_timer(1.2).timeout
	if pose == "upkeep":
		dt.hud.show_toast(preload("res://scripts/save_game.gd").GROWN_NOTICE, 9.0)
		GameState.elapsed += 480.0
	await dt.get_tree().create_timer(0.5).timeout
	_shoot(dt)

## --pose=map: the map screen open over the whole neighbourhood, with something for
## every mark: the bodega owned and its zone held (protection waiting there), a push on
## a zone next to the crew, Lenny's package run on, and a waypoint set on the map.
func _pose_map(dt: Node) -> void:
	var placed: Dictionary = dt._placed
	var main = dt.get_parent()
	var turf = main.turf
	await dt.get_tree().create_timer(0.3).timeout
	var bodega = placed.get("bodega")
	if bodega != null:
		bodega.restore(true, 0)
		GameState.add_business(bodega.id)
		turf.add_control(turf.zone_at(Vector2(bodega.global_position.x, bodega.global_position.z)), 100.0, &"pose")
	var pushed := ""
	for z in turf.zones.zones:
		if turf.owner_of(z.id) == "" and turf.crew_next_to(z.id) != "":
			pushed = z.id
			break
	if pushed != "":
		turf.add_control(pushed, 100.0, &"pose")
		dt.player.health.max_hp = 1e9
		dt.player.health.hp = 1e9
		main.pushes.start_push(pushed)
	for id in GameState.turf:
		if turf.owner_of(id) == "player":
			GameState.protection[id] = 50
	var courier = placed.get("courier")
	if courier != null:
		courier.use(dt.player)  # talk
		courier.use(dt.player)  # take the run
	var screen = dt.get_tree().get_first_node_in_group("map_screen")
	var wp = dt.get_tree().get_first_node_in_group("waypoint")
	await dt.get_tree().create_timer(0.5).timeout
	if screen == null or wp == null:
		print("POSE map: no map screen")
		_shoot(dt)
		return
	var me := Vector2(dt.player.global_position.x, dt.player.global_position.z)
	var goal: Vector2 = screen.view.bounds.get_center().lerp(me, 0.3) + Vector2(160, -90)
	wp.set_map_target(goal)
	screen.open()
	var b: Rect2 = screen.view.bounds
	screen.view.center = b.get_center()
	screen.view.px_per_m = clampf(minf(screen.view.size.x / b.size.x, (screen.view.size.y - 80.0) / b.size.y), screen.MIN_ZOOM, screen.MAX_ZOOM)
	print("POSE map push=%s job=%s waypoint=%s zoom=%.2f" % [pushed, GameState.job.get("id", ""), goal, screen.view.px_per_m])
	await dt.get_tree().create_timer(0.6).timeout
	_shoot(dt)

## --pose=witness: park a car beside the nearest walker, break in, and catch them running off.
func _pose_witness(dt: Node) -> void:
	var player: CharacterBody3D = dt.player
	var w: Node3D = null
	for ped in dt.get_tree().get_nodes_in_group("pedestrians"):
		if w == null or ped.global_position.distance_to(player.global_position) < w.global_position.distance_to(player.global_position):
			w = ped
	if w:
		var fwd: Vector2 = w.segment_dir()
		var to_road: Vector3 = Vector3(fwd.y, 0, -fwd.x) * w.side  # back across the curb
		var along := Vector3(fwd.x, 0, fwd.y)
		var car = dt._placed.cars[0]
		car.alarm = false
		car.global_position = w.global_position + to_road * 3.2 + along * 2.0
		car.rotation.y = atan2(fwd.x, fwd.y)
		player.global_position = car.global_position + to_road * 2.0 - along * 1.0 + Vector3(0, 0.5, 0)
		var look := w.global_position - player.global_position
		player.face_yaw(atan2(-look.x, -look.z) + 0.35)
		await dt.get_tree().create_timer(0.6).timeout
		car.use(player)
		await dt.get_tree().create_timer(0.9).timeout
		_shoot(dt)

## --pose=cards: win some cash, then sit down at the table with the timing game up.
func _pose_cards(dt: Node) -> void:
	var player: CharacterBody3D = dt.player
	var cards: Node3D = dt._placed.cards
	GameState.add_cash(410)
	GameState.add_heat(30)
	var ts: Vector2 = cards.get_meta("to_street")
	var tp: Vector3 = cards.global_position
	var along := Vector3(-ts.y, 0, ts.x)
	player.global_position = tp + Vector3(ts.x, 0, ts.y) * 1.2 + along * 1.6 + Vector3(0, 0.5, 0)
	# Camera behind the player, turned so the table sits left of the player on screen.
	var look := tp - player.global_position
	player.face_yaw(atan2(-look.x, -look.z) - 0.55)
	await dt.get_tree().create_timer(0.3).timeout
	cards.use(player)
	await dt.get_tree().create_timer(0.8).timeout
	_shoot(dt)

## --pose=cop_alert: Wanted, one cop at your shoulder partway through an arrest and
## another close behind the camera, to show the HUD's warning (#62). --pose=manhunt:
## the same, then the heat raised to a cooling Manhunt, to check the longest heat label.
func _pose_cop_alert(dt: Node, manhunt := false) -> void:
	var player: CharacterBody3D = dt.player
	GameState.heat = 60.0
	GameState.heat_changed.emit(GameState.heat)
	var cam: Camera3D = dt.get_viewport().get_camera_3d()
	var f := -cam.global_basis.z
	f = Vector3(f.x, 0, f.z).normalized()
	var right := Vector3(-f.z, 0, f.x)
	var Cop: GDScript = load("res://scripts/cop.gd")
	var near: CharacterBody3D = Cop.new()
	dt.get_parent().add_child(near)
	near.target = player
	near.global_position = player.global_position + right * 1.3 + f * 0.4
	var behind: CharacterBody3D = Cop.new()
	dt.get_parent().add_child(behind)
	behind.target = player
	behind.global_position = player.global_position - f * 12.0 - right * 4.0
	await dt.get_tree().create_timer(0.25).timeout
	near.set_catch_fraction(0.55)
	if manhunt:
		GameState.heat = 110.0  # set directly, so no crime clock starts: it reads as cooling
		GameState.heat_changed.emit(GameState.heat)
	await dt.get_tree().create_timer(0.15).timeout
	var hud := dt.get_tree().get_first_node_in_group("hud")
	print("POSE cop_alert markers=%d catch=%.2f behind=%s" % [hud.cop_alert.marker_count(), hud.cop_alert.catch_progress(), behind.global_position])
	_shoot(dt)

## --pose=pigeons: a few metres down the sidewalk from the nearest flock, looking at
## it. --pose=pigeons_fly: the same flock, caught taking off.
func _pose_pigeons(dt: Node, fly: bool) -> void:
	var player: CharacterBody3D = dt.player
	var birds = dt.get_tree().get_first_node_in_group("pigeons")
	if birds == null or birds.flocks.is_empty():
		return
	for c in dt.get_tree().get_nodes_in_group("traffic"):
		c.set_physics_process(false)  # hold still, so no car scares them first
	var pxz := Vector2(player.global_position.x, player.global_position.z)
	var f = birds.flocks[0]
	for fl in birds.flocks:
		if fl.c.distance_to(pxz) < f.c.distance_to(pxz):
			f = fl
	var to_road: Vector2 = Vector2(-f.dir.y, f.dir.x)
	if not dt._places.on_road(f.c + to_road * 4.0, 0.0):
		to_road = -to_road
	var stand: Vector2 = f.c + f.dir * 3.5 + to_road * 1.2
	player.global_position = Vector3(stand.x, 0.6, stand.y)
	var look: Vector2 = f.c - stand
	player.face_yaw(atan2(-look.x, -look.y) - 0.45)  # the flock just right of the player
	if fly:
		await dt.get_tree().create_timer(0.8).timeout
		birds.scatter(f, stand, "pose")
		await dt.get_tree().create_timer(0.45).timeout
		_shoot(dt)

## --pose=tag: in front of the tag spot nearest the start, spraying, caught partway
## with the HUD's bar up. --pose=tagged: the same gate with the tag finished.
func _pose_tag(dt: Node, done: bool) -> void:
	var player: CharacterBody3D = dt.player
	var spots: Array = dt._placed.get("tags", [])
	if spots.is_empty():
		return
	var spot: Node3D = spots[0]
	for s in spots:
		if s.global_position.distance_to(player.global_position) < spot.global_position.distance_to(player.global_position):
			spot = s
	var ts: Vector2 = spot.get_meta("to_street")
	var out := Vector3(ts.x, 0, ts.y)
	var side := Vector3(-ts.y, 0, ts.x)
	player.global_position = spot.global_position + out * 1.6 + side * 1.4 + Vector3(0, 0.5, 0)
	var look: Vector3 = spot.global_position - out * spot.STAND - player.global_position
	player.face_yaw(atan2(-look.x, -look.z) + 0.3)
	await dt.get_tree().create_timer(0.3).timeout
	if done:
		spot.finish()
	else:
		spot.use(player)
		while spot.spraying() and spot.progress < 0.55:  # from the walk up to the gate on
			await dt.get_tree().process_frame
	if done:
		await dt.get_tree().create_timer(0.8).timeout
	_shoot(dt)

## Lenny's special order taken (rep level 1), standing on the sidewalk by the orange
## truck it put at the curb, looking at it.
func _pose_order(dt: Node) -> void:
	var player: CharacterBody3D = dt.player
	var placed: Dictionary = dt._placed
	GameState.rep = GameState.RepCatalog.LEVELS[1]
	GameState.rep_changed.emit(GameState.rep)
	player.global_position = placed.courier.global_position + Vector3(0, 0.5, 0)
	await dt.get_tree().create_timer(0.3).timeout
	placed.courier.use(player)  # talk
	placed.courier.use(player)  # take the special order
	var jobs = placed.get("jobs")
	if jobs == null or jobs.spawned.is_empty():
		return
	var car: Node3D = jobs.spawned[0]
	var along: Vector3 = car.global_basis.z
	var q: Vector2 = dt.get_parent().foot_spot_near(Vector2(car.global_position.x, car.global_position.z) + Vector2(along.x, along.z) * 8.0)
	player.global_position = Vector3(q.x, 0.5, q.y)
	var look := car.global_position - player.global_position
	player.face_yaw(atan2(-look.x, -look.z))
