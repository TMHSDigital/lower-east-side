extends RefCounted
## The patrol car (scripts/patrol_car.gd) and how cop_director.gd runs it: it spots
## you only when you're Noticed or worse, within 30 m, in plain sight, once per
## cooldown; a sighting adds a little heat but never a whole level; its lights by
## heat level; it never drives into you; on a chase it heads your way at corners;
## and while you're Wanted it pulls over and lets the next cop out at the curb.

const GROUP := "patrol"
const PatrolCar := preload("res://scripts/patrol_car.gd")
const Director := preload("res://scripts/cop_director.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")

class FakePlaces extends RefCounted:
	var street_samples := []
	func is_open(_p: Vector2, _traffic_blocks := false) -> bool:
		return true

static func run(t: SceneTree) -> void:
	var state: Node = t.root.get_node("GameState")
	var saved := [state.heat, state.heat_scale]
	state.heat_scale = 1.0

	# Spotting: Noticed or worse, within 30 m, a clear view, no cooldown running.
	t._check(not PatrolCar.can_spot(0, 5.0, true, 0.0), "a Calm player is never spotted")
	t._check(PatrolCar.can_spot(1, 25.0, true, 0.0), "a Noticed player in plain sight 25 m off is spotted")
	t._check(PatrolCar.can_spot(3, 30.0, true, 0.0), "a Hunted player 30 m off is spotted")
	t._check(not PatrolCar.can_spot(2, 31.0, true, 0.0), "past 30 m the car can't make you out")
	t._check(not PatrolCar.can_spot(2, 10.0, false, 0.0), "a wall between you hides you")
	t._check(not PatrolCar.can_spot(2, 10.0, true, 3.0), "no second sighting while the cooldown runs")

	# A sighting's heat: a little, and never enough to reach the next level.
	t._check(PatrolCar.spot_heat(30.0) == PatrolCar.SPOT_HEAT and PatrolCar.SPOT_HEAT <= 5.0, "a sighting adds a little heat")
	t._check(PatrolCar.spot_heat(48.0) + 48.0 < 50.0, "a sighting can't turn Noticed into Wanted")
	t._check(PatrolCar.spot_heat(74.9) == 0.0, "right below Hunted a sighting adds nothing")
	t._check(PatrolCar.spot_heat(60.0) == PatrolCar.SPOT_HEAT, "while Wanted it adds the same little bit")

	# Lights by heat level.
	t._check(not PatrolCar.lights_for(0, 0.0), "Calm: lights off, even right after a sighting")
	t._check(PatrolCar.lights_for(1, 1.0), "Noticed: lights on just after a sighting")
	t._check(not PatrolCar.lights_for(1, PatrolCar.LIGHTS_HOLD + 0.1), "Noticed: lights off again a while after")
	t._check(not PatrolCar.lights_for(1, INF), "Noticed, never spotted: lights off")
	t._check(PatrolCar.lights_for(2, INF) and PatrolCar.lights_for(3, INF), "Wanted and Hunted: lights on")
	t._check(PatrolCar.flash_side(0.0) == 0 and PatrolCar.flash_side(PatrolCar.FLASH * 1.5) == 1 \
		and PatrolCar.flash_side(PatrolCar.FLASH * 2.5) == 0, "the light bar flashes red, blue, red")

	# The siren whoop is made once, in code, and is short.
	var whoop := PatrolCar.siren_stream()
	t._check(whoop != null and whoop == PatrolCar.siren_stream(), "the siren whoop is made once and shared")
	t._check(whoop.get_length() > 0.4 and whoop.get_length() < 1.2, "the whoop is short (%.2f s)" % whoop.get_length())

	# Drop-off distance.
	t._check(not PatrolCar.drop_ok(5.0) and PatrolCar.drop_ok(30.0) and not PatrolCar.drop_ok(400.0),
		"a cop is let out neither on top of you nor far away")

	# The cooldown, on a car that isn't in the tree.
	var loose = PatrolCar.new()
	t._check(loose.sighting(1, 10.0, true), "the first look spots you")
	t._check(not loose.sighting(1, 10.0, true), "an instant later: cooldown, no second sighting")
	loose.tick(PatrolCar.SPOT_COOLDOWN - 1.0)
	t._check(not loose.sighting(3, 10.0, true), "still cooling down a second before the end")
	loose.tick(1.1)
	t._check(loose.sighting(1, 10.0, true) and loose.sightings == 2, "after the cooldown it can spot you again")
	loose.free()

	# A car on a straight 200 m street along +X (half width 5), a player near it.
	var player := CharacterBody3D.new()
	t.root.add_child(player)
	var car = PatrolCar.new()
	car.player = player
	t.root.add_child(car)
	t._check(car.is_in_group("traffic") and car.is_in_group("patrol"), "the patrol car drives with the traffic")
	t._check(car.find_child("LightBar", false, false) != null, "the patrol car has a light bar")
	car.start(PackedVector2Array([Vector2(0, 0), Vector2(200, 0)]), 5.0, 0, 1)
	car._t = 50.0
	car._apply()
	var cp: Vector3 = car.global_position

	# Never runs you over: stops for you close in front, not for you behind or on the sidewalk.
	player.global_position = cp + Vector3(3.0, 0, 0)
	t._check(car._blocker() == TrafficCar.BLOCK_PLAYER, "it stops for the player just ahead")
	player.global_position = cp + Vector3(4.0, 0, 1.6)
	t._check(car._blocker() == TrafficCar.BLOCK_PLAYER, "it stops for the player close ahead off its lane line")
	player.global_position = cp + Vector3(-4.0, 0, 0)
	t._check(car._blocker() == TrafficCar.BLOCK_NONE, "it doesn't stop for the player behind it")
	player.global_position = cp + Vector3(2.0, 0, 6.0)
	t._check(car._blocker() == TrafficCar.BLOCK_NONE, "it doesn't stop for the player on the sidewalk")
	player.global_position = cp + Vector3(3.0, 5.4, 0)
	t._check(car._blocker() == TrafficCar.BLOCK_NONE, "nor for one on a footbridge over the road")

	# Lights per heat level, on the car itself.
	player.global_position = cp + Vector3(-60.0, 0, 6.0)  # out of range
	state.heat = 0.0
	car._physics_process(0.02)
	t._check(not car.lights, "Calm: the car cruises with its lights off")
	state.heat = 30.0
	car._physics_process(0.02)
	t._check(not car.lights, "Noticed but unseen: lights still off")
	state.heat = 55.0
	car._physics_process(0.02)
	t._check(car.lights, "Wanted: lights on")
	state.heat = 80.0
	car._physics_process(0.02)
	t._check(car.lights, "Hunted: lights on")

	# A sighting: Noticed, in plain sight 15 m off.
	var toasts := []
	var on_toast := func(text: String): toasts.append(text)
	state.toast.connect(on_toast)
	state.heat = 30.0
	car._physics_process(0.02)
	cp = car.global_position
	player.global_position = cp + Vector3(-15.0, 0, 6.0)
	car._look_t = 0.0
	car._physics_process(0.3)
	t._check(car.sightings == 1, "a Noticed player 15 m off in plain sight is spotted")
	t._check(state.heat > 30.0 and state.heat <= 30.0 + PatrolCar.SPOT_HEAT, "the sighting adds a little heat (%.1f)" % state.heat)
	t._check(state.heat_level() == 1, "and doesn't make you Wanted")
	t._check(PatrolCar.TOAST in toasts, "the HUD says the patrol car spotted you")
	t._check(car.lights and car.whoops == 1, "it flips its lights on and gives a whoop")
	var heat_after: float = state.heat
	car._look_t = 0.0
	car._physics_process(0.3)
	t._check(car.sightings == 1 and state.heat == heat_after, "one sighting per cooldown: no more heat")
	state.toast.disconnect(on_toast)

	# On a chase it takes the street towards you at a corner.
	var a := {"pts": PackedVector2Array([Vector2(0, 0), Vector2(50, 0)]), "w": 10.0}
	var b := {"pts": PackedVector2Array([Vector2(50, 0), Vector2(50, 60)]), "w": 10.0}
	var c := {"pts": PackedVector2Array([Vector2(50, 0), Vector2(50, -60)]), "w": 10.0}
	car.network = [a, b, c]
	car.start(a.pts, 5.0, 0, 1)
	player.global_position = Vector3(55, 0, 50)
	state.heat = 55.0
	var towards := 0
	for i in 40:
		var plan: Dictionary = car._pick_next()
		if not plan.opt.is_empty() and plan.opt[0] == b:
			towards += 1
	t._check(towards >= 26, "on a chase it mostly turns towards the player (%d of 40)" % towards)
	car.network = []

	# The drop-off: Wanted, the car 30 m from the player, no cops yet.
	car.start(PackedVector2Array([Vector2(0, 0), Vector2(200, 0)]), 5.0, 0, 1)
	car._t = 50.0
	car._speed = 0.0
	car._apply()
	cp = car.global_position
	player.global_position = cp + Vector3(30.0, 0, 7.0)
	var city := Node3D.new()
	t.root.add_child(city)
	var places := FakePlaces.new()
	places.street_samples = [{"p": Vector2(cp.x + 60.0, 7.0)}]
	var director = Director.new()
	director.player = player
	director.city = city
	director.places = places
	director.patrol = car
	t.root.add_child(director)
	toasts.clear()
	state.toast.connect(on_toast)
	state.heat = 55.0
	director._physics_process(1.1)
	var cops := city.get_children().filter(func(n): return n.is_in_group("cops"))
	t._check(cops.size() == 1, "Wanted: a cop is brought in")
	if cops.size() == 1:
		var cop_p: Vector3 = cops[0].global_position
		t._check(Vector2(cop_p.x, cop_p.z).distance_to(Vector2(cp.x, cp.z)) < 6.0, "the cop gets out beside the patrol car")
		t._check(cop_p.z > 5.0, "on the sidewalk side, past the curb (z %.1f)" % cop_p.z)
	t._check(car.dropping() and car.drops == 1 and car.lights, "the car pulls over with its lights on")
	t._check(toasts.any(func(s): return s.begins_with("A patrol car")), "the HUD says a patrol car let a cop out")
	t._check(car._blocker() == TrafficCar.BLOCK_TRAFFIC, "pulled over, it stands still")
	director._physics_process(1.1)
	t._check(city.get_children().filter(func(n): return n.is_in_group("cops")).size() == 1, "no second cop while the first is still getting out")
	car._physics_process(PatrolCar.DROP_TIME + 0.1)
	t._check(not car.dropping(), "after the drop-off the car drives on")
	# The car far away: the next cop walks in from the ring as before.
	player.global_position = cp + Vector3(0, 0, 400.0)
	places.street_samples = [{"p": Vector2(cp.x + 30.0, 400.0)}]
	toasts.clear()
	director._physics_process(1.1)
	cops = city.get_children().filter(func(n): return n.is_in_group("cops"))
	t._check(cops.size() == 2 and car.drops == 1, "with the car far off, a cop comes from the ring")
	t._check("Police on the block." in toasts, "and the HUD says so as before")
	state.toast.disconnect(on_toast)

	for n in [director, city, car, player]:
		t.root.remove_child(n)
		n.free()
	state.heat = saved[0]
	state.heat_scale = saved[1]
	# One built while the game loads, for the renderer, is never on the streets and soon gone.
	var before := t.get_nodes_in_group("patrol").size() + t.get_nodes_in_group("traffic").size()
	var place := Node3D.new()
	t.root.add_child(place)
	PatrolCar.warm_up(place)
	t._check(place.get_child_count() == 1 and place.get_child(0).global_position.y < -10.0 and not place.get_child(0).can_process(), "a patrol car is built out of sight while loading")
	t._check(t.get_nodes_in_group("patrol").size() + t.get_nodes_in_group("traffic").size() == before, "but nothing takes it for one on the streets")
	await t.create_timer(0.4).timeout
	await t.process_frame
	t._check(place.get_child_count() == 0, "and it goes again")
	place.free()
	await _on_a_chase(t)
	t._finished.append(GROUP)

