extends RefCounted
## Car chases (vehicles/pursuit.gd, patrol_car.gd, cop_director.gd): the lost-them
## table (12 s Wanted, 20 s Hunted, 30 s Manhunt), the patrol-car count per level, the
## box-in (stopped, a patrol car within 4 m, 3 s) and the footprint gap it is measured
## by; the chase state (heat held while chased, lost, found again); a patrol car leaving
## its lane to drive at the car, ramming it lightly and stopping against it, and back
## to the streets when the car gets away; the director busting a boxed-in driver (out
## of the car first), saying "Lost them." and letting heat cool, and bringing extra
## cars in from 120 m+ at Hunted and Manhunt; the cop alert marking patrol cars; a
## patrol car can't be carjacked. Also Task 21's carry-overs: a wreck always lets you
## out, and blows and bullets at a driver land on the car until it is a wreck.

const GROUP := "pursuit"
const Pursuit := preload("res://scripts/vehicles/pursuit.gd")
const PatrolCar := preload("res://scripts/patrol_car.gd")
const Director := preload("res://scripts/cop_director.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const EnterExit := preload("res://scripts/vehicles/enter_exit.gd")
const RoadGrid := preload("res://scripts/road_grid.gd")
const Melee := preload("res://scripts/combat/melee.gd")
const Gun := preload("res://scripts/combat/gun.gd")
const WeaponCatalog := preload("res://scripts/catalog/weapons.gd")

const X0 := -900.0  # the test ground, away from anything else the tests build
const DT := 1.0 / 60.0

## Stands in for the player: a body with a car to sit in, and a way out of it.
class FakePlayer extends CharacterBody3D:
	var vehicle: Node3D = null
	var exits := 0
	func force_exit() -> void:
		exits += 1
		if vehicle != null:
			vehicle.vacate(true)
		vehicle = null

static func _box(parent: Node, size: Vector3, at: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	parent.add_child(b)
	b.global_position = at
	return b

## A straight street down x = X0 from z -300 to 300 in 10 m pieces, 10 m wide.
static func _street() -> Array:
	var pts := PackedVector2Array()
	for i in 61:
		pts.append(Vector2(X0, -300.0 + i * 10.0))
	return [{"pts": pts, "w": 10.0}]

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.heat, gs.heat_scale, gs.cash, gs.rep, gs.busts, gs.weapons, gs.ammo, gs._since_crime, DrivableCar.roads, DrivableCar.edge]
	gs.heat_scale = 1.0

	# ---- the plain rules
	t._check(not Pursuit.lost_them(11.9, 2) and Pursuit.lost_them(12.0, 2), "Wanted: lost after 12 s out of sight")
	t._check(not Pursuit.lost_them(19.9, 3) and Pursuit.lost_them(20.0, 3), "Hunted: lost after 20 s")
	t._check(not Pursuit.lost_them(29.9, 4) and Pursuit.lost_them(30.0, 4), "Manhunt: lost after 30 s")
	t._check(Pursuit.lost_them(0.0, 0) and Pursuit.lost_them(0.0, 1), "Calm or Noticed: nobody is chasing")
	t._check([0, 1, 2, 3, 4].map(func(l): return Pursuit.cars_wanted(l)) == [1, 1, 1, 2, 3], "one patrol car, two when Hunted, three in a Manhunt")
	t._check(Pursuit.boxed(0.0, 0.0) and Pursuit.boxed(0.9, 3.9) and Pursuit.boxed(-0.5, 2.0), "stopped (either way) with a patrol car within 4 m counts as boxed in")
	t._check(not Pursuit.boxed(1.5, 0.5) and not Pursuit.boxed(0.0, 4.5), "moving, or the car further off, doesn't")
	var a := Transform3D(Basis(), Vector3.ZERO)
	t._check(is_equal_approx(Pursuit.footprint_gap(a, Transform3D(Basis(), Vector3(0, 0, 10))), 10.0 - 4.4), "nose to tail 10 m apart: a 5.6 m gap")
	t._check(Pursuit.footprint_gap(a, Transform3D(Basis(), Vector3(0, 0, 4.4))) < 0.01, "bumper to bumper: no gap")
	t._check(is_equal_approx(Pursuit.footprint_gap(a, Transform3D(Basis(), Vector3(2.4, 0, 1.0))), 0.5), "side by side 0.5 m apart")
	t._check(Pursuit.footprint_gap(a, Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(3.0, 0, 0))) < 0.01, "a car nosed into your side: touching")

	# ---- the chase state
	var p := Pursuit.new()
	t._check(p.step(0.5, 3, true, true, true, 10.0, INF) == &"" and p.chasing, "in a car while Hunted and seen: chased")
	for i in 19:
		p.step(1.0, 3, true, false, false, 10.0, INF)
	t._check(p.chasing and not p.lost and is_equal_approx(p.out_of_sight, 19.0), "19 s out of sight while Hunted: still chased")
	p.step(0.5, 3, true, true, false, 10.0, INF)
	t._check(p.out_of_sight == 0.0, "seen again: the clock starts over")
	var ev := &""
	for i in 21:
		ev = p.step(1.0, 3, true, false, false, 10.0, INF)
		if ev != &"":
			break
	t._check(ev == &"lost" and p.lost and not p.chasing, "20 s out of sight while Hunted: lost them")
	t._check(p.step(0.5, 3, true, true, false, 10.0, INF) == &"" and p.lost, "seen from afar after that: still lost")
	t._check(p.step(0.5, 3, true, true, true, 10.0, INF) == &"found" and p.chasing and not p.lost, "run into a cop up close: they're on you again")
	p.step(0.5, 3, false, false, false, 0.0, INF)
	t._check(not p.chasing and p.out_of_sight == 0.0, "on foot the car chase is off (the cops on foot do the chasing)")
	p.step(0.5, 1, true, false, false, 0.0, 1.0)
	t._check(not p.chasing and not p.lost, "below Wanted there's no chase")
	ev = &""
	var boxed_at := 0.0
	for i in 200:
		ev = p.step(DT, 2, true, true, true, 0.3, 1.5)
		boxed_at += DT
		if ev != &"":
			break
	t._check(ev == &"boxed" and absf(boxed_at - Pursuit.BOX_TIME) < 0.05, "stopped with a patrol car 1.5 m off: boxed in after 3 s (%.2f s)" % boxed_at)
	for i in 100:
		p.step(DT, 2, true, true, true, 0.3, 1.5)
	p.step(DT, 2, true, true, true, 6.0, 1.5)
	t._check(p.box_t == 0.0, "driving off breaks the box-in")

	# Holding heat stops the cooling, and tells the HUD once.
	var emits := [0]
	var on_heat := func(_h: float): emits[0] += 1
	gs.heat_changed.connect(on_heat)
	gs.heat = 60.0
	gs._since_crime = 10.0
	gs.hold_heat()
	gs.hold_heat()
	t._check(not gs.heat_cooling() and emits[0] == 1 and gs.heat == 60.0, "holding heat stops it cooling, adds none, and the HUD hears once (%d)" % emits[0])
	gs.heat_changed.disconnect(on_heat)

	# ---- a patrol car on a real chase
	var arena := Node3D.new()
	arena.name = "PursuitArena"
	t.root.add_child(arena)
	_box(arena, Vector3(400, 1, 700), Vector3(X0, -0.5, 0))
	var grid := RoadGrid.new()
	grid.segs = [[Vector2(X0, -300), Vector2(X0, 300), 5.0]]
	grid.build()
	DrivableCar.roads = grid
	DrivableCar.edge = PackedVector2Array()
	var walker := CharacterBody3D.new()  # the player, for the patrol car's give-way and turns
	arena.add_child(walker)
	walker.global_position = Vector3(X0 + 150.0, 0, 0)
	var target: Node3D = DrivableCar.new()
	target.transform = Transform3D(Basis(), Vector3(X0 - 1.4, 0.02, 0))
	arena.add_child(target)
	target.set_physics_process(false)
	var car = PatrolCar.new()
	car.player = walker
	car.network = _street()
	arena.add_child(car)
	car.set_physics_process(false)
	car.start(car.network[0].pts, 5.0, 27, 1)  # z -30, heading +z towards the car
	await t.physics_frame
	await t.physics_frame
	gs.heat = 60.0
	car.pursuing = true
	car.chase_target = target
	car._physics_process(DT)
	t._check(car.direct and car.lights, "30 m off with a clear line: it leaves the lane for the car, lights on")
	var touched := false
	for i in 600:
		car._physics_process(DT)
		if Pursuit.footprint_gap(target.global_transform, car.global_transform) < 0.3 and car._speed == 0.0:
			touched = true
			break
	var gap := Pursuit.footprint_gap(target.global_transform, car.global_transform)
	t._check(touched, "it drives up against the stopped car (gap %.2f m)" % gap)
	t._check(car.rams >= 1 and target.health < DrivableCar.MAX_HEALTH and target.health >= DrivableCar.MAX_HEALTH - PatrolCar.RAM_MAX * car.rams,
		"and rams it lightly (%d rams, health %.0f)" % [car.rams, target.health])
	t._check(Pursuit.boxed(target.speed, gap), "a stopped car with the patrol car against it is boxed in")
	var hp0: float = target.health
	for i in 30:
		car._physics_process(DT)
	t._check(target.health == hp0, "standing against it, no more rams")
	target.global_position = Vector3(X0 - 1.4, 0.02, 200.0)
	await t.physics_frame
	for i in 20:
		car._physics_process(DT)
	t._check(not car.direct and car.path.size() >= 2, "the car got away: back on the streets")
	var z0: float = car.global_position.z
	for i in 180:
		car._physics_process(DT)
	t._check(car.global_position.z > z0 + 20.0, "and after it along the street, picking up speed (%.1f m in 3 s)" % (car.global_position.z - z0))
	t._check(car.cruise == PatrolCar.CHASE_SPEED, "at chase speed")
	# At a corner on a chase it always takes the street towards you.
	var sa := {"pts": PackedVector2Array([Vector2(0, 0), Vector2(50, 0)]), "w": 10.0}
	var sb := {"pts": PackedVector2Array([Vector2(50, 0), Vector2(50, 60)]), "w": 10.0}
	var sc := {"pts": PackedVector2Array([Vector2(50, 0), Vector2(50, -60)]), "w": 10.0}
	var net0: Array = car.network
	car.network = [sa, sb, sc]
	car.start(sa.pts, 5.0, 0, 1)
	walker.global_position = Vector3(55, 0, 50)
	var towards := 0
	for i in 20:
		var plan: Dictionary = car._pick_next()
		if not plan.opt.is_empty() and plan.opt[0] == sb:
			towards += 1
	t._check(towards == 20, "on a car chase it always turns towards you (%d of 20)" % towards)
	car.gave_up = true
	var any_other := false
	for i in 40:
		var plan: Dictionary = car._pick_next()
		any_other = any_other or (not plan.opt.is_empty() and plan.opt[0] == sc)
	t._check(any_other, "once you've lost them it turns at random again")
	car.gave_up = false
	car.network = net0
	t._check(not EnterExit.can_take(car), "a patrol car can't be carjacked")

	# A car at the map's edge: the patrol car comes up beside it without going over the line.
	var edge := X0 - 2.4
	car.bounds = PackedVector2Array([Vector2(edge, -400), Vector2(X0 + 200, -400), Vector2(X0 + 200, 400), Vector2(edge, 400)])
	target.global_position = Vector3(X0 - 1.4, 0.02, 0)
	target.velocity = Vector3(0, 0, 12.0)
	car.start(car.network[0].pts, 5.0, 27, 1)
	car.direct = true
	car._yaw = 0.0
	car.global_position = Vector3(edge + 0.2, 0.08, -26.0)
	var west := INF
	for i in 180:
		target.global_position.z += 12.0 * DT
		var to: Vector3 = target.global_position - car.global_position
		car._drive_at(DT, to, to.length())
		west = minf(west, car.global_position.x)
	t._check(west >= edge - 0.01, "beside a car at the map's edge it stays on the map (%.1f m over)" % (edge - west))
	target.velocity = Vector3.ZERO
	car.direct = false
	car.bounds = PackedVector2Array()

	# ---- the director: boxed in is a bust, out of the car first
	var fp := FakePlayer.new()
	arena.add_child(fp)
	var director = Director.new()
	director.player = fp
	director.city = arena
	director.patrol = car
	director.verbose = false
	arena.add_child(director)
	director.set_physics_process(false)
	target.global_position = Vector3(X0 - 1.4, 0.02, 0)
	car.start(car.network[0].pts, 5.0, 29, 1)
	car._t = 4.0  # z -6: nose 1.4 m from the car's tail
	car._speed = 0.0
	car._apply()
	car.rotation.y = 0.0
	target.occupy(fp)
	fp.vehicle = target
	await t.physics_frame
	gs.heat = 60.0
	gs.cash = 400
	gs._bust_grace = 0.0
	var busts0: int = gs.busts
	t._check(Pursuit.footprint_gap(target.global_transform, car.global_transform) < Pursuit.BOX_GAP, "the patrol car sits right behind the stopped car")
	for i in int((Pursuit.BOX_TIME - 0.3) / DT):
		director._physics_process(DT)
	t._check(gs.busts == busts0 and fp.exits == 0, "not busted before 3 s boxed in")
	for i in int(0.6 / DT):
		director._physics_process(DT)
	t._check(gs.busts == busts0 + 1 and director.boxed_busts == 1, "boxed in for 3 s: busted")
	t._check(fp.exits == 1 and fp.vehicle == null and target.occupant == null, "pulled out of the car first")
	t._check(gs.cash == 200 and gs.heat == 0.0, "the usual bust: half the cash on you, heat cleared")

	# ---- the director: losing them, heat held until then
	var toasts := []
	var on_toast := func(s: String): toasts.append(s)
	gs.toast.connect(on_toast)
	target.occupy(fp)
	fp.vehicle = target
	gs._bust_grace = 0.0
	gs.heat = 60.0
	gs._since_crime = 10.0
	car.start(car.network[0].pts, 5.0, 0, 1)  # z -300: far out of sight range
	car._apply()
	director._physics_process(DT)
	t._check(director.pursuit.chasing and gs._since_crime == 0.0 and not gs.heat_cooling(), "chased in a car: heat holds")
	t._check(car.pursuing and car.chase_target == target, "the patrol car is told to give chase")
	var steps := 0
	while not director.pursuit.lost and steps < 100:
		director._physics_process(0.25)
		steps += 1
	t._check(director.pursuit.lost and absf(steps * 0.25 - 12.0) <= 0.5, "out of sight 12 s while Wanted: lost them (%.2f s)" % (steps * 0.25))
	t._check(Director.LOST_TOAST in toasts, "the HUD says \"Lost them.\"")
	t._check(not car.pursuing and car.gave_up, "the patrol car gives up the chase")
	gs._since_crime = 10.0
	director._physics_process(0.25)
	t._check(gs._since_crime == 10.0 and gs.heat_cooling(), "once lost, heat cools as usual")
	gs.toast.disconnect(on_toast)

	# ---- the director's sight line while the player drives: the car they sit in
	# doesn't hide them, so an extra patrol car never joins in plain view of it.
	target.global_position = Vector3(X0 - 1.4, 0.02, 0)
	if target.occupant == null:
		target.occupy(fp)
	fp.vehicle = target
	fp.global_position = target.global_position + Vector3(0, 0.15, 0)
	# Walls across the street: everything past z 100 is hidden, and on the other side
	# only the first two stretches of the ring (z -120 to -138) are in view.
	var wall_n := _box(arena, Vector3(40, 10, 1), Vector3(X0, 5, 100))
	var wall_s := _box(arena, Vector3(40, 10, 1), Vector3(X0, 5, -138))
	await t.physics_frame
	t._check(director._can_see(Vector2(X0, -124), fp.global_position), "at the wheel, an open line down the street counts as seen")
	t._check(not director._can_see(Vector2(X0, 140), fp.global_position) and not director._can_see(Vector2(X0, -150), fp.global_position),
		"and a wall still hides the car")
	var probe = PatrolCar.new()
	probe.player = fp
	probe.network = _street()
	arena.add_child(probe)
	probe.set_physics_process(false)
	var hidden_ok := true
	for i in 20:
		director._place_car(probe, Pursuit.EXTRA_AWAY, Director.EXTRA_RING)
		var at := Vector2(probe.global_position.x, probe.global_position.z)
		# Checked with a ray of the test's own, past the player and the car they drive.
		var q := PhysicsRayQueryParameters3D.create(Vector3(at.x, 1.5, at.y), fp.global_position + Vector3(0, 0.5, 0), 1, [fp.get_rid(), target.get_rid()])
		hidden_ok = hidden_ok and not arena.get_world_3d().direct_space_state.intersect_ray(q).is_empty()
	t._check(hidden_ok, "an extra patrol car joins out of sight of the car, never in plain view")
	probe.free()
	wall_n.free()
	wall_s.free()
	await t.physics_frame

	# ---- the director: extra patrol cars at Hunted and Manhunt, from 120 m+
	director.pursuit.reset()
	fp.global_position = Vector3(X0, 0.5, 0)
	gs.heat = 80.0
	director._keep_extras()
	t._check(director.extras.size() == 1, "Hunted: a second patrol car joins")
	gs.heat = 110.0
	director._keep_extras()
	t._check(director.extras.size() == 2, "Manhunt: a third")
	director._keep_extras()
	t._check(director.extras.size() == 2, "and no more")
	var far_enough := true
	for e in director.extras:
		far_enough = far_enough and e.global_position.distance_to(fp.global_position) >= Pursuit.EXTRA_AWAY - 0.5
	t._check(far_enough, "each joins at least 120 m off")
	t._check(director.patrol_cars().size() == 3, "three patrol cars in all")
	director.pursuit.lost = true
	director._keep_extras()
	director._keep_extras()
	await t.process_frame
	director.extras = director.extras.filter(func(e): return is_instance_valid(e))
	t._check(director.extras.is_empty(), "lost them: the extra cars leave")

	# ---- the cop alert marks patrol cars while you drive, from further off than cops
	var A = load("res://scripts/cop_alert.gd")
	var alert: Control = A.new()
	t.root.add_child(alert)
	var cam := Camera3D.new()
	t.root.add_child(cam)
	cam.global_position = Vector3(0, 2, 0)
	var pc := Node3D.new()
	pc.add_to_group("patrol")
	t.root.add_child(pc)
	pc.global_position = Vector3(0, 0, 60)
	alert.scan([pc], cam, Vector3.ZERO)
	t._check(alert.marker_count() == 1, "a patrol car 60 m behind gets an edge marker")
	var cop := Node3D.new()
	t.root.add_child(cop)
	cop.global_position = Vector3(0, 0, 60)
	alert.scan([cop], cam, Vector3.ZERO)
	t._check(alert.marker_count() == 0, "a cop on foot that far off doesn't")
	for n in [alert, cam, pc, cop]:
		n.free()

	# ---- Task 21 carry-overs, with a real player in a car
	gs.heat = 0.0
	var player: CharacterBody3D = load("res://scripts/player.gd").new()
	arena.add_child(player)
	player.global_position = Vector3(X0 + 60.0, 0.5, 100.0)
	var mine: Node3D = DrivableCar.new()
	mine.transform = Transform3D(Basis(), Vector3(X0 + 60.0, 0.02, 100.0))
	arena.add_child(mine)
	await t.physics_frame
	t._check(player.enter_car(mine), "the player gets into a car")
	await t.physics_frame
	await t.physics_frame
	var rival := Node3D.new()
	arena.add_child(rival)
	var bat: Dictionary = WeaponCatalog.by_id("bat")
	var r: StringName = Melee.strike(player, bat, 0, rival)
	t._check(r == &"car" and player.health.hp == player.health.max_hp and is_equal_approx(mine.health, 100.0 - float(bat.damage) * Melee.CAR_SHARE),
		"a bat swung at a driver hits the car (%s, car %.0f, driver %.0f)" % [r, mine.health, player.health.hp])
	var gun: Dictionary = WeaponCatalog.by_id("handgun")
	var from: Vector3 = mine.global_position + Vector3(6.0, 1.0, 0.0)
	var shot: Dictionary = Gun.fire(from, Vector3(-1, 0, 0), arena.get_world_3d().direct_space_state, [], gun, rival)
	t._check(shot.hit == mine and player.health.hp == player.health.max_hp, "a bullet into the car hits the car, not the driver")
	t._check(mine.health < 100.0 - float(bat.damage) * Melee.CAR_SHARE - 1.0, "and knocks the car's health (%.0f)" % mine.health)
	mine.take_damage(500.0)
	shot = Gun.fire(from, Vector3(-1, 0, 0), arena.get_world_3d().direct_space_state, [], gun, rival)
	t._check(shot.hit == player and player.health.hp < player.health.max_hp, "into a wreck, the bullet reaches the driver (%.0f)" % player.health.hp)
	var hp_before: float = player.health.hp
	Melee.strike(player, WeaponCatalog.by_id("fists"), 0, rival)
	t._check(player.health.hp < hp_before, "and so do fists")
	# A wreck with no room around it: F still lets you out.
	var roof := _box(arena, Vector3(40, 1, 40), mine.global_position + Vector3(0, 3.0, 0))
	await t.physics_frame
	t._check(not player.exit_car(), "no room beside the car: an ordinary exit says no")
	t._check(player.in_vehicle(), "and leaves you in")
	t._check(player.toggle_car() and not player.in_vehicle(), "but F out of a wreck always gets you out")
	roof.free()
	player.queue_free()
	rival.free()

	for n in [director, fp, car, target, walker]:
		if is_instance_valid(n):
			n.queue_free()
	arena.queue_free()
	await t.process_frame
	gs.heat = saved[0]
	gs.heat_scale = saved[1]
	gs.cash = saved[2]
	gs.rep = saved[3]
	gs.busts = saved[4]
	gs.weapons = saved[5]
	gs.ammo = saved[6]
	gs._since_crime = saved[7]
	gs._bust_grace = 0.0
	DrivableCar.roads = saved[8]
	DrivableCar.edge = saved[9]
	t._finished.append(GROUP)
