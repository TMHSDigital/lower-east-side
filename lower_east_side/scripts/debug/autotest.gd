extends RefCounted
## --autotest: plays through the loop headless, one section per system, each a
## sequence of `_check`s on the debug_tools.gd node that runs it. Reaches the game
## through dt._placed, dt.player, dt._places and public methods only.
##
## The sections are grouped into parts, so --autotest=<part> can run one alone.
## tools/test.ps1 reads PARTS from this file (keep it on one line), and CI's matrix
## (.github/workflows/tests.yml) lists the same names.
##
## The wait for the first cop in _cops() comes from commit 12f7f20 by GitHub user flaviomartil, under the
## Apache License 2.0 (LICENSE-APACHE-2.0.txt). Changed since by TMHSDigital.

const PARTS: Array[String] = ["core", "city"]

const Outline := preload("res://scripts/world/outline.gd")
const PlaceCatalog := preload("res://scripts/catalog/places.gd")
const WorldData := preload("res://scripts/world/world_data.gd")
const Poses := preload("res://scripts/debug/poses.gd")
const StreetRules := preload("res://scripts/street_rules.gd")
const CrewCatalog := preload("res://scripts/catalog/crews.gd")
const Turf := preload("res://scripts/world/turf.gd")
const Damage := preload("res://scripts/combat/damage.gd")
const Pushes := preload("res://scripts/world/pushes.gd")
const Upkeep := preload("res://scripts/world/upkeep.gd")
const DayNight := preload("res://scripts/day_night.gd")
const DriveRoute := preload("res://scripts/debug/drive_route.gd")
const HELD_UP := 40  # seconds the drive to the bridge may stand still at a time (26 s at most in 48 drives)
const GET_ON := 60  # seconds in which the drive has to get at least GET_ON_M further: no circling, no creeping
const GET_ON_M := 40.0  # metres
const DRIVE_MAX := 360  # seconds of the game, 180 of the clock: behind the slowest traffic all the way it takes about 300,
# and the rest of the city part about 75, of the 300 the clock allows in .github/workflows/tests.yml
const HELD_UP_LONG := 10  # and from here on it says so
const EnterExit := preload("res://scripts/vehicles/enter_exit.gd")
const Waterfront := preload("res://scripts/world/waterfront.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")
const Pursuit := preload("res://scripts/vehicles/pursuit.gd")
const MilestoneCatalog := preload("res://scripts/catalog/milestones.gd")
const JobCatalog := preload("res://scripts/catalog/jobs.gd")

## A walker punched in _bystanders stands at least this far from every business, so the
## player behind it is out of the business's use area (2.2 m) and isn't laying low.
const BUSINESS_CLEAR := 6.0
## ...and at least this far from every other walker, so none is within a punch's reach
## (fists 1.4 m, plus the 0.8 m turn-to) of where the player stands behind it.
const WALKER_CLEAR := 5.0
## The sprint in _pigeons runs from this far before the flock to this far past it...
const SPRINT_HALF := 8.0
## ...with every other flock at least this far from its line.
const SPRINT_CLEAR := 15.0

var dt: Node  # debug_tools.gd
var _p: CharacterBody3D  # the player
var _tree: SceneTree
var _tcars: Array  # traffic at the start, to see it drive
var _t0: Array
var _turns0: Array
var _peds: Array  # walkers at the start, to see them walk
var _p0: Array
var _laundromat  # null if the run has none
var _taken_zone := ""  # the crew zone the turf section took, for the pushes section

## Logs a step and remembers it, so the watchdog can say where a stalled run stopped.
func _log(msg) -> void:
	dt._step = str(msg)
	print("AUTOTEST ", msg, " | cash=", GameState.cash, " heat=", snappedf(GameState.heat, 0.1))

## Runs these parts (names from PARTS) in turn, then ends the run.
func run(debug_tools: Node, parts: Array[String]) -> void:
	dt = debug_tools
	_p = dt.player
	_tree = dt.get_tree()
	load("res://scripts/vehicles/tires.gd").luck = 1.0  # no tire bursts by chance
	for part in parts:
		_log("start of part " + part)
		match part:
			"core":
				await _core()
			"city":
				await _city()
			_:
				dt._check(false, "the %s part has steps to run" % part)
	dt._finish_autotest()

## The M0 and M1 systems: hustles, businesses, cops, turf, driving and jobs.
func _core() -> void:
	if not await _placement():
		return
	await _by_day(_cars_and_fence)
	await _cards_and_dice()
	await _by_day(_cops)
	await _by_day(_bodega)
	await _laundromat_buy()
	_traffic_and_walkers()
	await _milestones()
	await _pizzeria()
	await _stash()
	await _upkeep()
	await _night()
	await _courier()
	await _pickpocket()
	await _by_day(_tags)
	await _camera_by_wall()
	await _by_day(_witnesses)
	await _lamps()
	await _pigeons()
	await _outcomes()
	await _melee()
	await _gun()
	await _fighter()
	await _by_day(_bystanders)
	await _cops_fight()
	await _turf()
	await _pushes()
	await _driving()
	await _pursuit()
	await _jobs()
	await _map()
	await _edge()
	_milestones_once()
	# #100: no street leads a car into a building, so none had to be moved out of one.
	var rescues: int = load("res://scripts/vehicles/drivable_car.gd").rescues
	dt._check(rescues == 0, "no car had to be rescued from inside a building (%d were)" % rescues)

const SUN_OUT := 10.0  # seconds into the first day: broad daylight, and the clouds are open

## Runs a section whose checks count on daylight (a crime draws less heat after dark) in the
## morning, however late a slow machine has made it. Then the clock goes on from where it was.
func _by_day(section: Callable) -> void:
	var clock := GameState.elapsed
	var morning := Upkeep.day(clock) * DayNight.CYCLE + SUN_OUT
	await _set_clock(morning)
	await section.call()
	await _set_clock(clock + maxf(GameState.elapsed - morning, 0.0))

## Sets the time of the run and lets the light follow.
func _set_clock(to: float) -> void:
	GameState.elapsed = to
	await _tree.process_frame
	await _tree.process_frame

## The city past the first blocks: down the FDR and South St by car, into the railing, and
## over a footbridge to the river. Two seconds of the game go by in each second, in the same
## small steps, so there is time for the whole way.
func _city() -> void:
	Engine.physics_ticks_per_second = 120
	Engine.time_scale = 2.0
	dt._calm_down()
	await _shops()
	await _down_the_drive()
	await _into_the_railing()
	await _over_a_footbridge()
	await _far_corners()
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	dt._check(DrivableCar.rescues == 0, "no car had to be rescued from inside a building (%d were)" % DrivableCar.rescues)

## Into a barber and a thrift shop on foot, as the player would: closed while Wanted, the world
## still while inside, out without paying, and out with something bought.
func _shops() -> void:
	var main: Node = dt.get_parent()
	var doors: Array = dt._placed.get("shops", [])
	dt._check(doors.size() == 5, "five shops have a door (%d)" % doors.size())
	GameState.look_offered = true
	var was := {"cash": GameState.cash, "look": GameState.look.duplicate(true)}
	for door in doors.slice(0, 2):
		GameState.cash = 100
		GameState.heat = 60.0
		_p.global_position = door.global_position + Vector3(0, 0.3, 0)
		for i in 10:
			await _tree.physics_frame
		dt._check(_p.nearest_interactable() == door, "the player is at the %s's door" % door.kind)
		door.use(_p)
		dt._check(main.creator == null, "it is closed while Wanted: %s" % door.prompt(_p))
		dt._calm_down()
		door.use(_p)
		var inside: CanvasLayer = main.creator
		dt._check(inside != null and _tree.paused and inside.place == door.kind, "and open again when calm: %s" % door.prompt(_p))
		if inside == null:
			continue
		var clock := GameState.elapsed
		for i in 20:
			await _tree.process_frame
		dt._check(GameState.elapsed == clock and not _p.visible, "the world stands still inside")
		var line: Dictionary = inside.rows()[0]
		var things: Array = ["short01", "bob01"] if door.kind == "barber" else ["tee", "stripe"]
		inside.choose(0, inside.Choices.options(line, inside.look).find(things[0]))
		inside.reply(2)
		await _tree.process_frame
		dt._check(main.creator == null and not _tree.paused and GameState.cash == 100 and _p._look == was.look and _p.visible, "out again as before, nothing paid")
		door.use(_p)
		inside = main.creator
		inside.choose(0, inside.Choices.options(line, inside.look).find(things[0]))
		inside.start()
		dt._check(GameState.cash == 100 and inside.asking, "Buy asks before it takes the money")
		inside.reply(0)
		await _tree.process_frame
		dt._check(main.creator == null and GameState.cash == 85 and _p._look == GameState.look and GameState.look != was.look, "bought for $15, and worn (%d)" % GameState.cash)
		was.look = GameState.look.duplicate(true)
	GameState.cash = was.cash
	_log("shops done")

const STEPS := 60  # physics steps in a second of the game, whatever the clock does

## A car for the player at `at`, facing `way`, with them at the wheel.
func _at_the_wheel(at: Vector2, way: Vector2) -> Node3D:
	var car: Node3D = DrivableCar.new()
	car.transform = Transform3D(Basis(Vector3.UP, atan2(way.x, way.y)), Vector3(at.x, 0.05, at.y))
	_p.get_parent().add_child(car)
	_p.global_position = car.global_position + Vector3(0, 0.5, 0)
	await _tree.physics_frame
	dt._check(_p.enter_car(car), "the player is at the wheel at %s" % at.round())
	return car

## From Houston St to the Brooklyn Bridge, on what a car can drive.
func _down_the_drive() -> void:
	var tcars := _tree.get_nodes_in_group("traffic")
	var network: Array = tcars[0].network
	var route := DriveRoute.between(network, Vector2(1006, 137), Vector2(-894, 1101))
	dt._check(_route_len(route) > 2000.0, "there is a way by road from Houston St to the Brooklyn Bridge (%.0f m)" % _route_len(route))
	if route.size() < 2:
		return
	var car := await _at_the_wheel(route[0], (route[1] - route[0]).normalized())
	var driver := DriveRoute.new()
	driver.route = route
	var fast: Array = network.filter(func(tp): return tp.fast)
	car.scripted = func(c, dl): return driver.controls(c, dl)
	var steps := 0
	var top := 0.0
	var on_drive := 0
	var still := 0
	var longest := 0
	var stood := 0
	var held_at := Vector2.ZERO
	var marks := []  # how far along it was, each second
	var least := INF  # the least it got on in GET_ON seconds
	var least_at := Vector2.ZERO
	# Traffic decides how long it takes (145 s on empty streets, 160 to 250 behind other cars), so
	# what counts is that it always gets on. It ends as soon as it doesn't.
	while not driver.done and steps < DRIVE_MAX * STEPS and longest <= HELD_UP * STEPS and least >= GET_ON_M and _p.in_vehicle() and not car.is_wrecked():
		var at := _xz(car)
		var here := false
		if steps % STEPS == 0:
			marks.append(driver.behind(at))
			var on: float = marks[-1] - marks[-1 - GET_ON] if marks.size() > GET_ON else INF
			if on < least and _route_len(route) - marks[-1] > 30.0:
				least = on
				least_at = at
		if steps % 10 == 0:
			for tp in fast:
				for i in tp.pts.size() - 1:
					here = here or Geometry2D.get_closest_point_to_segment(at, tp.pts[i], tp.pts[i + 1]).distance_to(at) < tp.w * 0.5
			driver.cruise = 24.0 if here else 16.0
			on_drive += 10 if here else 0
		top = maxf(top, car.speed)
		still = still + 1 if absf(car.speed) < 0.5 else 0
		stood += 1 if still > 0 else 0
		if still > longest:
			longest = still
			held_at = at
		await _tree.physics_frame
		steps += 1
	_log("Houston St to the Brooklyn Bridge: %.0f m in %d s, %d s of it on the FDR, up to %.0f m/s, held up %d s at most (at %s) and standing %d s in all, at least %.0f m on in any %d s, health %.0f" % [car.odometer, steps / STEPS, on_drive / STEPS, top, longest / STEPS, held_at.round(), stood / STEPS, least, GET_ON, car.health])
	if longest > HELD_UP_LONG * STEPS:
		print("WARNING: the drive to the Brooklyn Bridge was held up for %d s at %s (no failure below %d s)" % [longest / STEPS, held_at.round(), HELD_UP])
	dt._check(driver.done, "the player drives from Houston St to the Brooklyn Bridge (at %s after %d s)" % [_xz(car).round(), steps / STEPS])
	dt._check(longest <= HELD_UP * STEPS, "and is nowhere held up for long (%d s at %s)" % [longest / STEPS, held_at.round()])
	dt._check(least >= GET_ON_M, "and always gets on (%.0f m in %d s at %s)" % [least, GET_ON, least_at.round()])
	dt._check(on_drive > 20 * STEPS and top > 18.0, "by the FDR (%d s on it, up to %.0f m/s)" % [on_drive / STEPS, top])
	dt._check(not car.is_wrecked(), "with the car in one piece (health %.0f)" % car.health)
	dt._check(_xz(car).distance_to(Vector2(-894, 1101)) < 25.0, "and stands under the bridge (%s)" % _xz(car).round())
	_p.exit_car()
	car.queue_free()
	await _tree.physics_frame

## Flat out at the railing, straight on and at a slant: the car stays on land.
func _into_the_railing() -> void:
	for turn in [0.0, 0.7]:
		var on := Outline.SHORE[2].lerp(Outline.SHORE[3], 0.5)
		var out := (Outline.SHORE[3] - Outline.SHORE[2]).normalized().orthogonal()
		var way := out.rotated(turn)
		var car := await _at_the_wheel(on - way * 16.0, way)
		var hit := 0.0
		car.scripted = func(_c, _dl): return [1.0, 0.0, false]
		car.velocity = Vector3(way.x, 0, way.y) * 28.0
		car.speed = 28.0
		var far := INF
		for i in 4 * STEPS:
			hit = maxf(hit, car.speed)
			await _tree.physics_frame
			far = minf(far, (on - _xz(car)).dot(out))
			if car.is_wrecked():
				break
		dt._check(hit > 26.0, "a car goes at the railing at %.0f m/s" % hit)
		dt._check(far > 0.5 and Outline.contains(_xz(car)) and not Waterfront.is_wet(_xz(car)) and absf(car.global_position.y) < 1.0,
			"and stays on land (never nearer the edge than %.1f m, at y %.1f)" % [far, car.global_position.y])
		if _p.in_vehicle():
			_p.exit_car()
		await _tree.physics_frame
		dt._check(not _p.in_vehicle() and Outline.contains(_xz(_p)) and not Waterfront.is_wet(_xz(_p)), "its driver gets out on the promenade")
		car.queue_free()
		await _tree.physics_frame

## On foot, keys and all, over the FDR to the promenade.
func _over_a_footbridge() -> void:
	var line: Array = Waterfront.Data.FOOTBRIDGES[1]
	var before: Vector2 = line[0] + (line[0] - line[1]).normalized() * 4.0
	var on := Waterfront.nearest_shore(line[3])
	var stops: Array = [line[0], line[1], line[2], line[3], on.move_toward(line[3], 3.0)]
	_p.global_position = Vector3(before.x, 0.3, before.y)
	await _tree.physics_frame
	var steps := 0
	var high := 0.0
	Input.action_press("move_forward")
	for stop: Vector2 in stops:
		while _xz(_p).distance_to(stop) > 0.8 and steps < 90 * STEPS:
			var way := stop - _xz(_p)
			_p.face_yaw(atan2(-way.x, -way.y))
			await _tree.physics_frame
			steps += 1
			high = maxf(high, _p.global_position.y)
	Input.action_release("move_forward")
	_log("over a footbridge in %d s, up to %.1f m" % [steps / STEPS, high])
	dt._check(high > 5.0 and _xz(_p).distance_to(stops[-1]) < 1.0 and absf(_p.global_position.y) < 0.4,
		"the player walks over a footbridge to the promenade (at %s after %d s, up to %.1f m)" % [_p.global_position, steps / STEPS, high])