## On a chase, following the streets: at a corner another car stands in it waits, without backing
## up, and goes as soon as it can. What it was in the middle of before the chase is over. It passes
## cars that stand in its lane, but not through them.
static func _on_a_chase(t: SceneTree) -> void:
	const Car := preload("res://scripts/traffic_car.gd")
	const Pursuit := preload("res://scripts/vehicles/pursuit.gd")
	const DT := 1.0 / 60.0
	t.fast()
	var a := {"pts": PackedVector2Array([Vector2(1700, 300), Vector2(1760, 300)]), "w": 10.0}
	var b := {"pts": PackedVector2Array([Vector2(1760, 300), Vector2(1760, 400)]), "w": 10.0}
	var net := [a, b]
	var goal := Node3D.new()  # what it is after, too far to drive straight at
	t.root.add_child(goal)
	goal.global_position = Vector3(1760, 0, 900)
	var make := func(kind: GDScript, st: Dictionary, along: float) -> Node3D:
		var c: Node3D = kind.new()
		t.root.add_child(c)
		c.set_physics_process(false)
		c.network = net
		c.start(st.pts, 5.0, 0, 1)
		c._t = along
		c._speed = 8.0 if kind == PatrolCar else 0.0
		for i in 40:
			c._apply()  # round to its street's way
		return c
	for begin in ["at the corner", "backing up", "resting"]:
		var car: Node3D = make.call(PatrolCar, a, 40.0)
		# Askew just round the corner: not in its way before that.
		var other: Node3D = make.call(Car, b, 4.95)
		other.rotation.y = PI * 0.75
		car.chase_target = goal
		car.pursuing = begin == "at the corner"
		await t.physics_frame
		var back := 0.0
		var most := 0.0
		for i in 60 * 14:
			await t.physics_frame
			car._physics_process(DT)
			if not car.pursuing and (car._back > 0.0 if begin == "backing up" else car._rest > 0.0):
				car.pursuing = true
				most = 0.0
			most = maxf(most, car.global_position.x)
			back = maxf(back, most - car.global_position.x) if car.pursuing else 0.0
		t._check(car.pursuing and back < 0.05 and car.path == a.pts, "on a chase, %s when it began, it waits without backing up (%.1f m)" % [begin, back])
		other.free()
		await t.physics_frame
		for i in 60:
			await t.physics_frame
			car._physics_process(DT)
		t._check(car._speed > 3.0, "and is off as soon as the way is free (%.1f m/s)" % car._speed)
		car.free()
	# What it stood for before it went straight at the car it is after is over too.
	var car: Node3D = make.call(PatrolCar, b, 20.0)
	goal.global_position = car.global_position + Vector3(0, 0, 25)
	car.chase_target = goal
	car.pursuing = true
	for v in ["_rest", "_rest_more", "_stood", "_held_t"]:
		car.set(v, 8.0)
	car._past[goal] = true
	await t.physics_frame
	car._physics_process(DT)
	t._check(car.direct and car._rest == 0.0 and car._rest_more == 0.0 and car._stood == 0.0 and car._held_t == 0.0 and car._past.is_empty(), "close to the car it is after, it leaves the lane and drops what it was doing there")
	car.pursuing = false
	for i in 60:
		await t.physics_frame
		car._physics_process(DT)
	t._check(not car.direct and car._speed > 2.0, "and drives on at once when the chase is over (%.1f m/s)" % car._speed)
	car.free()
	# Past a car standing in its lane, and not into one with no room beside it.
	for what in ["standing", "no room"]:
		car = make.call(PatrolCar, b, 5.0)
		goal.global_position = Vector3(1760, 0, 900)
		car.chase_target = goal
		car.pursuing = true
		var other: Node3D = make.call(Car, b, 30.0)
		var wall := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		cs.shape = BoxShape3D.new()
		cs.shape.size = Vector3(0.4, 1.4, 80)
		wall.add_child(cs)
		t.root.add_child(wall)
		wall.global_position = other.global_position + Vector3(1.4 if what == "no room" else 30.0, 0.7, 0)
		await t.physics_frame
		var hit := 0
		var passed := false
		for i in 60 * 12:
			await t.physics_frame
			car._physics_process(DT)
			hit += 1 if Pursuit.footprint_gap(car.global_transform, other.global_transform) <= 0.0 else 0
			if car.global_position.z > other.global_position.z + 6.0:
				passed = true
				break
		t._check(hit == 0 and passed == (what != "no room"), "on a chase it gets past a car in its lane without driving through it (%s: %d steps, past %s)" % [what, hit, passed])
		car.free()
		other.free()
		wall.free()
	goal.free()
	t.fast(false)