## Wherever the player goes there is traffic: twenty seconds after they turn up in a far corner
## of the map, at least half the cars are there too.
func _far_corners() -> void:
	for corner: Vector2 in [Vector2(-470, -540), Vector2(1100, 20), Vector2(840, 840), Vector2(-1140, 1000)]:
		var foot: Vector2 = dt.get_parent().foot_spot_near(corner)
		_p.global_position = Vector3(foot.x, 0.3, foot.y)
		for i in 20 * STEPS:
			await _tree.physics_frame
		var at := _xz(_p)
		var gaps := _tree.get_nodes_in_group("traffic").filter(func(c): return not c.is_in_group("patrol")).map(func(c): return roundi(_xz(c).distance_to(at)))
		gaps.sort()
		_log("traffic round %s: %s m off" % [at.round(), gaps])
		dt._check(at.distance_to(corner) < 120.0 and gaps.filter(func(d): return d <= 200).size() >= 4, "after 20 s at %s at least 4 traffic cars are within 200 m (%s)" % [at.round(), gaps])

## The map's edge (world/outline.gd): put out in the river, or north of Houston St, the
## player is back inside at the next step, on the ground: from the river, on the promenade
## behind the railing.
func _edge() -> void:
	var p := _p
	var back := p.global_position
	for out in [Vector2(700, 1100), Vector2(-300, -700), Vector2(-1150, 700)]:
		p.global_position = Vector3(out.x, 0.6, out.y)
		for i in 4:
			await _tree.physics_frame
		for i in 2:  # the city comes up with a picture; a slow machine takes all those steps before one
			await _tree.process_frame
		var at := Vector2(p.global_position.x, p.global_position.z)
		var river := Waterfront.is_wet(out)
		dt._check(Outline.contains(at) and at.distance_to(Outline.nearest_inside(out)) < (8.0 if river else 3.0) and not (river and Waterfront.past_railing(at)) and p.global_position.y > -0.5,
			"nobody gets off the map at %s (held at %s)" % [out, p.global_position])
		dt._check(dt.get_parent()._tiles.live_at(at), "and the city there is up in full")
	p.global_position = back
	await _tree.physics_frame

## The walkers and every catalog place: the fixed world is chosen so they all fit.
## Returns false if a place is missing, which ends the run.
func _placement() -> bool:
	_tcars = _tree.get_nodes_in_group("traffic")
	_t0 = _tcars.map(func(c): return c.global_position)
	_turns0 = _tcars.map(func(c): return c.path)
	_peds = _tree.get_nodes_in_group("pedestrians")
	_p0 = _peds.map(func(n): return n.global_position)
	dt._check(_peds.size() == 16, "16 people walk the sidewalks (got %d)" % _peds.size())
	# Every catalog place was placed: the fixed world (world.gd) is chosen so they all fit.
	var keys := []
	for spec in PlaceCatalog.ALL:
		if spec.kind == "cars":
			dt._check(dt._placed.cars.size() == spec.count, "all %d parked cars were placed (got %d)" % [spec.count, dt._placed.cars.size()])
		elif spec.kind != "start":
			keys.append(spec.id)
	for key in keys:
		dt._check(dt._placed.has(key), "%s was placed" % key)
		if not dt._placed.has(key):
			return false
		var n: Node3D = dt._placed[key]
		var xz := Vector2(n.global_position.x, n.global_position.z)
		_log("placement %s open=%s free_dirs_1m=%d on_road=%s" % [key, dt._places.is_open(xz), dt._places.clearance(xz, 1.0), dt._places.on_road(xz, 0.0)])
		if PlaceCatalog.by_id(key).kind == "parking":
			dt._check(dt._places.is_open(xz) and dt._places.on_road(xz, 0.0), "%s is a parking spot on the street" % key)
		else:
			dt._check(dt._places.is_open(xz) and not dt._places.on_road(xz, 0.0), "%s sits on open sidewalk" % key)
	_baked_layout()
	await _tree.process_frame  # process_frame fires before _process, so wait two
	await _tree.process_frame
	return true

## Every baked place and tag gate is still open ground on this map, on the right side of
## the curb, and what the run placed (its PLACES line) stands exactly there.
func _baked_layout() -> void:
	var main = dt.get_parent()
	if main.live_layout:
		_log("the layout is drawn live, so the baked places aren't checked")
		return
	for id in PlaceCatalog.ids():
		var baked: Dictionary = WorldData.place(id)
		if baked.is_empty():
			dt._check(false, "%s is baked" % id)
			continue
		var at: Vector2 = baked.xz
		var parked: bool = PlaceCatalog.has_dir(id) and id != "start"
		dt._check(dt._places.is_open(at) and dt._places.on_road(at, 0.0) == parked,
			"the baked %s is open %s" % [id, "street" if parked else "sidewalk"])
		var stands: Vector2 = main._spawn_xz
		if id.begins_with("car_"):
			stands = _xz(dt._placed.cars[int(id.trim_prefix("car_"))])
		elif id != "start":
			stands = _xz(dt._placed[id])
		dt._check(stands.distance_to(at) < 0.01, "%s stands where it is baked (%s, %s)" % [id, stands, at])
	var gates := WorldData.tag_gates()
	dt._check(gates.size() == dt._placed.tags.size() and not gates.is_empty(), "every baked tag gate has its spot (%d)" % gates.size())
	for i in mini(gates.size(), dt._placed.tags.size()):
		var at: Vector2 = gates[i].stand
		dt._check(dt._places.is_open(at) and not dt._places.on_road(at, 0.0) and _xz(dt._placed.tags[i]).distance_to(at) < 0.01,
			"tag gate %d stands on its baked, open sidewalk" % i)

static func _xz(n: Node3D) -> Vector2:
	return Vector2(n.global_position.x, n.global_position.z)

## Break into cars and sell the goods, the fence's wanted item, and an alarm car.
func _cars_and_fence() -> void:
	var p := _p
	var placed: Dictionary = dt._placed
	var start_wp := _tree.get_first_node_in_group("waypoint")
	dt._check(start_wp != null and start_wp.target == "car", "a fresh run's waypoint points to a car to break into")
	# The first three cars are plain, so their heat stays below a chase; a fourth tests an alarm.
	for car in placed.cars.slice(0, 3):
		car.alarm = false
	for car in placed.cars.slice(0, 3):
		p.global_position = car.global_position + Vector3(0, 0.5, 0)
		await _tree.create_timer(0.3).timeout
		var heat_before := GameState.heat
		car.use(p)
		_log("car -> carrying '%s'" % p.carrying)
		dt._check(p.carrying != "", "breaking into a car gives an item")
		await _tree.create_timer(0.6).timeout
		dt._check(p._load.bag.node.is_visible_in_tree(), "and it is seen on them, in the bag")
		dt._check(GameState.heat > heat_before, "breaking into a car raises heat")
		p.global_position = placed.fence.global_position + Vector3(0, 0.5, 0)
		await _tree.create_timer(0.3).timeout
		_log("fence prompt: " + placed.fence.prompt(p))
		var wp := _tree.get_first_node_in_group("waypoint")
		dt._check(wp != null and wp.target == "fence", "the waypoint points to the fence while carrying goods")
		var cash_before := GameState.cash
		placed.fence.use(p)
		_log("sold")
		dt._check(p.carrying == "" and GameState.cash > cash_before, "the fence buys the item")
		await _tree.create_timer(2.3).timeout
		dt._check(not p._load.bag.node.visible, "and the bag is no longer on them")
		dt._check(is_instance_valid(placed.fence._guy.get_meta("taker").thing), "the fence has it now")
	dt._calm_down()
	# #52: the fence pays double for the item it wants right now.
	var want: String = placed.fence.wanted()
	p.carry(want)
	p.global_position = placed.fence.global_position + Vector3(0, 0.5, 0)
	await _tree.create_timer(0.3).timeout
	_log("fence prompt with the wanted item: " + placed.fence.prompt(p))
	var cash_want := GameState.cash
	placed.fence.use(p)
	dt._check(GameState.cash == cash_want + placed.fence.PRICES[want] * 2, "the fence pays double for the wanted %s" % want)
	# #50: an alarm car gives pricier goods and much more heat.
	var alarm_car = placed.cars[3] if placed.cars.size() > 3 else null
	if alarm_car:
		alarm_car.alarm = true
		p.global_position = alarm_car.global_position + Vector3(0, 0.5, 0)
		await _tree.create_timer(0.3).timeout
		_log("alarm car prompt: " + alarm_car.prompt(p))
		alarm_car.use(p)
		_log("alarm car -> carrying '%s'" % p.carrying)
		dt._check(p.carrying in alarm_car.ALARM_LOOT and GameState.heat >= alarm_car.ALARM_HEAT - 0.5,
			"an alarm car gives pricey goods and adds the alarm heat")
		p.carry("")
		dt._calm_down()

## The card game's timing bar (a miss, then a perfect) and street dice (a natural, then craps).
func _cards_and_dice() -> void:
	var p := _p
	var placed: Dictionary = dt._placed
	var hud = dt.hud
	p.global_position = placed.cards.global_position + Vector3(0, 0.5, 0)
	await _tree.create_timer(0.3).timeout
	var cash_cards := GameState.cash
	placed.cards.use(p)
	hud.set_needle_time(0.0)
	hud.resolve_timing()
	_log("card game (timing at start, should miss)")
	dt._check(GameState.cash == cash_cards and not p.frozen, "a missed card game pays nothing and frees the player")
	await _tree.create_timer(3.2).timeout
	GameState.heat = 0.0
	cash_cards = GameState.cash
	placed.cards.use(p)
	hud.force_needle_to_perfect()
	hud.resolve_timing()
	_log("card game (forced perfect)")
	dt._check(GameState.cash == cash_cards + 90, "a perfect card game pays $90")
	# #39: street dice, a natural 7 then craps, with fixed dice.
	GameState.heat = 0.0
	p.global_position = placed.dice.global_position + Vector3(0, 0.5, 0)
	await _tree.create_timer(0.3).timeout
	_log("dice prompt: " + placed.dice.prompt(p))
	for game in [[[3, 4], 25], [[1, 1], -25]]:
		var cash_dice := GameState.cash
		placed.dice.use(p)
		var dp = placed.dice.panel
		dt._check(dp != null and p.frozen, "the dice game opens its panel")
		if dp == null:
			break
		var faces: Array = game[0].duplicate()
		dp.roll = func() -> int: return faces.pop_front()
		dp.roll_dice()
		var t := 0.0
		while placed.dice.panel != null and t < 9.0:
			await _tree.create_timer(0.1).timeout
			t += 0.1
		_log("dice game %s" % [game[0]])
		dt._check(GameState.cash == cash_dice + game[1] and not p.frozen, "street dice pays or takes the $25 stake (%+d)" % game[1])
		await _tree.create_timer(3.2).timeout
		GameState.heat = 0.0

## Heat brings cops within 1.5 s, and the patrol car runs its lights.
func _cops() -> void:
	GameState.add_heat(60)
	# #16: spawn points are filtered by distance, so the first director tick
	# should bring a cop. Allow 1.5 s for the tick, but no longer.
	var waited := 0.0
	while _tree.get_nodes_in_group("cops").is_empty() and waited < 1.5:
		await _tree.create_timer(0.1).timeout
		waited += 0.1
	_log("after %.1fs, heat level %d, cops %d" % [waited, GameState.heat_level(), _tree.get_nodes_in_group("cops").size()])
	dt._check(_tree.get_nodes_in_group("cops").size() > 0, "cops come within 1.5 s when heat is above 50")
	var patrols := _tree.get_nodes_in_group("patrol")
	dt._check(patrols.size() == 1, "one patrol car drives the streets (got %d)" % patrols.size())
	if patrols.size() == 1:
		dt._check(patrols[0].lights, "the patrol car runs its lights while you're wanted")
	# Clear the chase first, so a bust can't change the cash checks below.
	dt._calm_down()

## Buy the bodega, let its register fill, collect, and lay low in it.
func _bodega() -> void:
	var p := _p
	var bodega = dt._placed.bodega
	GameState.add_cash(600 - GameState.cash if GameState.cash < 600 else 0)
	p.global_position = bodega.global_position + Vector3(0, 0.5, 0)
	await _tree.create_timer(0.3).timeout
	_log("bodega prompt: " + bodega.prompt(p))
	var cash_buy := GameState.cash
	bodega.use(p)
	_log("bought bodega, owned=%s" % bodega.owned)
	dt._check(bodega.owned and GameState.cash == cash_buy - bodega.price, "buying the bodega costs its price")
	bodega._t = bodega.tick - 1.0  # the last second of its 15, not all of them
	await _tree.create_timer(1.5).timeout
	_log("bodega register $%d" % bodega.register)
	dt._check(bodega.register > 0, "the bodega register fills over time")
	var cash_collect := GameState.cash
	var takings: int = bodega.register
	bodega.use(p)
	_log("collected")
	dt._check(GameState.cash == cash_collect + takings and bodega.register == 0, "collecting moves the register into cash")
	# #51: standing in the bodega you own cools heat fast. add_heat starts the usual
	# 6 s wait, so any drop in the next second comes from laying low.
	dt._calm_down()
	# A patrol car driving past the door would add its own sighting's heat (SPOT_HEAT, about
	# what a second in here takes off), so for now each has only just looked.
	for car in _tree.get_nodes_in_group("patrol"):
		car._spot_cool = car.SPOT_COOLDOWN
	GameState.add_heat(40.0)
	_log("lay low prompt: " + bodega.prompt(p).replace("\n", " / "))
	await _tree.create_timer(1.0).timeout
	_log("after 1 s laying low")
	# What laying low needs, in the message, so a miss says which part failed.
	var cops_near := StreetRules.cop_within(p.global_position, StreetRules.LAY_LOW_COP_DIST, _tree.get_nodes_in_group("cops"))
	dt._check(GameState.heat < 40.0 - bodega.LAY_LOW_RATE * 0.7, "laying low in the bodega cools heat fast (heat %.1f, in the bodega %s, at %s, cop within %.0f m %s)"
		% [GameState.heat, bodega._guest == p, p.global_position, StreetRules.LAY_LOW_COP_DIST, cops_near])
	dt._calm_down()
	await _bodega_upgrade(bodega)

## Task 25: holding use at the bodega buys level 2 (cash given here), and its register
## cap and income go up by the catalog's multipliers.
func _bodega_upgrade(bodega) -> void:
	var p := _p
	var cost: int = bodega.upgrade_cost()
	GameState.add_cash(maxi(cost - GameState.cash, 0))
	var cap0: int = bodega.register_cap
	var income0: int = bodega.income
	var cash0 := GameState.cash
	var stash0 := GameState.stash
	var takings: int = bodega.register  # a tap collects whatever is in the register
	var rep0 := GameState.rep
	_log("upgrade prompt: " + bodega.prompt(p).replace("\n", " / "))
	dt._check(": Level 2 for $%d (" % cost in bodega.prompt(p), "the bodega's prompt offers level 2 for $%d" % cost)
	# The hold (timed by the player) upgrades, and the tap it began as doesn't also
	# collect (Task 28 fix round 1); a tap collects. Ticked by hand: the autotest holds no
	# real key, and the player's frame would see the key up.
	p.use_press(bodega)
	p.use_tick(p.HOLD_TO_USE)
	p.use_release()
	_log("upgraded bodega to level %d: cap $%d, income $%d" % [bodega.level, bodega.register_cap, bodega.income])
	dt._check(bodega.level == 2 and GameState.business_levels.get("bodega") == 2, "holding use at the bodega buys level 2")
	dt._check(GameState.cash + GameState.stash == cash0 + stash0 - cost, "the upgrade costs half the bodega's price ($%d), and the hold collects nothing" % cost)
	var reg: int = bodega.register
	p.use_press(bodega)
	p.use_release()
	dt._check(GameState.cash + GameState.stash == cash0 + stash0 - cost + reg and bodega.register == 0,
		"a tap still collects the register ($%d; $%d when the upgrade began)" % [reg, takings])
	dt._check(bodega.register_cap == roundi(cap0 * 1.5) and bodega.income == roundi(income0 * 1.25),
		"level 2 raises the register cap ($%d -> $%d) and income ($%d -> $%d)" % [cap0, bodega.register_cap, income0, bodega.income])
	dt._check(GameState.rep == rep0 + int(GameState.RepCatalog.GAINS[&"business"]), "an upgrade is a business milestone for rep")
	# The later sections expect the rep the hustles alone give (the courier's offer
	# changes at rep level 1), so the upgrade's rep is taken back here.
	GameState.rep = rep0
	GameState.rep_changed.emit(GameState.rep)
	await _tree.create_timer(0.1).timeout

## With the bodega owned, the waypoint points to the laundromat; buy it.
func _laundromat_buy() -> void:
	var p := _p
	_laundromat = dt._placed.get("laundromat")
	if _laundromat:
		GameState.add_cash(maxi(_laundromat.price - GameState.cash, 0))
		await _tree.create_timer(0.1).timeout
		var lwp := _tree.get_first_node_in_group("waypoint")
		dt._check(lwp != null and lwp.target == "laundromat", "with the bodega owned, the waypoint points to the laundromat")
		p.global_position = _laundromat.global_position + Vector3(0, 0.5, 0)
		await _tree.create_timer(0.3).timeout
		_log("laundromat prompt: " + _laundromat.prompt(p))
		var cash_l := GameState.cash
		_laundromat.use(p)
		dt._check(_laundromat.owned and GameState.cash == cash_l - _laundromat.price and GameState.owned.has("laundromat"),
			"buying the laundromat costs its price")

## Traffic drove and took other streets; people walked, and never through buildings (#53).
func _traffic_and_walkers() -> void:
	var moved := []
	var changed := 0
	for i in _tcars.size():
		moved.append(snappedf(_tcars[i].global_position.distance_to(_t0[i]), 0.1))
		if _tcars[i].path != _turns0[i]:
			changed += 1
	_log("traffic moved %s, %d cars took another street" % [str(moved), changed])
	dt._check(_tcars.is_empty() or moved.any(func(d): return d > 5.0), "traffic drives")
	var walked := 0
	var indoors := []
	var in_shops := []
	for i in _peds.size():
		if not is_instance_valid(_peds[i]):
			continue
		if _peds[i].global_position.distance_to(_p0[i]) > 3.0:
			walked += 1
		var xz := Vector2(_peds[i].global_position.x, _peds[i].global_position.z)
		if not dt._places.is_open(xz):
			indoors.append(xz)
		if _peds[i].at_front(_tree, xz):
			in_shops.append(xz)
	_log("pedestrians: %d of %d walked, %d inside a building" % [walked, _peds.size(), indoors.size()])
	dt._check(walked >= _peds.size() / 2, "people walk the sidewalks (%d of %d moved)" % [walked, _peds.size()])
	dt._check(indoors.is_empty(), "nobody walks inside a building %s" % str(indoors))
	dt._check(in_shops.is_empty(), "nobody walks through a shop front %s" % str(in_shops))

## Task 27: buying the bodega reached "first_business"; $2,000 with it reaches
## "established" (the old goal). Each banner shows once, however often the condition is
## met again; established opens the run summary, which pauses until dismissed (#14), and
## the game goes on with the goal line on the next milestone.
func _milestones() -> void:
	var hud = dt.hud
	dt._check(GameState.reached("first_business") and hud.milestone_log.count("first_business") == 1,
		"buying the bodega reaches the first_business milestone, with one banner (%s)" % [hud.milestone_log])
	GameState.add_cash(GameState.GOAL_CASH)
	_log("milestones=%s" % [GameState.milestones])
	dt._check(GameState.reached("established") and hud.milestone_log.count("established") == 1,
		"owning a business with $%d reaches established, with one banner" % GameState.GOAL_CASH)
	dt._check(hud.toast_log.has("Milestone: Established"), "a toast names the milestone")
	var results := _tree.get_first_node_in_group("results")
	await _tree.create_timer(results.DELAY + 0.5).timeout
	dt._check(results.visible and _tree.paused, "the run summary opens after established and pauses the game")
	dt._check("Next milestone" in results.next_label.text or "Every slice" in results.next_label.text,
		"the summary says the game goes on (%s)" % results.next_label.text)
	results.close()
	dt._check(not _tree.paused, "keep playing resumes the game")
	# Still met: a check by hand, cash coming in, the next polls. No second banner.
	GameState.check_milestones()
	GameState.add_cash(0)
	await _tree.create_timer(GameState.MILESTONE_POLL * 2.5).timeout
	dt._check(hud.milestone_log.count("first_business") == 1 and hud.milestone_log.count("established") == 1 and not results.visible,
		"meeting first_business and established again shows no second banner (%s)" % [hud.milestone_log])
	var line: String = hud.goal_label.text
	dt._check(hud.goal_label.visible and line == MilestoneCatalog.hud_line(GameState.milestones, MilestoneCatalog.snapshot(GameState))
		and not line.contains("Established"), "the goal line moves on to the next milestone (%s)" % line)

## At the end of the run: every milestone reached had exactly one banner, whichever step
## reached it (taking a block in the turf section reaches first_block).
func _milestones_once() -> void:
	var hud = dt.hud
	var each := GameState.milestones.all(func(id): return hud.milestone_log.count(id) == 1)
	dt._check(each and hud.milestone_log.size() == GameState.milestones.size(),
		"every milestone reached showed its banner once (%s, banners %s)" % [GameState.milestones, hud.milestone_log])

## #49: with the laundromat owned, the pizzeria is next. Empty the other registers
## first, so collecting them doesn't come before it.
func _pizzeria() -> void:
	var p := _p
	var pizzeria = dt._placed.get("pizzeria")
	if pizzeria and _laundromat:
		dt._placed.bodega.register = 0
		_laundromat.register = 0
		GameState.add_cash(maxi(pizzeria.price - GameState.cash, 0))
		await _tree.create_timer(0.1).timeout
		var zwp := _tree.get_first_node_in_group("waypoint")
		dt._check(zwp != null and zwp.target == "pizzeria", "with the laundromat owned, the waypoint points to the pizzeria")
		p.global_position = pizzeria.global_position + Vector3(0, 0.5, 0)
		await _tree.create_timer(0.3).timeout
		_log("pizzeria prompt: " + pizzeria.prompt(p))
		var cash_z := GameState.cash
		pizzeria.use(p)
		dt._check(pizzeria.owned and GameState.cash == cash_z - pizzeria.price and GameState.owned.has("pizzeria"),
			"buying the pizzeria costs its price")

## The stash: a tap at an owned business banks the cash on you, a 0.6 s hold takes it
## back, and the lockup does the same. The goal counts cash and stash together.
func _stash() -> void:
	var p := _p
	var bodega = dt._placed.bodega
	p.global_position = bodega.global_position + Vector3(0, 0.5, 0)
	await _tree.create_timer(0.3).timeout
	GameState.add_cash(500)
	var cash0 := GameState.cash
	var total0 := GameState.cash_total()
	var stash0 := GameState.stash
	_log("stash prompt: " + bodega.prompt(p).replace("\n", " / "))
	dt._check(p.stash_press(), "the stash key finds the owned bodega")
	p.stash_release()
	dt._check(GameState.cash == 0 and GameState.stash == stash0 + cash0, "a tap stashes all the cash on you")
	dt._check(GameState.cash_total() == total0, "stashing leaves the total as it was")
	p.stash_press()
	p.stash_tick(0.7)
	p.stash_release()
	dt._check(GameState.cash == cash0 + stash0 and GameState.stash == 0, "holding the key takes the whole stash back out")
	var lock = dt._placed.get("safe_spot")
	dt._check(lock != null and lock.can_stash(), "the lockup is placed and can take a stash")
	GameState.deposit(GameState.cash)  # the rest of the run starts with cash on you again
	GameState.withdraw(GameState.stash)

## Daily upkeep: the clock is put just before a day's end, and play carries it over. The
## first time the bodega's register is full, the second time all are empty. The clock and
## the bills are put back afterwards.
func _upkeep() -> void:
	var clock := GameState.elapsed
	var bills0: Dictionary = GameState.bills.duplicate(true)
	var regs0 := {}
	var bill := {}
	for b in _tree.get_nodes_in_group("businesses"):
		if b.owned:
			regs0[b] = b.register
			bill[b] = Upkeep.bill(b.income, b.tick)
	dt._check(regs0.size() == 3 and bills0.size() == 3, "all three businesses are owned and have bills (%s)" % [bills0])
	GameState.stash += 500
	var cash0 := GameState.cash
	var stash0 := GameState.stash
	var bodega = dt._placed.bodega
	var today := 2
	for full in [true, false]:
		for b in regs0:
			b.register = b.register_cap if full else 0
			b._t = 0.0  # no income while this looks
		GameState.elapsed = (today + 1) * 480.0 - 0.5  # a few slow frames short
		for b in regs0:
			GameState.bills[b.id] = {"owed": 0, "day": today}
		await _tree.process_frame
		await _tree.process_frame
		dt._check(bodega.register == (bodega.register_cap if full else 0) and bodega.upkeep_owed() == 0, "nothing is billed before the day ends")
		var waited := 0.0
		while GameState.bills.bodega.day == today and waited < 4.0:
			await _tree.create_timer(0.1).timeout
			waited += 0.1
		today += 1
		var paid := 0
		var owed := 0
		var right := true
		for b in regs0:
			paid += bill[b] if full else 0
			owed += b.upkeep_owed()
			right = right and b.register == (b.register_cap - bill[b] if full else 0) and b.upkeep_owed() == (0 if full else bill[b]) \
				and int(GameState.bills[b.id].day) == today
		var line := Upkeep.toast_text(paid, owed)
		_log("day %d: %s" % [today, line])
		dt._check(right, "a new day %s (%s)" % ["bills each full register" if full else "with empty registers leaves each bill owed", GameState.bills])
		dt._check(dt.hud.toast_log.count(line) == 1, "and says so in one line: %s" % line)
	dt._check(GameState.cash == cash0 and GameState.stash == stash0, "upkeep takes nothing from the cash on you or the stash ($%d, $%d)" % [GameState.cash, GameState.stash])
	GameState.stash -= 500
	GameState.elapsed = clock
	GameState.bills = bills0
	for b in regs0:
		b.register = regs0[b]
	await _tree.process_frame  # process_frame fires before _process, so wait two for the light
	await _tree.process_frame

## Task 12: a rival's knockout takes a quarter of the cash and the goods and you get
## up where you fell; a gunshot death takes everything and you wake at an owned
## business or the lockup. The attacker is a stand-in node: no combat AI yet.
func _outcomes() -> void:
	var p := _p
	var rival := Node.new()
	_tree.root.add_child(rival)
	p.respawn_delay = 0.3
	GameState.heat = 0.0
	GameState.cash = 400
	GameState.stash = 1000
	p.inventory.give("handgun")
	p.carry("goods")
	var fell := p.global_position
	p.health.take(500.0, 0, rival)
	dt._check(p.frozen, "knocked out: the player lies still")
	await _tree.create_timer(0.8).timeout
	dt._check(GameState.cash == 300 and GameState.stash == 1000, "knocked out: a quarter of the cash is gone, the stash is not (cash %d)" % GameState.cash)
	dt._check(p.carrying == "" and p.inventory.gun == "handgun", "knocked out: the goods are gone, the gun is kept")
	dt._check(not p.frozen and p.global_position.distance_to(fell) < 1.0, "knocked out: they get up where they fell")
	p.health.take(500.0, 1, rival)
	dt._check(p.health.hp == 50.0 and p.health.is_out(), "knocked out: nothing hurts them while they get up")
	for i in 40:
		if not p.health.is_out():
			break
		await _tree.create_timer(0.1).timeout
	p.carry("goods")
	p.health.take(500.0, 1, rival)
	await _tree.create_timer(0.8).timeout
	var lock = dt._placed.get("safe_spot")
	var near := 1e9
	for n in _tree.get_nodes_in_group("businesses") + _tree.get_nodes_in_group("safe_spots"):
		if n.is_in_group("safe_spots") or n.owned:
			near = minf(near, p.global_position.distance_to(n.global_position))
	dt._check(GameState.cash == 0 and GameState.stash == 1000 and p.carrying == "", "killed: nothing left on you, the stash is safe")
	dt._check(p.inventory.gun == "" and GameState.weapons.is_empty(), "killed: the weapons are gone")
	dt._check(near < 4.0 and lock != null and p.health.hp == 100.0 and not p.frozen, "killed: they wake at an owned business or the lockup (%.1f m) at full health" % near)
	GameState.cash = 400  # the rest of the run starts with cash on you again
	GameState.stash = 0
	p.respawn_delay = 4.0
	rival.queue_free()

## One swing of the player's: &"" if none could start, else what it did when it landed.
func _swing(p: Node) -> StringName:
	return &"" if p.attack() == &"" else await p.blow_landed

## Task 13: fists knock out a 40 hp training dummy in 3 to 6 swings (a three-hit combo
## staggers it, and a takedown finishes it), pressed through the player's own attack().
func _melee() -> void:
	var p := _p
	p.inventory.current = "fists"
	var dummy := Poses.place_dummy(dt)
	dt._check(dummy != null, "the training dummy has open ground in front of the player")
	if dummy == null:
		return
	await _tree.create_timer(0.2).timeout
	var swings := 0
	var results := []
	while not dummy.health.is_down() and swings < 10:
		var r: StringName = await _swing(p)
		if r == &"":
			await _tree.process_frame
			continue
		swings += 1
		results.append(r)
		await _tree.create_timer(0.5).timeout
	_log("melee swings=%d results=%s" % [swings, results])
	dt._check(dummy.health.is_down() and dummy.health.outcome() == &"knocked_out", "fists knock the dummy out")
	dt._check(swings >= 3 and swings <= 6, "it takes 3 to 6 swings (took %d)" % swings)
	dt._check(&"takedown" in results, "a staggered dummy is taken down")
	p.set_blocking(true)
	var hp0: float = p.health.hp
	p.health.take(10.0, 0, dummy)
	dt._check(is_equal_approx(p.health.hp, hp0 - 5.0) and p.attack() == &"", "blocking: a melee blow lands at half and you can't swing")
	p.set_blocking(false)
	p.health.revive(1.0)
	dummy.queue_free()

## Task 14: hold aim with the handgun and the lock snaps to a training dummy 6 m off;
## two shots (24 each, full damage inside 15 m) down its 40 hp, killed, and take the
## heat from Calm to Wanted. The lock lets go of the downed dummy; rounds are spent
## and the save's ammo follows; a reload fills the magazine from the spare rounds.
func _gun() -> void:
	var p := _p
	p.inventory.give("handgun")
	GameState.heat = 0.0
	var dummy := Poses.place_dummy(dt, 6.0, 7.0)
	dt._check(dummy != null, "the gun's training dummy has open ground in front of the player")
	if dummy == null:
		return
	await _tree.create_timer(0.2).timeout
	Input.action_press("aim")
	await _tree.process_frame
	await _tree.process_frame
	dt._check(p.aiming and p.locked == dummy, "holding aim locks on to the dummy (aiming %s)" % p.aiming)
	var shots := 0
	var tries := 0
	while not dummy.health.is_down() and shots < 6 and tries < 300:
		tries += 1
		if p.shoot().is_empty():
			await _tree.process_frame
			continue
		shots += 1
		if shots == 2:
			dt._check(GameState.heat_level() >= 2, "two shots take the heat from Calm to Wanted (heat %.1f)" % GameState.heat)
	await _tree.process_frame
	_log("gun shots=%d" % shots)
	dt._check(dummy.health.is_down() and dummy.health.outcome() == &"killed", "the handgun kills the dummy")
	dt._check(shots == 2, "it takes two shots at 6 m (took %d)" % shots)
	dt._check(p.locked == null, "the lock lets go of a downed target")
	dt._check(p.inventory.in_mag() == 10 and int(GameState.ammo.get("handgun", 0)) == 10, "two rounds spent, and the save's ammo follows (%s)" % [GameState.ammo])
	Input.action_release("aim")
	await _tree.process_frame
	dt._check(not p.aiming, "letting go of aim lowers the gun")
	p.inventory.add_ammo("handgun", 24)
	await _tree.create_timer(0.4).timeout
	dt._check(p.reload() and p.inventory.in_mag() == 12, "a reload fills the magazine from the spare rounds")
	GameState.heat = 0.0
	p.inventory.current = "fists"
	dummy.queue_free()

## Task 15: a hostile rival with bare fists 3 m off squares up, comes in and lands at
## least one punch on the player; the player then knocks it out with a bat through
## attack() (the first blow staggers, the second is a takedown). The fighter goes down
## knocked out, says so, and drops out of "fightable".
func _fighter() -> void:
	var p := _p
	GameState.heat = 0.0
	p.health.revive(1.0)
	p.inventory.give("bat")
	p.inventory.current = "fists"
	var f := Poses.place_fighter(dt, 3.0, 4.0, {"hostile": true})
	dt._check(f != null, "the fighter has open ground in front of the player")
	if f == null:
		return
	var outs := []
	f.downed.connect(func(o): outs.append(o))
	var hp0: float = p.health.hp
	var waited := 0.0
	while p.health.hp >= hp0 and waited < 10.0:
		await _tree.create_timer(0.1).timeout
		waited += 0.1
	_log("fighter hit after %.1f s state=%s player_hp=%.0f" % [waited, f.state_name(), p.health.hp])
	dt._check(p.health.hp < hp0, "a hostile fighter comes in and lands a punch (hp %.0f)" % p.health.hp)
	dt._check(f.state == f.State.FIGHT, "the fighter is fighting (%s)" % f.state_name())
	p.inventory.current = "bat"
	var swings := 0
	var results := []
	var tries := 0
	while not f.health.is_down() and swings < 8 and tries < 600:
		tries += 1
		var r: StringName = await _swing(p)
		if r == &"":
			await _tree.process_frame
			continue
		swings += 1
		results.append(r)
		await _tree.create_timer(0.85).timeout
	_log("fighter bat swings=%d results=%s" % [swings, results])
	dt._check(f.health.is_down() and outs == [&"knocked_out"], "the bat knocks the fighter out (%s)" % [outs])
	dt._check(f.state == f.State.DOWN and not f.is_in_group("fightable"), "a downed fighter lies there, out of the fight")
	p.health.revive(1.0)
	p.inventory.current = "fists"
	f.queue_free()

## Task 17: punch a walker. It flinches and runs, the second punch drops it, and the
## assault costs "assault_civilian" heat once and 1 rep, however many blows. It lies still,
## then gets up after a few seconds and runs from the player; it never hits back.
func _bystanders() -> void:
	var p := _p
	dt._calm_down()
	p.health.revive(1.0)
	p.inventory.current = "fists"
	# Not by a business: standing in one you own is laying low (4.8 heat a second), which
	# would eat into the assault's heat between the first punch and this check. The
	# player comes here from beside the laundromat, so its walkers are often close.
	# Nor beside another walker: a passer-by stepping in front takes a punch meant for
	# this one, which needs a third punch and costs a second assault's heat and rep.
	var businesses := _tree.get_nodes_in_group("businesses")
	var peds := _tree.get_nodes_in_group("pedestrians")
	var walker: Node3D = null
	for apart in [WALKER_CLEAR, 0.0]:  # apart from the others if any walker is, else any
		for ped in peds:
			if businesses.any(func(b): return b.global_position.distance_to(ped.global_position) < BUSINESS_CLEAR):
				continue
			if peds.any(func(o): return o != ped and o.global_position.distance_to(ped.global_position) < apart):
				continue
			if walker == null or ped.global_position.distance_to(p.global_position) < walker.global_position.distance_to(p.global_position):
				walker = ped
		if walker != null:
			break
	dt._check(walker != null, "a walker to punch, away from the businesses (and the other walkers)")
	if walker == null:
		return
	# Every walker stands still for the punches, so none walks into the swing; the get-up
	# below runs them again.
	var held := peds.filter(func(o): return o.is_physics_processing())
	for o in held:
		o.set_physics_process(false)
	var paid_before := peds.filter(func(o): return o._assaulted)
	var along: Vector2 = walker.segment_dir()  # stand behind it on the sidewalk, facing it
	var dir := Vector3(along.x, 0, along.y)
	p.global_position = walker.global_position - dir * 1.1 + Vector3(0, 0.5, 0)
	p.face_yaw(atan2(-dir.x, -dir.z))
	await _tree.create_timer(0.2).timeout
	var heat_before := GameState.heat
	var rep_before := GameState.rep
	var swings := 0
	var tries := 0
	while not walker.is_down() and swings < 6 and tries < 600:
		tries += 1
		var r: StringName = await _swing(p)
		if r == &"":
			await _tree.process_frame
			continue
		swings += 1
		await _tree.create_timer(0.5).timeout
	var raised := GameState.heat - heat_before
	_log("bystander punched %d times, heat +%.1f rep %d -> %d" % [swings, raised, rep_before, GameState.rep])
	dt._check(walker.is_down() and swings == 2, "two punches knock a walker down (%d)" % swings)
	var assault: float = StreetRules.HEAT_EVENTS[&"assault_civilian"].heat * GameState.heat_scale
	dt._check(absf(raised - assault) < 0.5, "the assault adds its heat once (+%.1f, expected %.1f)" % [raised, assault])
	dt._check(GameState.rep == maxi(rep_before + GameState.RepCatalog.GAINS[&"civilian"], 0), "and costs the civilian rep (%d)" % GameState.rep)
	dt._check(p.health.hp == p.health.max_hp, "the walker never hit back")
	var others_hit := peds.filter(func(o): return o != walker and is_instance_valid(o) and o._assaulted and not paid_before.has(o))
	dt._check(others_hit.is_empty(), "no other walker took a punch (%d did)" % others_hit.size())
	for o in held:
		if is_instance_valid(o):
			o.set_physics_process(true)
	walker.set_physics_process(true)
	await _tree.create_timer(walker.KO_GET_UP + 1.0).timeout
	_log("bystander up=%s fleeing=%s" % [not walker.is_down(), walker.fleeing()])
	dt._check(not walker.is_down() and (walker.fleeing() or walker._hold_t > 0.0), "the walker gets up and runs off")
	dt._calm_down()

## Task 16: a cop beside you while Calm leaves you be; one bat hit on it is a Manhunt
## within the frame. The cops the director sends in a Manhunt carry handguns, and the
## one you hit draws its own. Knocked out, it gets up and comes again while the heat
## is on. The player is made tough for the section (armed cops shoot) and the
## director is held while the knockout plays out, so no fresh cop makes an arrest.
func _cops_fight() -> void:
	var p := _p
	dt._calm_down()
	await _tree.process_frame
	p.health.revive(1.0)
	p.inventory.give("bat")
	p.inventory.current = "bat"
	var cop := Poses.place_fighter(dt, 1.4, 3.0, {"script": "res://scripts/cop.gd"})
	dt._check(cop != null, "the cop has open ground in front of the player")
	if cop == null:
		return
	p.health.hp = 100000.0  # tough for the section: the Manhunt's cops shoot
	var to_cop: Vector3 = cop.global_position - p.global_position
	p.face_yaw(atan2(-to_cop.x, -to_cop.z))  # the swing goes the way the camera looks
	var busts0 := GameState.busts
	dt._check(not cop.hostile_to_player and cop.loadout.gun == "", "a cop beside you while Calm leaves you be, baton only")
	# The police look once a second whether there is a cop too many. It has to go well when that
	# falls between the swing and the blow, so here it always does.
	var police: Node = dt.get_parent().get("_cops")
	var swung: StringName = p.attack()
	if police:
		police._process_cops()
	dt._check(not cop.is_queued_for_deletion(), "a cop too many doesn't vanish in front of you")
	var r: StringName = await p.blow_landed if swung != &"" else &""
	dt._check(r in [&"hit", &"takedown"] and GameState.heat_level() == 4,
		"one bat hit on a cop is a Manhunt the moment it lands (%s, heat %.1f)" % [r, GameState.heat])
	var waited := 0.0
	var sent := []
	while sent.is_empty() and waited < 2.5:
		await _tree.create_timer(0.1).timeout
		waited += 0.1
		sent = _tree.get_nodes_in_group("cops").filter(func(c): return c != cop)
	_log("manhunt: %d cops sent after %.1f s, guns %s" % [sent.size(), waited, sent.map(func(c): return c.loadout.gun)])
	dt._check(not sent.is_empty() and sent.all(func(c): return c.loadout.gun == "handgun"),
		"the cops sent in a Manhunt carry handguns (%d sent)" % sent.size())
	# The cop you hit arms at its next look (fighter.gd's think, every THINK_EVERY s, at
	# its own phase). The director's 1 s tick can send the others first, as soon as 0.1 s
	# after the hit, so give the hit cop its next look before asking.
	var armed_after := waited
	while cop.loadout.gun != "handgun" and armed_after < waited + cop.THINK_EVERY * 2.0 + 0.1:
		await _tree.create_timer(0.05).timeout
		armed_after += 0.05
	_log("the cop you hit: gun %s after %.2f s, %s" % [cop.loadout.gun, armed_after, cop.state_name()])
	dt._check(cop.loadout.gun == "handgun" and cop.state == cop.State.FIGHT,
		"the cop you hit draws its own at its next look and fights (%s, %.2f s)" % [cop.state_name(), armed_after])
	var director: Node = dt.get_parent().get("_cops")
	if director:
		director.set_physics_process(false)
	for c in sent:
		c.queue_free()
	cop.health.take(cop.health.hp, 0, p)
	dt._check(cop.state == cop.State.DOWN and cop.health.outcome() == &"knocked_out", "the cop goes down knocked out")
	cop._down_t = cop.KO_GET_UP - 0.3  # skip most of the 15 s on the ground
	await _tree.create_timer(0.6).timeout
	dt._check(is_instance_valid(cop) and cop.state == cop.State.FIGHT and not cop.health.is_down() and cop.hostile_to_player,
		"a knocked-out cop gets back up and resumes the chase (%s)" % (cop.state_name() if is_instance_valid(cop) else "gone"))
	dt._check(GameState.busts == busts0, "no arrest while the section ran")
	if is_instance_valid(cop):
		cop.queue_free()
	if director:
		director.set_physics_process(true)
	dt._calm_down()
	p.health.revive(1.0)
	p.inventory.current = "fists"

## #54: jump the clock to night: the sun dims, windows light, crimes draw less heat. Measured
## against a sunny morning: under clouds the day's sun is hardly brighter than the night's.
func _night() -> void:
	var sun: DirectionalLight3D = dt.get_parent().get_node("Sun")
	var clock := GameState.elapsed
	await _set_clock(SUN_OUT)
	var day_sun := sun.light_energy
	await _set_clock(480.0 * 0.7)
	_log("night: sun %.2f (day %.2f), heat scale %.2f" % [sun.light_energy, day_sun, GameState.heat_scale])
	dt._check(sun.light_energy < day_sun * 0.5 and GameState.heat_scale < 1.0, "at night the sun dims and crimes draw less heat")
	dt._calm_down()
	GameState.add_heat(20.0)
	dt._check(GameState.heat < 20.0, "a crime at night adds less heat (%.1f of 20)" % GameState.heat)
	dt._calm_down()
	await _set_clock(SUN_OUT)
	dt._check(absf(sun.light_energy - day_sun) < 0.15 and GameState.heat_scale == 1.0, "back in daylight the light and heat are normal")
	await _set_clock(clock)

## Package runs, through the job framework: talk to the courier, take the delivery
## job, follow the arrow, reach the drop-off for the pay.
func _courier() -> void:
	var p := _p
	var hud = dt.hud
	var courier = dt._placed.get("courier")
	var jobs = dt._placed.get("jobs")
	dt._check(courier != null and jobs != null, "the courier and the job runner were placed")
	if courier and jobs:
		var cxz := Vector2(courier.global_position.x, courier.global_position.z)
		dt._check(dt._places.is_open(cxz) and not dt._places.on_road(cxz, 0.0), "courier sits on open sidewalk")
		dt._calm_down()
		GameState.job_wait = {}
		p.global_position = courier.global_position + Vector3(0, 0.5, 0)
		await _tree.create_timer(0.3).timeout
		_log("courier prompt: " + courier.prompt(p))
		dt._check(p.nearest_interactable() == courier, "standing at the courier, E talks to him")
		courier.use(p)
		_log("courier offer: " + courier.prompt(p))
		dt._check(GameState.contacts_met.has("lenny") and GameState.job.is_empty(), "talking to him meets him and offers the run")
		var heat_pkg := GameState.heat
		courier.use(p)
		var job: Dictionary = GameState.job
		dt._check(job.get("id") == "delivery", "taking it starts the delivery job (%s)" % job.get("id", "none"))
		if not job.is_empty():
			var dxz: Vector2 = jobs.step_place()
			var dist := dxz.distance_to(cxz)
			_log("package to %.0f m away, %.0f s, $%d" % [dist, job.left, job.pay])
			dt._check(dist >= courier.MIN_DIST and dist <= courier.MAX_DIST, "the drop-off is 120 to 300 m away (%.0f m)" % dist)
			dt._check(dt._places.is_open(dxz) and not dt._places.on_road(dxz, 0.0), "the drop-off is on open sidewalk")
			dt._check(GameState.heat > heat_pkg and GameState.heat <= heat_pkg + courier.PICKUP_HEAT, "a pickup adds a little heat")
			await _tree.process_frame
			await _tree.process_frame
			var dwp := _tree.get_first_node_in_group("waypoint")
			dt._check(p._load.box.on, "the package is seen on them")
			dt._check(dwp != null and dwp.target == "job", "the waypoint points to the drop-off while the job is on")
			dt._check(hud.job_label.visible and ":" in hud.job_label.text, "the HUD shows the objective and time left: " + hud.job_label.text)
			var cash_pkg := GameState.cash
			var pay: int = job.pay
			var finished: Array = []
			var note := func(id: String) -> void: finished.append(id)
			jobs.done.connect(note)
			p.global_position = jobs.marker.global_position + Vector3(0, 0.5, 0)
			await _tree.create_timer(0.3).timeout
			jobs.done.disconnect(note)
			dt._check(GameState.cash == cash_pkg + pay and pay >= courier.MIN_PAY and pay <= courier.MAX_PAY and GameState.deliveries == 1
				and finished == ["delivery"] and GameState.jobs_done.has("delivery"),
				"reaching the drop-off finishes the job and pays $%d once (%s)" % [pay, finished])
			await _tree.process_frame  # process_frame fires before _process, so wait two
			await _tree.process_frame
			dt._check(GameState.job.is_empty() and not hud.job_label.visible and not jobs.marker.visible, "the job ends and its line goes")
			await _tree.create_timer(2.3).timeout
			dt._check(not p._load.box.node.visible, "and the package is out of their hands")
			dt._check("come back" in courier.prompt(p).to_lower(), "the courier waits out a cooldown before the next run")
		dt._calm_down()
	await _contacts()
	await _arms()

## Buying weapons: knuckles from Lenny at rep 0, then (rep set to level 2) the handgun from
## Dot, each by holding use, paid from the cash on you. The run's weapons, cash and rep
## are put back afterwards.
func _arms() -> void:
	var lenny = dt._placed.get("courier")
	var dot = dt._placed.get("dot")
	dt._check(lenny != null and dot != null, "both contacts are placed for the weapons step")
	if lenny == null or dot == null:
		return
	var p := _p
	dt._calm_down()
	var kept: Dictionary = p.inventory.to_save()
	var cash0 := GameState.cash
	var rep0 := GameState.rep
	p.inventory.strip_all()
	GameState.rep = 0
	GameState.rep_changed.emit(GameState.rep)
	GameState.add_cash(1000 - GameState.cash)
	await _stand_at(lenny)
	dt._check("Buy KNUCKLES" in lenny.prompt(p) and lenny.can_hold_use(), "Lenny offers knuckles: " + lenny.prompt(p).replace("\n", " / "))
	_hold_use(lenny)
	dt._check(p.inventory.melee == "knuckles" and GameState.cash == 1000 - 80 and GameState.weapons.has("knuckles"),
		"holding use buys them: knuckles in hand, $80 paid, the save's weapons follow (%s)" % [GameState.weapons])
	dt._check(not ("Buy" in lenny.prompt(p)), "at rep 0 he has nothing more to sell")
	GameState.rep = GameState.RepCatalog.LEVELS[2]
	GameState.rep_changed.emit(GameState.rep)
	await _stand_at(dot)
	dt._check("Buy HANDGUN" in dot.prompt(p), "at rep 2 Dot offers the handgun: " + dot.prompt(p).replace("\n", " / "))
	var hostile0: bool = GameState.crews.get("vesper", {}).get("hostile", false)
	dot.use(p)  # a tap: she offers her job first
	dt._check(dot.offered != "", "Dot has a job on offer (%s)" % dot.offered)
	_hold_use(dot)
	dt._check(p.inventory.gun == "handgun" and p.inventory.in_mag() == 12 and GameState.cash == 1000 - 80 - 600
		and int(GameState.ammo.get("handgun", 0)) == 12, "the handgun is bought with a full magazine (%s)" % [GameState.ammo])
	dt._check(GameState.job.is_empty() and GameState.crews.get("vesper", {}).get("hostile", false) == hostile0,
		"buying with the job on offer took no job and turned no crew")
	dt._check("rounds" in dot.prompt(p), "then she sells rounds: " + dot.prompt(p).replace("\n", " / "))
	_hold_use(dot)
	dt._check(GameState.job.is_empty() and int(GameState.ammo.get("handgun", 0)) == 24, "a second buy, the rounds, takes no job either")
	dot.decline()
	p.inventory.load_save(kept.get("weapons", []), kept.get("ammo", {}))
	p.inventory.changed.emit()
	GameState.add_cash(cash0 - GameState.cash)
	GameState.rep = rep0
	GameState.rep_changed.emit(GameState.rep)

## Stands the player on the sidewalk in front of a contact, in its reach (its use area
## has seen the player arrive, as player.gd's hold needs), with nothing else about: no
## gun pickups left from earlier fights, up, unfrozen and on foot.
func _stand_at(c: Node3D) -> void:
	var p := _p
	if p.in_vehicle():
		p.exit_car(true)
	for g in _tree.get_nodes_in_group("gun_pickups"):
		g.queue_free()
	if p.health.is_down():
		p.health.revive(1.0)
	p.frozen = false
	var ts: Vector2 = c.get_meta("to_street", Vector2.ZERO)
	p.global_position = c.global_position + Vector3(ts.x, 0, ts.y) * 1.6 + Vector3(0, 0.5, 0)
	for i in 30:
		await _tree.physics_frame
		if p._nearby.has(c):
			break
	dt._check(p._nearby.has(c), "the player stands in reach of %s" % c.info.get("name", c.name))

## Holding use on `t` through the player's own press, hold and release, as a held key does.
func _hold_use(t) -> void:
	_p.use_press(t)
	_p.use_tick(_p.HOLD_TO_USE + 0.1)
	_p.use_release()

## Contact 2: placed outside the crew's turf, not about until rep level 2.
func _contacts() -> void:
	var dot = dt._placed.get("dot")
	dt._check(dot != null, "the second contact was placed")
	if dot == null:
		return
	var turf = dt.get_parent().turf
	var zone: String = turf.zone_at(Vector2(dot.global_position.x, dot.global_position.z))
	dt._check(not CrewCatalog.ALL.any(func(c): return turf.owner_of(zone) == c.id) and not zone in ["z23", "z15", "z14", "z19"],
		"the second contact stands outside the crew's turf (%s)" % zone)
	var rep0 := GameState.rep
	GameState.rep = 0
	GameState.rep_changed.emit(GameState.rep)
	dt._check(not dot.visible and dot.prompt(_p) == "", "below rep level 2 the second contact isn't about")
	GameState.rep = GameState.RepCatalog.LEVELS[2]
	GameState.rep_changed.emit(GameState.rep)
	dt._check(dot.visible and dot.prompt(_p) != "", "at rep level 2 they are: " + dot.prompt(_p))
	GameState.rep = rep0
	GameState.rep_changed.emit(GameState.rep)

## Pickpocketing: from behind a walker, E lifts a wallet; from in front it doesn't.
func _pickpocket() -> void:
	var p := _p
	var mark: Node3D = null
	for ped in _tree.get_nodes_in_group("pedestrians"):
		if not ped.fleeing() and ped.path.size() >= 2 and ped.pickpocket != null:
			mark = ped
			break
	dt._check(mark != null, "there is a walker to pick a pocket from")
	if mark:
		dt._calm_down()
		var pp = mark.pickpocket
		pp.notice_chance = 0.0
		var face: Vector3 = mark.heading3()
		p.global_position = mark.global_position + face * 1.0 + Vector3(0, 0.5, 0)
		dt._check(pp.prompt(p) == "", "no wallet to lift from in front of a walker")
		p.global_position = mark.global_position - face * 1.0 + Vector3(0, 0.5, 0)
		_log("pickpocket prompt: " + pp.prompt(p))
		var cash_pp := GameState.cash
		var wallets_pp: int = GameState.wallets
		pp.use(p)
		var till := Time.get_ticks_msec() + 3000  # the hand has to get there first
		while GameState.wallets == wallets_pp and Time.get_ticks_msec() < till:
			await _tree.process_frame
		var got := GameState.cash - cash_pp
		dt._check(GameState.wallets == wallets_pp + 1 and got >= pp.PAY_MIN and got <= pp.PAY_MAX,
			"from behind, E lifts a wallet for $%d" % got)
		dt._check(pp.prompt(p) == "", "the same walker can't be lifted again straight away")
		pp.notice_chance = pp.NOTICE_CHANCE
		dt._calm_down()

## Camera feel: next to a real facade, with the arm grazing it, the camera keeps
## clear of every wall.
func _camera_by_wall() -> void:
	var p := _p
	var wall_plane = Poses.stand_by_wall(dt)
	dt._check(wall_plane != null, "there is a facade within 12 m of the player or a business")
	if wall_plane != null:
		await _tree.create_timer(0.5).timeout
		var cam: Camera3D = dt.get_viewport().get_camera_3d()
		var ball := SphereShape3D.new()
		ball.radius = 0.2
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = ball
		q.transform = Transform3D(Basis(), cam.global_position)
		q.exclude = [p.get_rid()]
		q.collision_mask = 1  # buildings and traffic, what the camera arm collides with
		var touching := p.get_world_3d().direct_space_state.intersect_shape(q, 1)
		var back := cam.global_position.distance_to(p.global_position + Vector3(0, 1.6, 0))
		_log("camera by a wall: %.2f m back, %.2f m off the facade" % [back, absf(wall_plane.distance_to(cam.global_position))])
		# How far back it can go depends on what else stands behind the player, so only log that.
		dt._check(touching.is_empty(), "by a wall, the camera keeps 0.2 m clear of every wall")

## Witnesses: a break-in beside a walker sends them running, off the buildings, and adds a little heat.
func _witnesses() -> void:
	var p := _p
	var walker: Node3D = null
	for ped in _tree.get_nodes_in_group("pedestrians"):
		if walker == null or ped.global_position.distance_to(p.global_position) < walker.global_position.distance_to(p.global_position):
			walker = ped
	var wcar = dt._placed.cars[0]
	if walker and wcar:
		dt._calm_down()
		p.carry("")
		wcar.alarm = false
		wcar.looted = false
		var parked: Transform3D = wcar.global_transform
		wcar.global_position = walker.global_position + Vector3(3, 0, 0)
		p.global_position = wcar.global_position + Vector3(0, 0.5, 0)
		var w0 := walker.global_position
		wcar.use(p)
		_log("break-in beside a walker")
		dt._check(walker.fleeing() and is_equal_approx(GameState.heat, wcar.HEAT + walker.WITNESS_HEAT),
			"a walker who sees a break-in runs and adds %d heat (heat %.1f)" % [walker.WITNESS_HEAT, GameState.heat])
		var off_street := []
		var ran := 0.0  # along the sidewalk, so turning back at a wall still counts
		for i in 10:
			await _tree.create_timer(0.1).timeout
			ran += walker.global_position.distance_to(w0)
			w0 = walker.global_position
			for ped in _tree.get_nodes_in_group("pedestrians"):
				if not dt._places.is_open(Vector2(ped.global_position.x, ped.global_position.z)):
					off_street.append(ped.global_position)
		_log("the witness ran %.1f m in 1 s" % ran)
		dt._check(ran > 1.5 * walker.SPEED, "the witness runs off faster than a stroll")
		dt._check(off_street.is_empty(), "nobody runs into a building %s" % str(off_street))
		await _tree.create_timer(walker.FLEE_TIME).timeout
		dt._check(not walker.fleeing(), "the witness goes back to strolling")
		# Back to its parking spot: left beside the walker, maybe on a sidewalk, the
		# driving section could pick it with a "street ahead" that starts off the street.
		wcar.global_transform = parked
		p.carry("")
		dt._calm_down()

## Street lamps along the sidewalks, never in the road or a building; they and the
## car lights come on at night and go off by day.
func _lamps() -> void:
	var lamps = dt.get_parent().find_child("StreetLights", true, false)
	dt._check(lamps != null and lamps.spots.size() >= 50, "street lamps line the main streets (%d)" % (lamps.spots.size() if lamps else 0))
	if lamps:
		var bad: Array = lamps.spots.filter(func(sp): return not dt._places.is_open(sp.p) or dt._places.on_road(sp.p, 0.0))
		dt._check(bad.is_empty(), "no street lamp stands in the road or a building (%d do)" % bad.size())
		var lit_cars := func() -> int: return _tcars.filter(func(c): return is_instance_valid(c) and c.light_mesh.visible).size()
		var clock := GameState.elapsed
		await _set_clock(480.0 * 0.1)  # mid-morning, whatever the clock says by now
		dt._check(not lamps.burning() and lit_cars.call() == 0, "by day the lamps and car lights are off")
		await _set_clock(480.0 * 0.7)
		var real: int = lamps.lit_count()
		_log("night lights: %d lamps, %d real lights, %d cars lit" % [lamps.spots.size(), real, lit_cars.call()])
		dt._check(lamps.burning() and real > 0 and real <= lamps.REAL_LIGHTS, "at night the lamps glow, with only a few real lights")
		dt._check(_tcars.is_empty() or lit_cars.call() > 0, "at night the cars have their lights on")
		await _set_clock(clock)

## Pigeons: flocks peck on open sidewalk near the player, stay put while the player
## stands a way off, and scatter into the air when the player sprints through one. No
## flock comes, goes or lands meanwhile, and none is near the sprint but the one it is for.
func _pigeons() -> void:
	var birds = _tree.get_first_node_in_group("pigeons")
	dt._check(birds != null, "pigeons were spawned")
	if birds == null:
		return
	dt._calm_down()
	birds.dark_override = 0.0  # a day without rain, whatever the clock and the sky say
	birds.rain_override = 0.0
	# Hold the traffic still, so no passing car scares the flock first.
	var cars := _tree.get_nodes_in_group("traffic")
	for c in cars:
		c.set_physics_process(false)
	birds.respawn()
	birds.hold_management = true
	await _tree.process_frame
	var pxz := Vector2(_p.global_position.x, _p.global_position.z)
	var near: Array = birds.flocks_near(pxz, birds.START_MAX + 1.0)
	_log("pigeons: %d flocks, %d birds, %d near the player" % [birds.flocks.size(), birds.bird_count(), near.size()])
	dt._check(near.size() >= 2 and birds.bird_count() <= birds.MAX_BIRDS, "flocks of pigeons peck near the player (%d)" % near.size())
	dt._check(birds.flocks.all(func(f): return f.birds.size() >= birds.FLOCK_MIN and f.birds.size() <= birds.FLOCK_MAX), "each flock has 5 to 12 birds")
	var off: Array = birds.flocks.filter(func(f): return not dt._places.is_open(f.c) or dt._places.on_road(f.c, 0.0))
	dt._check(off.is_empty(), "pigeons stand on open sidewalk, not in the road or a building (%d don't)" % off.size())
	# The nearest flock with clear air and open ground along the sprint, and no other flock
	# by it; if they all have company, the one with the least, sent away.
	var f = null
	var company := []
	for fl in near:
		var a: Vector2 = fl.c - fl.dir * SPRINT_HALF
		var b: Vector2 = fl.c + fl.dir * SPRINT_HALF
		if cars.any(func(c): return _xz(c).distance_to(fl.c) <= 12.0) \
				or not range(int(SPRINT_HALF * 2.0) + 1).all(func(m): return dt._places.is_open(a + fl.dir * m)):
			continue
		var by: Array = birds.flocks.filter(func(o): return o != fl and Geometry2D.get_closest_point_to_segment(o.c, a, b).distance_to(o.c) <= SPRINT_CLEAR)
		if f == null or by.size() < company.size() or (by.size() == company.size() and fl.c.distance_to(pxz) < f.c.distance_to(pxz)):
			f = fl
			company = by
	if f == null:
		dt._check(false, "a flock clear of the traffic, on open ground, to sprint through (%s)" % [near.map(func(o): return o.c)])
	else:
		for o in company:
			birds.flocks.erase(o)
		var along: Vector2 = f.dir
		var from: Vector2 = f.c - along * SPRINT_HALF
		_p.global_position = Vector3(from.x, 0.6, from.y)
		await _tree.create_timer(0.5).timeout
		dt._check(f.state == birds.GROUND, "a flock pecks on while the player stands 8 m off")
		var scared: int = birds.scatters
		var step: Vector3 = Vector3(along.x, 0.0, along.y) * _p.sprint_speed / Engine.physics_ticks_per_second
		for i in int(SPRINT_HALF * 2.0 / step.length()):
			await _tree.physics_frame
			_p.global_position += step
		_log("sprinted through a flock: %s" % birds.last_reason)
		dt._check(birds.scatters > scared and f.state == birds.FLYING and birds.last_reason in ["run", "close"],
			"sprinting through a flock scatters it (flock at %s facing %s, state %d, %d scattered, last reason '%s', player at %s)"
			% [f.c, along, f.state, birds.scatters - scared, birds.last_reason, _xz(_p)])
		await _tree.create_timer(0.8).timeout
		dt._check(f.birds.all(func(b): return b.p.y > 1.0), "the scattered pigeons fly up")
	for c in cars:
		if is_instance_valid(c):
			c.set_physics_process(true)
	birds.hold_management = false
	birds.dark_override = -1.0
	birds.rain_override = -1.0

## Graffiti: the spots sit on bare sidewalk fronts; tagging one pays the crew's fee,
## draws a little heat and leaves the decal; walking off stops it; with nothing more
## pressing the arrow points to a gate; tagging every spot pays the bonus.
func _tags() -> void:
	var p := _p
	var placed: Dictionary = dt._placed
	var hud = dt.hud
	var spots: Array = placed.get("tags", [])
	dt._check(spots.size() >= 8 and spots.size() <= 12, "8 to 12 tag spots were placed (got %d)" % spots.size())
	if spots.size() < 2:
		return
	var crowded := 0
	for s in spots:
		var xz := Vector2(s.global_position.x, s.global_position.z)
		dt._check(dt._places.is_open(xz) and not dt._places.on_road(xz, 0.0), "the tag spot at %s is on open sidewalk" % xz)
		for o in spots:
			if o != s and o.global_position.distance_to(s.global_position) < s.SPACING - 0.01:
				crowded += 1
	dt._check(crowded == 0, "tag spots are at least %d m apart" % spots[0].SPACING)
	dt._calm_down()
	var spot = spots[0]
	p.global_position = spot.global_position + Vector3(0, 0.5, 0)
	await _tree.create_timer(0.3).timeout
	_log("tag prompt: " + spot.prompt(p))
	var cash_t := GameState.cash
	var tags_t := GameState.tags.size()
	spot.use(p)
	var step_up := 0.0  # to the gate first
	while spot.progress <= 0.1 and step_up < spot.STEP_UP:
		await _tree.create_timer(0.1).timeout
		step_up += 0.1
	dt._check(spot.spraying() and hud.spray_bar.visible and hud.spray_bar.value > 0.0, "spraying a tag shows its progress in the HUD")
	dt._check(GameState.cash == cash_t and not spot.tagged, "a tag pays nothing until it's finished")
	await _tree.create_timer(spot.SPRAY_TIME).timeout
	_log("tagged a gate for $%d" % spot.pay)
	var witness_max: float = spot.Pedestrian.WITNESS_HEAT
	dt._check(spot.tagged and GameState.tags.size() == tags_t + 1 and GameState.cash == cash_t + spot.pay
		and spot.pay >= spot.PAY_MIN and spot.pay <= spot.PAY_MAX, "a finished tag pays the crew's $%d" % spot.pay)
	var hs := GameState.heat_scale
	dt._check(GameState.heat >= spot.HEAT * hs - 0.01 and GameState.heat <= (spot.HEAT + witness_max) * hs + 0.01,
		"a tag draws a little heat (%.1f)" % GameState.heat)
	dt._check(spot.gate.visible and spot.paint_progress() == 1.0 and spot.chalk_level() == 0.0
		and not spot.can.visible, "the tag stays on the gate, and the chalk and spray can are gone")
	dt._check(spot.prompt(p) == "" and not hud.spray_bar.visible, "a tagged gate can't be tagged again, and the bar goes")
	dt._calm_down()
	# Walking off halfway stops the spraying, with no pay and no tag.
	var other = spots[1]
	p.global_position = other.global_position + Vector3(0, 0.5, 0)
	await _tree.create_timer(0.3).timeout
	var cash_o := GameState.cash
	other.use(p)
	await _tree.create_timer(0.6).timeout
	p.global_position = other.global_position + Vector3(0, 0.5, 0) + Vector3(other.REACH + 3.0, 0, 0)
	await _tree.create_timer(0.3).timeout
	dt._check(not other.spraying() and not other.tagged and GameState.cash == cash_o and not hud.spray_bar.visible,
		"walking off stops a tag, unpaid")
	# With nothing more pressing, the arrow points to the nearest gate left to tag.
	for key in ["bodega", "laundromat", "pizzeria"]:
		if placed.has(key):
			placed[key].register = 0
	p.carry("")
	var cars = placed.get("cars", [])
	placed["cars"] = []  # no car left to break into, for this check
	await _tree.process_frame
	await _tree.process_frame
	var wp := _tree.get_first_node_in_group("waypoint")
	dt._check(wp != null and wp.target == "tag", "with nothing more pressing, the waypoint points to a gate to tag (got '%s')" % (wp.target if wp else "none"))
	placed["cars"] = cars
	# Every spot tagged pays the crew's bonus on top of the last fee.
	var cash_all := GameState.cash
	var fees := 0
	for s in spots:
		if not s.tagged:
			fees += s.pay
			s.finish()
			dt._calm_down()
	_log("every spot tagged")
	dt._check(GameState.tags.size() == spots.size() and GameState.cash == cash_all + fees + spots[0].BONUS,
		"tagging every spot pays the fees and the $%d bonus" % spots[0].BONUS)
	dt._calm_down()

## Task 19: the rival crew's turf. The crew starts with 3 or 4 zones, none holding the
## start, the safe spot, the fence or a business. Walking into its home zone brings out
## 2 to 4 corner guys, who leave a rep-0 player be, and says "Entering ... turf". The
## player downs them (melee, so knocked out: each is +15 control and the first blow
## provokes the crew for good), the corner is refilled until control reaches 75, then a
## job's worth (Turf.add_control, the stand-in until jobs exist) takes it to 100: the
## zone flips to the player, `flipped` fires once, the rep for a zone is paid and the
## guys walk off for good. The player is made tough for the section (some guys carry
## handguns) and the crew's standing is put back afterwards.
func _turf() -> void:
	var p := _p
	var main = dt.get_parent()
	var turf = main.turf
	dt._check(turf != null and turf.zones != null, "the turf zones are built")
	if turf == null or turf.zones == null:
		return
	var start_crews: Dictionary = Turf.crew_zones(turf.zones, main._builder.start_anchor())
	_log("turf zones=%d crew=%s" % [turf.zones.zones.size(), start_crews.keys()])
	dt._check(start_crews.size() >= 3 and start_crews.size() <= 4, "the crew starts with 3 or 4 zones (%d)" % start_crews.size())
	var keep := {"start": main._spawn_xz}
	for key in ["safe_spot", "fence", "bodega", "laundromat", "pizzeria"]:
		var n = dt._placed.get(key)
		if n is Node3D:
			keep[key] = Vector2(n.global_position.x, n.global_position.z)
	for key in keep:
		var at_zone: String = turf.zone_at(keep[key])
		dt._check(at_zone != "" and not start_crews.has(at_zone), "the %s is outside crew turf (zone %s)" % [key, at_zone])
	var zone := String(CrewCatalog.ALL[0].home_zone)
	if not turf.crew_held(zone):
		zone = turf.crew_zone_ids()[0] if not turf.crew_zone_ids().is_empty() else ""
	var spots: Array = turf.corner_spots(zone) if zone != "" else []
	dt._check(not spots.is_empty(), "the crew's home zone %s has a corner to stand on" % zone)
	if spots.is_empty():
		return
	dt._calm_down()
	var saved_crews: Dictionary = GameState.crews.duplicate(true)
	var saved_hp: float = p.health.max_hp
	GameState.crews = {}
	p.health.max_hp = 1e9
	p.health.hp = 1e9
	var rep0 := GameState.rep
	if GameState.rep_level() >= int(CrewCatalog.ALL[0].hostile_rep):
		GameState.rep = 0  # below the crew's rep, so its guys leave a visitor be
	var stand: Vector2 = spots[0][0] + Vector2(-spots[0][1].y, spots[0][1].x) * 6.0
	p.global_position = Vector3(stand.x, 0.6, stand.y)
	var waited := 0.0
	while _holding(turf, zone).is_empty() and waited < 4.0:
		await _tree.create_timer(0.25).timeout
		waited += 0.25
	await _tree.create_timer(0.6).timeout  # a hostility tick and a zone look
	var corner := _holding(turf, zone)
	_log("turf corner %s guys=%d after %.2f s, in %s" % [zone, corner.size(), waited, turf.in_crew_zone])
	dt._check(corner.size() >= 2 and corner.size() <= 4, "2 to 4 corner guys come out in the crew's zone (%d)" % corner.size())
	dt._check(turf.in_crew_zone == zone, "the player is in the crew's turf (%s)" % turf.in_crew_zone)
	dt._check(corner.all(func(g): return not g.hostile_to_player), "at rep 0 and unprovoked they leave the player be")
	var flips := []
	turf.flipped.connect(func(id, who): flips.append([id, who]))
	var downed := 0
	var rounds := 0
	while turf.control(zone) < 75.0 and rounds < 8:
		var standing := _holding(turf, zone)
		if standing.is_empty():
			rounds += 1
			turf.debug_refill(zone)
			await _tree.physics_frame
			continue
		standing[0].health.take(1000.0, Damage.MELEE, p)
		downed += 1
		if downed == 1:
			dt._check(CrewCatalog.provoked(CrewCatalog.ALL[0].id) and turf.control(zone) == 15.0,
				"the first one down provokes the crew and is +15 control (%.0f)" % turf.control(zone))
		await _tree.physics_frame
	_log("turf downed=%d refills=%d control=%.0f" % [downed, rounds, turf.control(zone)])
	dt._check(turf.control(zone) == 75.0 and turf.owner_of(zone) != "player", "five guys down: 75 control, still the crew's")
	turf.add_control(zone, 25.0, &"job")
	dt._check(turf.owner_of(zone) == "player" and flips == [[zone, "player"]], "a job's worth more flips the zone to the player (%s)" % [flips])
	_taken_zone = zone
	var pushes = main.pushes
	var point = pushes.points.get(zone) if pushes != null else null
	dt._check(point != null and is_instance_valid(point) and point.is_inside_tree(), "the taken zone's protection point appears")
	dt._check(GameState.rep >= GameState.RepCatalog.GAINS[&"zone_taken"], "and pays the zone's rep (%d)" % GameState.rep)
	await _tree.create_timer(1.5).timeout
	dt._check(_holding(turf, zone).is_empty(), "the crew's guys give up the corner")
	dt._check(turf.in_crew_zone == "", "the player's zone is no longer crew turf")
	GameState.crews = saved_crews
	GameState.rep = maxi(GameState.rep, rep0)
	p.health.max_hp = saved_hp
	p.health.revive(1.0)
	dt._calm_down()

func _holding(turf, zone: String) -> Array:
	return turf.guys.get(zone, []).filter(func(g): return is_instance_valid(g) and not g.is_queued_for_deletion() and g.holding())

## Task 20: holding turf. The zone the turf section took borders the crew's other
## zones, so it can be pushed on. With the player near, a push puts 3 to 5 hostile
## members on open ground at the zone's middle and the arrow points to it; downing them
## all beats it (push_defended rep, the push is over, the clock since a defense
## restarts). With the player far off, a push has no bodies but still drains control.
## The crew's standing and the zone's control are put back afterwards.
func _pushes() -> void:
	var p := _p
	var main = dt.get_parent()
	var turf = main.turf
	var pushes = main.pushes
	var zone := _taken_zone
	dt._check(pushes != null and zone != "" and turf.owner_of(zone) == "player", "the pushes run and the player holds a zone (%s)" % zone)
	if pushes == null or zone == "" or turf.owner_of(zone) != "player":
		return
	dt._check(turf.border_zone_ids().has(zone), "the taken zone borders the crew's turf")
	pushes.cancel()
	dt._calm_down()
	var saved_crews: Dictionary = GameState.crews.duplicate(true)
	var saved_hp: float = p.health.max_hp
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
	var rep0 := GameState.rep
	dt._check(pushes.start_push(zone), "a push starts on the zone")
	await _tree.create_timer(0.5).timeout
	var made: Array = pushes.standing()
	_log("push %s members=%d at %s street=%s" % [zone, made.size(), at, pushes.active.get("street", "")])
	dt._check(made.size() >= Pushes.MIN_MEMBERS and made.size() <= Pushes.MAX_MEMBERS, "3 to 5 members gather (%d)" % made.size())
	dt._check(made.all(func(g): return g.hostile_to_player and Vector2(g.global_position.x, g.global_position.z).distance_to(at) < 4.0),
		"hostile, at the zone's middle")
	var wp = _tree.get_first_node_in_group("waypoint")
	dt._check(wp != null and wp.target == "push", "the arrow points to the push, over anything else (%s)" % (wp.target if wp else "none"))
	for g in made:
		g.health.take(1000.0, Damage.MELEE, p)
	await _tree.create_timer(0.6).timeout
	dt._check(pushes.active.is_empty(), "all down: the push is over")
	dt._check(GameState.rep == rep0 + int(GameState.RepCatalog.GAINS[&"push_defended"]), "push_defended rep (%d -> %d)" % [rep0, GameState.rep])
	dt._check(GameState.since_defense < 1.0, "the calm after a defense starts")
	# Far off: no bodies, control still drains.
	var far: Vector2 = main._spawn_xz
	dt._check(turf.zones.distance_to(zone, far) > Pushes.DESPAWN_DIST, "the start is far from the pushed zone")
	p.global_position = Vector3(far.x, 0.6, far.y)
	await _tree.create_timer(0.3).timeout
	var c0: float = turf.control(zone)
	pushes.start_push(zone)
	await _tree.create_timer(2.6).timeout
	_log("push far control %.0f -> %.0f members=%d" % [c0, turf.control(zone), pushes.members.size()])
	dt._check(pushes.members.is_empty(), "no bodies with the player far off")
	dt._check(turf.control(zone) <= c0 - 2.0 and turf.owner_of(zone) == "player", "a far push still drains control (%.0f -> %.0f)" % [c0, turf.control(zone)])
	pushes.cancel()
	GameState.turf[zone].control = 100.0
	GameState.crews = saved_crews
	p.health.max_hp = saved_hp
	p.health.revive(1.0)
	dt._calm_down()

## Driving: take a parked car (car_theft heat), drive it 150 m along the streets with a
## scripted driver, stop and get out onto open ground beside it; then carjack a stopped
## traffic car (carjack heat, the driver runs, the car re-enters traffic far off) and
## get out again.
func _driving() -> void:
	var p := _p
	dt._calm_down()
	# Traffic only: a patrol car can't be carjacked.
	var tcars := _tree.get_nodes_in_group("traffic").filter(func(c): return not c.is_in_group("patrol"))
	var network: Array = tcars[0].network if not tcars.is_empty() else []
	dt._check(not network.is_empty(), "there are streets to drive")
	# A parked car with a long run of street ahead of it, clear of buildings.
	var car = null
	var route := PackedVector2Array()
	for c in dt._placed.cars:
		if c.taken:
			continue
		var at := Vector2(c.global_position.x, c.global_position.z)
		var f: Vector3 = c.global_basis.z
		for way in [Vector2(f.x, f.z), Vector2(-f.x, -f.z)]:
			var r := DriveRoute.along_streets(network, at, way, 240.0)
			# No turning round at a dead end in the stretch it drives: a U-turn on a narrow
			# street swings over the sidewalk, which the on-the-streets check below catches.
			if r.size() >= 2 and _route_len(r) > 200.0 and not _turns_round(r, 200.0) \
					and DriveRoute.clear_length(r, p.get_world_3d().direct_space_state) >= 180.0:
				car = c
				route = r
				break
		if car != null:
			break
	dt._check(car != null, "a parked car has 180 m of clear street ahead of it")
	if car == null:
		return
	var side: Vector3 = car.global_basis.x
	var by: Vector3 = car.global_position + side * 2.0 + Vector3(0, 0.5, 0)
	if not dt._places.is_open(Vector2(by.x, by.z)):
		by = car.global_position - side * 2.0 + Vector3(0, 0.5, 0)
	await _put_in_street(by, 0.3)
	var hud = _tree.get_first_node_in_group("hud")
	_log("car prompt: " + (hud.prompt_label.text if hud else ""))
	dt._check(p.nearest_car() == car and hud != null and hud.prompt_label.text.contains("Drive"), "by a parked car the prompt offers to drive it (%s)" % (hud.prompt_label.text if hud else ""))
	var heat0 := GameState.heat
	dt._check(p.enter_car(car), "the player gets into the parked car")
	var d = p.vehicle
	dt._check(d != null and p.in_vehicle() and car.taken and not car.visible, "the parked car is now the player's to drive")
	dt._check(GameState.heat >= heat0 + StreetRules.HEAT_EVENTS[&"car_theft"].heat * GameState.heat_scale - 0.5, "stealing it adds car_theft heat (%.1f -> %.1f)" % [heat0, GameState.heat])
	if d == null:
		return
	var driver := DriveRoute.new()
	driver.route = route
	driver.cruise = 12.0
	d.scripted = func(c, dl): return driver.controls(c, dl)
	var start: Vector3 = d.global_position
	# The budget is 40 s of simulated driving, counted in physics steps: a slow runner
	# drops frames and skips physics steps, so a game-time timer would give the car
	# fewer steps (less distance) for the same 40 s.
	var hz := float(Engine.physics_ticks_per_second)
	var steps := 0
	while d.odometer < 150.0 and steps < int(40.0 * hz):
		await _tree.physics_frame
		steps += 1
	var t := steps / hz
	await _tree.process_frame
	_log("drove %.0f m in %.1f s, %.0f m from the start, health %.0f, %s" % [d.odometer, t, d.global_position.distance_to(start), d.health, hud.speed_label.text if hud else ""])
	dt._check(d.odometer >= 150.0, "the car drove 150 m along the streets (%.0f m in %.1f s)" % [d.odometer, t])
	dt._check(d.global_position.distance_to(start) > 60.0 and not d.is_wrecked(), "it got somewhere, in one piece (%.0f m off, health %.0f)" % [d.global_position.distance_to(start), d.health])
	dt._check(dt._places.on_road(Vector2(d.global_position.x, d.global_position.z), 1.0), "it kept to the streets")
	dt._check(hud != null and hud.speed_label.visible and hud.speed_label.text.ends_with("MPH") and hud.prompt_label.text.contains("Get out"),
		"driving, the HUD shows the speed and how to get out (%s / %s)" % [hud.speed_label.text if hud else "", hud.prompt_label.text if hud else ""])
	var cam := _tree.root.get_viewport().get_camera_3d()
	dt._check(cam != null and cam.get_script() == load("res://scripts/vehicles/car_camera.gd") and cam.global_position.distance_to(d.global_position) < 12.0,
		"the chase camera follows the car")
	d.scripted = func(_c, _dl): return [-1.0, 0.0, true]
	steps = 0
	while absf(d.speed) > 0.5 and steps < int(5.0 * hz):  # 5 s of braking, in physics steps
		await _tree.physics_frame
		steps += 1
	dt._check(p.exit_car(), "the player gets out")
	await _tree.create_timer(0.3).timeout
	var xz := Vector2(p.global_position.x, p.global_position.z)
	_log("got out at %s, %.1f m from the car's side" % [xz, EnterExit.box_distance(d, p.global_position)])
	dt._check(not p.in_vehicle() and d.occupant == null and is_instance_valid(d), "on foot again, the car left where it stopped")
	# Open ground: nothing built over the spot (looking past the player's own body).
	var over := p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
		Vector3(xz.x, 150, xz.y), Vector3(xz.x, -1, xz.y), 1, [p.get_rid()]))
	dt._check((over.is_empty() or over.position.y < 0.5) and EnterExit.box_distance(d, p.global_position) > 0.3
		and EnterExit.box_distance(d, p.global_position) < 4.5, "standing on open ground beside the car")
	dt._check(p.is_on_floor() or absf(p.global_position.y) < 0.6, "on their feet on the ground (y %.2f)" % p.global_position.y)
	dt._check(hud != null and not hud.speed_label.visible, "the speed readout is gone on foot")
	dt._check(p.nearest_car() == d, "the car can be got back into (%s)" % _cars_by_player(d))
	d.recycle()
	await _tree.process_frame
	dt._check(not car.taken and car.visible, "once the car is recycled, the parked car is back at the curb")
	dt._calm_down()
	# Carjack: hold a traffic car still, stand by it, take it.
	var tc = null
	# One with no other car by the place to stand at, which could be the nearer one to take.
	var beside := func(c) -> Vector3: return c.global_position + c.global_basis.x * 2.2 + Vector3(0, 0.3, 0)
	var close := tcars.filter(func(c): return is_instance_valid(c) and c.global_position.distance_to(p.global_position) < 400.0)
	for c in close if not close.is_empty() else tcars.filter(func(c): return is_instance_valid(c)):
		if tc == null:
			tc = c
		if _room_from_cars(beside.call(c), c) > 8.0:
			tc = c
			break
	if tc == null:
		return
	tc.set_physics_process(false)
	tc._speed = 0.0
	await _put_in_street(beside.call(tc), 0.2, tc, EnterExit.REACH + 0.5)
	var peds0 := _tree.get_nodes_in_group("pedestrians").size()
	var at: Vector3 = tc.global_position
	heat0 = GameState.heat
	var there := _cars_by_player(tc)
	dt._check(p.nearest_car() == tc and p.enter_car(tc), "a stopped traffic car can be carjacked (%s)" % there)
	var j = p.vehicle
	dt._check(j != null and j.global_position.distance_to(at) < 0.5, "the player drives the carjacked car from where it stood")
	if j == null:  # nothing to try the rest with
		tc.set_physics_process(true)
		dt._calm_down()
		return
	dt._check(GameState.heat >= heat0 + StreetRules.HEAT_EVENTS[&"carjack"].heat * GameState.heat_scale - 0.5, "carjacking adds carjack heat (%.1f -> %.1f)" % [heat0, GameState.heat])
	dt._check(_tree.get_nodes_in_group("pedestrians").size() == peds0 + 1, "the driver gets out and runs")
	dt._check(tc.global_position.distance_to(at) > 100.0, "the traffic car re-enters traffic far away")
	tc.set_physics_process(true)
	# Busted at the wheel: out of the car first, onto open ground, then the arrest.
	var cash0 := GameState.cash
	var saved_weapons: Dictionary = p.inventory.to_save()
	GameState.bust()
	await _tree.create_timer(0.3).timeout
	dt._check(not p.in_vehicle() and j.occupant == null and EnterExit.box_distance(j, p.global_position) < 4.5 + 6.0,
		"busted at the wheel, the player is put out of the car beside it")
	GameState.add_cash(cash0 - GameState.cash)
	p.inventory.load_save(saved_weapons.weapons, saved_weapons.ammo)
	if is_instance_valid(j):
		j.recycle()
	dt._calm_down()

## A car chase while Hunted: the patrol car comes after the player's car and closes in;
## stopped, a patrol car boxes it in and it's a bust, out of the car first. Then,
## back at the wheel, out of every patrol car's sight for the level's time (the patrol
## cars are held far off and no cops on foot are sent, so nothing else can end it
## first): "Lost them.", heat cooling again and the extra cars leaving.
func _pursuit() -> void:
	var p := _p
	dt._calm_down()
	var director: Node = dt.get_parent().get("_cops")
	var tcars := _tree.get_nodes_in_group("traffic").filter(func(c): return not c.is_in_group("patrol"))
	dt._check(director != null and director.patrol != null and not tcars.is_empty(), "the cop director runs a patrol car")
	if director == null or director.patrol == null or tcars.is_empty():
		return
	var network: Array = tcars[0].network
	var space := p.get_world_3d().direct_space_state
	# No cops on foot this section (the director brings none without its places), so
	# only the patrol cars can see, chase, box in or lose the car.
	var places = director.places
	director.places = null
	_send_cops_away()
	# A long clear street, nearest the middle of the map first.
	var route := PackedVector2Array()
	var cands := []
	for st in network:
		if st.w < 10.0:
			continue
		for i in st.pts.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(Vector2.ZERO, st.pts[i], st.pts[i + 1])
			cands.append([q, (st.pts[i + 1] - st.pts[i]).normalized()])
	cands.sort_custom(func(a, b): return a[0].length() < b[0].length())
	for c in cands.slice(0, 30):
		for way in [c[1], -c[1]]:
			var r := DriveRoute.along_streets(network, c[0], way, 260.0)
			if r.size() >= 2 and DriveRoute.clear_length(r, space) >= 200.0:
				route = r
				break
		if not route.is_empty():
			break
	dt._check(route.size() >= 2, "a clear street for the chase")
	if route.size() < 2:
		director.places = places
		return
	# The car starts 70 m along the route, the patrol car at its start, behind it.
	var k := 1
	var along := 0.0
	while k < route.size() - 2 and along < 70.0:
		along += route[k - 1].distance_to(route[k])
		k += 1
	var f := (route[k] - route[k - 1]).normalized()
	var car: Node3D = load("res://scripts/vehicles/drivable_car.gd").new()
	car.transform = Transform3D(Basis(Vector3.UP, atan2(f.x, f.y)), Vector3(route[k - 1].x, 0.02, route[k - 1].y))
	tcars[0].get_parent().add_child(car)
	await _tree.physics_frame
	dt._check(p.enter_car(car), "at the wheel for the chase")
	var driver := DriveRoute.new()
	driver.route = route.slice(k - 1)
	driver.cruise = 6.0
	car.scripted = func(c, dl): return driver.controls(c, dl)
	var patrol: Node3D = director.patrol
	var f0 := (route[1] - route[0]).normalized()
	patrol.global_position = Vector3(route[0].x, 0.08, route[0].y)
	patrol.rotation.y = atan2(f0.x, f0.y)
	patrol.snap_to_road()
	GameState.heat = 80.0
	GameState.heat_changed.emit(GameState.heat)
	var cash0 := GameState.cash
	var saved_weapons: Dictionary = p.inventory.to_save()
	var busts0 := GameState.busts
	var boxed0: int = director.boxed_busts
	var d0 := patrol.global_position.distance_to(car.global_position)
	var t := 0.0
	var closest := d0
	while t < 20.0:
		await _tree.create_timer(0.25).timeout
		t += 0.25
		_send_cops_away()
		for c in director.patrol_cars():
			closest = minf(closest, c.global_position.distance_to(car.global_position))
		if closest < 12.0:
			break
	_log("patrol car %.0f m -> %.0f m behind in %.1f s, direct %s, lights %s, patrol cars %d" % [d0, closest, t, patrol.direct, patrol.lights, director.patrol_cars().size()])
	dt._check(director.pursuit.chasing and patrol.pursuing and patrol.lights, "Hunted at the wheel: the patrol car gives chase, lights on")
	dt._check(closest < 12.0 and closest < d0 - 30.0, "it closes in on the car (%.0f m -> %.0f m)" % [d0, closest])
	dt._check(GameState.heat >= 79.0, "chased, heat holds (%.1f)" % GameState.heat)
	# Stop the car: the patrol car boxes it in.
	car.scripted = func(_c, _dl): return [-1.0, 0.0, true]
	t = 0.0
	while director.boxed_busts == boxed0 and t < 20.0:
		await _tree.create_timer(0.25).timeout
		t += 0.25
		_send_cops_away()
	_log("boxed in after %.1f s" % t)
	dt._check(director.boxed_busts == boxed0 + 1 and GameState.busts == busts0 + 1, "stopped with a patrol car against it: boxed in and busted")
	dt._check(not p.in_vehicle() and car.occupant == null and is_instance_valid(car), "busted on foot, the car left where it stopped")
	dt._check(EnterExit.box_distance(car, p.global_position) < 6.0, "pulled out beside it (%.1f m)" % EnterExit.box_distance(car, p.global_position))
	GameState.add_cash(cash0 - GameState.cash)
	p.inventory.load_save(saved_weapons.weapons, saved_weapons.ammo)
	await _tree.create_timer(0.5).timeout
	# Back in, Hunted again, every patrol car held far off: lose them in 20 s. That
	# includes any extra car that joined the chase above and is still close by (an
	# extra only leaves once out of sight, and the heat goes straight back up).
	dt._check(p.enter_car(car), "back at the wheel")
	car.scripted = func(_c, _dl): return [-1.0, 0.0, true]
	var nearest := INF
	for c in director.patrol_cars():
		director._place_car(c, Pursuit.EXTRA_AWAY, director.EXTRA_RING)
		c.pinned = true
		nearest = minf(nearest, c.global_position.distance_to(car.global_position))
	dt._check(nearest > Pursuit.SIGHT_RANGE, "every patrol car is held out of sight range (nearest %.0f m)" % nearest)
	var toasts := []
	var on_toast := func(s: String): toasts.append(s)
	GameState.toast.connect(on_toast)
	GameState.heat = 80.0
	GameState.heat_changed.emit(GameState.heat)
	# Counted in physics steps, as the pursuit counts them: each wait below runs over by up
	# to a frame, which on a busy machine added up to more than a second over the 20.
	var since := Engine.get_physics_frames()
	t = 0.0
	var extras_seen := 0
	while not director.pursuit.lost and t < 30.0:
		await _tree.create_timer(0.25).timeout
		t = float(Engine.get_physics_frames() - since) / Engine.physics_ticks_per_second
		_send_cops_away()
		for c in director.patrol_cars():
			c.pinned = true  # held where it came in, 120 m+ off: out of sight
		extras_seen = maxi(extras_seen, director.extras.size())
	var level_time: float = Pursuit.LOSE_AFTER[3]
	_log("lost them after %.2f s (Hunted: %.0f s), extra cars %d, heat %.1f" % [t, level_time, extras_seen, GameState.heat])
	dt._check(extras_seen >= 1, "Hunted brings a second patrol car")
	dt._check(director.pursuit.lost and t >= level_time - 0.3 and t <= level_time + 1.0, "out of sight for 20 s while Hunted: lost them (%.2f s)" % t)
	dt._check(GameState.heat >= 79.0, "heat held right up to then (%.1f)" % GameState.heat)
	dt._check("Lost them." in toasts, "the HUD says \"Lost them.\"")
	var heat_lost := GameState.heat
	t = 0.0
	while t < 9.0:
		await _tree.create_timer(0.5).timeout
		t += 0.5
		_send_cops_away()
	dt._check(GameState.heat < heat_lost - 1.0, "then heat cools as usual (%.1f -> %.1f)" % [heat_lost, GameState.heat])
	dt._check(director.extras.is_empty(), "and the extra patrol cars leave")
	GameState.toast.disconnect(on_toast)
	patrol.pinned = false
	director.places = places
	car.scripted = Callable()
	p.exit_car(true)
	if is_instance_valid(car):
		car.recycle()
	dt._calm_down()

## Any cops on foot leave, so a test of the car chase isn't ended by an arrest on foot.
func _send_cops_away() -> void:
	for c in _tree.get_nodes_in_group("cops"):
		c.queue_free()

## True if the route doubles back (a turn of more than about 120 degrees) within its first
## `within` metres: DriveRoute.along_streets turns round at a dead end.
func _turns_round(r: PackedVector2Array, within: float) -> bool:
	var along := 0.0
	for i in range(1, r.size() - 1):
		along += r[i - 1].distance_to(r[i])
		if along > within:
			return false
		var a := r[i] - r[i - 1]
		if a.length() < 0.5:
			continue
		# Against the next few legs too: a U-turn can be a short step across the street
		# between two right angles.
		for j in range(i, mini(i + 3, r.size() - 1)):
			var b := r[j + 1] - r[j]
			if b.length() > 0.5 and a.normalized().dot(b.normalized()) < -0.5:
				return true
	return false

## Puts the player down at `at`, out in the street, for `secs`: once no traffic car is on that
## spot, and with the traffic held still, so that none runs into them there. `but` is a car
## already held for the step, which stays held.
func _put_in_street(at: Vector3, secs: float, but: Node3D = null, room := 1.0) -> void:
	var cars := _tree.get_nodes_in_group("traffic").filter(func(c): return c != but)
	var steps := 0
	while steps < 10 * Engine.physics_ticks_per_second and cars.any(func(c): return is_instance_valid(c) and EnterExit.box_distance(c, at) < room):
		await _tree.physics_frame
		steps += 1
	var held := cars.filter(func(c): return is_instance_valid(c) and c.is_physics_processing())
	for c in held:
		c.set_physics_process(false)
	_p.global_position = at
	await _tree.create_timer(secs).timeout
	for c in held:
		if is_instance_valid(c):
			c.set_physics_process(true)

## How far the nearest car but `own` is from `at`: driven, parked or in traffic.
func _room_from_cars(at: Vector3, own: Node3D) -> float:
	var room := INF
	for group in ["drivable", "parked_cars", "traffic"]:
		for c in _tree.get_nodes_in_group(group):
			if c != own and c is Node3D and c.is_visible_in_tree():
				room = minf(room, EnterExit.box_distance(c, at))
	return room

## Where the player stands, how near the car `own` is and whether it can be taken, and which car
## is the nearest that can be.
func _cars_by_player(own: Node3D) -> String:
	var tell := func(c) -> String:
		return "none in reach" if c == null else "%s %.2f m off at %.1f m/s" % [EnterExit.kind_of(c), EnterExit.box_distance(c, _p.global_position), c.speed if c.is_in_group("drivable") else c.current_speed() if c.has_method("current_speed") else 0.0]
	return "player at %s, the car: %s%s, %s; nearest: %s" % [_p.global_position.snapped(Vector3.ONE * 0.01), tell.call(own), ", health %.0f" % own.health if own.get("health") != null else "", "can be taken" if EnterExit.can_take(own) else "can't be taken", "the same" if _p.nearest_car() == own else tell.call(_p.nearest_car())]

func _route_len(r: PackedVector2Array) -> float:
	var n := 0.0
	for i in r.size() - 1:
		n += r[i].distance_to(r[i + 1])
	return n

# ---------------------------------------------------------------- the slice jobs

## Task 24: each of the five slice jobs (the delivery is _courier) taken from its contact
## and completed with scripted moves. Rep is set for each contact's level; the zone the
## turf section took is the one the defense holds. The player can't be put down here.
func _jobs() -> void:
	var p := _p
	var jobs = dt._placed.get("jobs")
	var lenny = dt._placed.get("courier")
	var dot = dt._placed.get("dot")
	dt._check(jobs != null and lenny != null and dot != null, "the job runner and both contacts are placed")
	if jobs == null or lenny == null or dot == null:
		return
	if p.in_vehicle():
		p.exit_car(true)
	var saved_hp: float = p.health.max_hp
	p.health.max_hp = 1e9
	p.health.hp = 1e9
	var rep0 := GameState.rep
	dt.get_parent().pushes.cancel()
	await _job_steal(jobs, lenny)
	await _job_collect(jobs, lenny)
	await _job_beat_down(jobs, dot)
	await _job_defend(jobs, dot)
	GameState.rep = maxi(GameState.rep, rep0)
	GameState.rep_changed.emit(GameState.rep)
	p.health.max_hp = saved_hp
	p.health.revive(1.0)
	dt._calm_down()

## Sets the rep to `rep`, walks up to a contact and takes what they offer (talk, then
## take). Returns the job id taken ("" if none).
func _take_from(contact: Node3D, rep: int) -> String:
	dt._calm_down()
	GameState.job_wait = {}
	GameState.rep = rep
	GameState.rep_changed.emit(rep)
	_p.global_position = contact.global_position + Vector3(0, 0.5, 0)
	await _tree.create_timer(0.3).timeout
	contact.use(_p)
	contact.use(_p)
	return str(GameState.job.get("id", ""))

## The runner's done signal, collected, so a check can see a job paid exactly once.
func _watch_done(jobs) -> Array:
	var finished: Array = []
	jobs.done.connect(func(id): finished.append(id))
	return finished

## Lenny's special order: steal the orange truck (car_theft heat), drive it to the body
## shop. The drive itself is the driving section's: here the truck is put at the door.
func _job_steal(jobs, lenny) -> void:
	var p := _p
	var id := await _take_from(lenny, GameState.RepCatalog.LEVELS[1])
	_log("job %s from Lenny" % id)
	dt._check(id == "steal_order", "at rep level 1 Lenny offers the special order (%s)" % id)
	if id != "steal_order":
		jobs.fail("stopped")
		return
	var car: Node3D = jobs.spawned[0] if not jobs.spawned.is_empty() else null
	var spot = dt._placed.get("order_car")
	dt._check(car != null and car.is_in_group("parked_cars") and car.get_meta("job_tag") == "steal_order"
		and car.global_position.distance_to(spot.global_position) < 0.5 and not car.alarm,
		"the order's truck waits at its curb, tagged for the job")
	if car == null:
		jobs.fail("stopped")
		return
	await _tree.process_frame
	await _tree.process_frame
	var wp = _tree.get_first_node_in_group("waypoint")
	dt._check(wp != null and wp.target == "job" and jobs.marker.global_position.distance_to(car.global_position) < 0.5,
		"the arrow shows the truck: " + jobs.objective())
	var side: Vector3 = car.global_basis.x
	p.global_position = car.global_position + side * 2.0 + Vector3(0, 0.5, 0)
	if not dt._places.is_open(Vector2(p.global_position.x, p.global_position.z)):
		p.global_position = car.global_position - side * 2.0 + Vector3(0, 0.5, 0)
	await _tree.create_timer(0.3).timeout
	var heat0 := GameState.heat
	dt._check(p.nearest_car() == car and p.enter_car(car), "the player takes the truck")
	dt._check(GameState.heat >= heat0 + StreetRules.HEAT_EVENTS[&"car_theft"].heat * GameState.heat_scale - 0.5,
		"taking it is car theft, heat as ever (%.1f -> %.1f)" % [heat0, GameState.heat])
	await _tree.process_frame
	await _tree.process_frame
	dt._check(GameState.job.get("step") == 1 and jobs.objective().contains("Brisk"), "in the truck, the next step is the body shop: " + jobs.objective())
	var d = p.vehicle
	var garage: Node3D = dt._placed.get("garage")
	if d == null or garage == null:
		jobs.fail("stopped")
		return
	var finished := _watch_done(jobs)
	var cash0 := GameState.cash
	var door := garage.global_position + garage.global_basis.z * 3.0
	d.speed = 0.0
	d.velocity = Vector3.ZERO
	d.global_transform = Transform3D(garage.global_basis.rotated(Vector3.UP, PI / 2), Vector3(door.x, 0.02, door.z))
	await _tree.create_timer(0.4).timeout
	_log("order at the garage: %s" % [finished])
	dt._check(finished == ["steal_order"] and GameState.cash == cash0 + JobCatalog.by_id("steal_order").pay and GameState.jobs_done.has("steal_order"),
		"at the body shop's door the order pays $%d once" % (GameState.cash - cash0))
	await _tree.process_frame
	dt._check(not is_instance_valid(car) and _tree.get_nodes_in_group("job_spawn").is_empty() and is_instance_valid(d) and p.in_vehicle(),
		"the parked truck it spawned is gone; the stolen one is still the player's")
	p.exit_car(true)
	if is_instance_valid(d):
		d.recycle()
	dt._calm_down()

## Lenny's back rent: stand at the shop front in crew turf till the owner pays, or till
## the two he calls are down. Logs which way the fixed roll went.
func _job_collect(jobs, lenny) -> void:
	var p := _p
	var id := await _take_from(lenny, GameState.RepCatalog.LEVELS[2])
	_log("job %s from Lenny" % id)
	dt._check(id == "collect", "at rep level 2 Lenny offers the back rent (%s)" % id)
	if id != "collect":
		jobs.fail("stopped")
		return
	var turf = dt.get_parent().turf
	var shop: Vector2 = jobs.step_place()
	var zone: String = turf.zone_at(shop)
	var trouble: bool = GameState.job.flags.has("trouble")
	_log("collect at %s zone %s trouble=%s" % [shop, zone, trouble])
	dt._check(turf.crew_held(zone) and dt.get_parent().can_stand_at(shop), "the shop front is on a sidewalk in crew turf (%s)" % zone)
	dt._check(CrewCatalog.provoked("vesper"), "a job against the crew turns it for good")
	var c0: float = turf.control(zone)
	var finished := _watch_done(jobs)
	var cash0 := GameState.cash
	var t := 0.0
	while GameState.job.get("step", -1) == 0 and t < 8.0:
		p.global_position = Vector3(shop.x, 0.6, shop.y)  # stays in the doorway, whoever shoves
		await _tree.create_timer(0.25).timeout
		t += 0.25
	if trouble:
		var friends: Array = jobs.spawned.duplicate()
		dt._check(friends.size() == 2 and friends.all(func(g): return g.is_in_group("crew_members") and g.hostile_to_player),
			"the owner made a call: two of the crew show up (%d)" % friends.size())
		# Away from the door first: anyone still standing in it when the last one goes down
		# has collected the rent a moment later, and there is no step left to look at.
		var away := shop + Vector2.RIGHT * JobCatalog.REACH * 2.0
		var clear := false
		for k in 16:
			var q := shop + Vector2.RIGHT.rotated(TAU * k / 16.0) * JobCatalog.REACH * 2.0
			if dt.get_parent().can_stand_at(q):
				away = q
				clear = true
				break
		dt._check(clear, "there is somewhere to stand away from the shop door (%s)" % away)
		p.global_position = Vector3(away.x, 0.6, away.y)
		for g in friends:
			g.health.take(1000.0, Damage.MELEE, p)
		await _tree.create_timer(0.3).timeout
		dt._check(GameState.job.get("step") == 2, "both down: back to the owner")
		p.global_position = Vector3(shop.x, 0.6, shop.y)
		await _tree.create_timer(0.3).timeout
	_log("collect paid: %s after %.2f s" % [finished, t])
	dt._check(finished == ["collect"] and GameState.cash == cash0 + JobCatalog.by_id("collect").pay,
		"the owner pays the $%d (%s)" % [GameState.cash - cash0, "after a fight" if trouble else "outright"])
	dt._check(turf.control(zone) >= c0 + Turf.GAINS[&"job"] - 0.01 or turf.owner_of(zone) == "player", "the job counts toward the zone (%.0f -> %.0f)" % [c0, turf.control(zone)])
	await _tree.process_frame
	dt._check(_tree.get_nodes_in_group("job_spawn").is_empty(), "nobody the job brought is left")
	dt._calm_down()

## Dot's beat-down: Wick Danner, in crew turf, knocked out with fists for the full pay.
func _job_beat_down(jobs, dot) -> void:
	var p := _p
	var id := await _take_from(dot, GameState.RepCatalog.LEVELS[2])
	_log("job %s from Dot" % id)
	dt._check(id == "beat_down", "at rep level 2 Dot offers the beat-down (%s)" % id)
	if id != "beat_down":
		jobs.fail("stopped")
		return
	var wick: Node3D = jobs.spawned[0] if not jobs.spawned.is_empty() else null
	var turf = dt.get_parent().turf
	dt._check(wick != null and wick.get_meta("job_name", "") == "Wick Danner" and wick.hostile_to_player
		and turf.crew_held(turf.zone_at(Vector2(wick.global_position.x, wick.global_position.z))),
		"Wick Danner is out in crew turf, hostile")
	if wick == null:
		jobs.fail("stopped")
		return
	await _tree.process_frame
	await _tree.process_frame
	dt._check(jobs.marker.global_position.distance_to(wick.global_position) < 1.0, "the arrow points at him")
	p.global_position = wick.global_position + Vector3(2.0, 0.5, 0)
	var finished := _watch_done(jobs)
	var cash0 := GameState.cash
	var heat0 := GameState.heat
	wick.health.take(1000.0, Damage.MELEE, p)
	await _tree.create_timer(0.3).timeout
	dt._check(finished == ["beat_down"] and GameState.cash == cash0 + JobCatalog.by_id("beat_down").pay and GameState.heat < heat0 + 20.0,
		"knocked out with fists: the full $%d, no kill heat (%.1f -> %.1f)" % [GameState.cash - cash0, heat0, GameState.heat])
	await _tree.process_frame
	dt._check(not is_instance_valid(wick) and _tree.get_nodes_in_group("job_spawn").is_empty(), "and he is taken off the street")
	dt._calm_down()

## Dot's defense, on the zone the turf section took: the crew comes in waves while the
## player holds the spot. The first wave comes in real time; the rest of the minute is
## run on with the runner's tick.
func _job_defend(jobs, dot) -> void:
	var p := _p
	var turf = dt.get_parent().turf
	dt._check(_taken_zone != "" and turf.owner_of(_taken_zone) == "player", "the player holds a zone to defend (%s)" % _taken_zone)
	var id := await _take_from(dot, GameState.RepCatalog.LEVELS[3])
	_log("job %s from Dot" % id)
	dt._check(id == "defend", "at rep level 3 Dot offers the defense (%s)" % id)
	if id != "defend":
		jobs.fail("stopped")
		return
	var spot: Vector2 = jobs.step_place()
	dt._check(turf.owner_of(turf.zone_at(spot)) == "player", "the spot is in the player's zone (%s)" % turf.zone_at(spot))
	p.global_position = Vector3(spot.x, 0.6, spot.y)
	var t := 0.0
	while jobs.spawned.is_empty() and t < 6.0:
		p.global_position = Vector3(spot.x, 0.6, spot.y)
		await _tree.create_timer(0.25).timeout
		t += 0.25
	var first: Array = jobs.spawned.duplicate()
	_log("defend first wave %d after %.2f s, step %s" % [first.size(), t, GameState.job.get("step")])
	dt._check(GameState.job.get("step") == 1 and first.size() == 2 and first.all(func(g): return g.hostile_to_player and g.is_in_group("crew_members")),
		"holding the spot, the first wave of two comes for the player")
	var finished := _watch_done(jobs)
	var cash0 := GameState.cash
	var rep0 := GameState.rep
	p.global_position = Vector3(spot.x, 0.6, spot.y)
	jobs.tick(28.0, p.global_position, false)
	dt._check(jobs.spawned.size() == 4, "half a minute in, the second wave (%d in all)" % jobs.spawned.size())
	jobs.tick(30.0, p.global_position, false)
	dt._check(finished == ["defend"] and GameState.cash == cash0 + JobCatalog.by_id("defend").pay
		and GameState.rep == rep0 + int(GameState.RepCatalog.GAINS[&"job"]) + int(GameState.RepCatalog.GAINS[&"push_defended"]),
		"a minute held: $%d, and the rep of a job and a push defended (+%d)" % [GameState.cash - cash0, GameState.rep - rep0])
	await _tree.process_frame
	dt._check(_tree.get_nodes_in_group("job_spawn").is_empty(), "the waves are gone")
	dt._calm_down()

## The map screen and its waypoint: the map opens paused (and the pause menu won't open
## over it), a click sets a waypoint the arrow and minimap then point to, a click on it
## clears it, and walking within 10 m of a new one clears it by itself.
func _map() -> void:
	var p := _p
	if p.in_vehicle():
		p.exit_car(true)
	var screen = _tree.get_first_node_in_group("map_screen")
	var wp = _tree.get_first_node_in_group("waypoint")
	var mm = _tree.get_first_node_in_group("minimap")
	var menu = _tree.get_first_node_in_group("pause_menu")
	dt._check(screen != null and wp != null and mm != null, "the map screen, the arrow and the minimap are up")
	if screen == null or wp == null or mm == null:
		return
	dt._check(mm.visible and mm.draw_ops > 0 and mm.draw_ops < mm.MAX_DRAWS, "the minimap draws within its budget (%d calls)" % mm.draw_ops)
	# The map action opens it and closes it again, as a key press would.
	var press := InputEventAction.new()
	press.action = "map"
	press.pressed = true
	dt.get_viewport().push_input(press)
	dt._check(screen.is_open() and _tree.paused, "the map action opens the map and pauses the world")
	dt.get_viewport().push_input(press)
	dt._check(not screen.is_open() and not _tree.paused, "and again closes it")
	dt._check(screen.open() and screen.is_open() and _tree.paused, "the map opens and pauses the world")
	if menu != null:
		menu.open()
		dt._check(not menu.is_open(), "the pause menu won't open over the map")
	# A street point 60 to 120 m off, where the click goes.
	var from := Vector2(p.global_position.x, p.global_position.z)
	var goal := from
	for ss in dt.get_parent()._builder.street_samples:
		var d: float = ss.p.distance_to(from)
		if d > 60.0 and d < 120.0:
			goal = ss.p
			break
	var view = screen.view
	var px: Vector2 = view.world_to_view(goal)
	dt._check(screen.click(px) and wp.map_target != null and wp.map_target.distance_to(goal) < 0.5,
		"a click on the map sets the waypoint there (%s)" % [wp.map_target])
	dt._check(not screen.click(px + Vector2(6, -4)) and wp.map_target == null, "a click on the waypoint clears it")
	screen.click(px)
	screen.close()
	dt._check(not _tree.paused and not screen.is_open(), "closing the map unpauses the world")
	if menu != null:
		menu.open()
		dt._check(menu.is_open() and not screen.open(), "and the map won't open over the pause menu")
		menu.close()
	await _tree.process_frame
	await _tree.process_frame
	_log("map waypoint at %s, arrow on %s" % [goal, wp.target])
	dt._check(wp.target == "map" and wp.target_xz != null and wp.target_xz.distance_to(goal) < 0.5,
		"the arrow points to the map waypoint (%s)" % wp.target)
	dt._check(mm.arrow_target() != null and mm.arrow_target().distance_to(goal) < 0.5, "so does the minimap")
	p.global_position = Vector3(goal.x + 6.0, 0.6, goal.y)
	await _tree.process_frame
	await _tree.process_frame
	dt._check(wp.map_target == null and wp.target != "map", "within 10 m the waypoint clears itself (arrow now on %s)" % wp.target)
