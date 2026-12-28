extends RefCounted
## Flat tires (scripts/vehicles/tires.gd, #125): only the flat wheel leans and wobbles and the car
## sinks there; it pulls to that side, is slower, slides sooner and brakes worse, but drives; what
## bursts one and what doesn't; traffic and the police with one; new ones at the body shop; and a
## flat goes along wherever the car does.

const GROUP := "flat_tires"
const Tires := preload("res://scripts/vehicles/tires.gd")
const CarBody := preload("res://scripts/vehicles/car_body.gd")
const CrashFx := preload("res://scripts/vehicles/crash_fx.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const EnterExit := preload("res://scripts/vehicles/enter_exit.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")
const PatrolCar := preload("res://scripts/patrol_car.gd")
const Director := preload("res://scripts/cop_director.gd")
const ParkedCar := preload("res://scripts/car_target.gd")
const Garage := preload("res://scripts/world/garage.gd")
const Ground := preload("res://scripts/world/ground.gd")
const Knocks := preload("res://scripts/world/knocks.gd")
const Gun := preload("res://scripts/combat/gun.gd")
const Cars := preload("res://scripts/cars.gd")
const Jobs := preload("res://scripts/catalog/jobs.gd")
const DT := 1.0 / 60.0
const X0 := 7000.0  # away from anything else the tests build

class Shooter extends Node3D:
	var vehicle: Node3D = null

## A street along Z, 10 m wide, with its middle at x = X0.
class Street extends RefCounted:
	func to_curb(p: Vector2) -> float:
		return 5.0 - absf(p.x - X0)
	func height(p: Vector2) -> float:
		return -0.1 if to_curb(p) > 0.0 else 0.0

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.heat, gs.cash, gs.flat_told, Tires.luck, Ground.now]
	_numbers(t)
	_looks(t)
	_sounds(t)
	var root := Node3D.new()
	t.root.add_child(root)
	var floor := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(900, 1, 900)
	cs.shape = box
	floor.add_child(cs)
	floor.position = Vector3(X0, -0.5, 0)
	root.add_child(floor)
	await t.physics_frame
	await _handling(t, root)
	await _causes(t, root, gs)
	await _shots(t, root, gs)
	await _others(t, root, gs)
	await _repair(t, root, gs)
	_goes_along(t, root, gs)
	root.free()
	gs.heat = saved[0]
	gs.cash = saved[1]
	gs.flat_told = saved[2]
	Tires.luck = saved[3]
	Ground.now = saved[4]
	t._finished.append(GROUP)

static func _numbers(t: SceneTree) -> void:
	t._check(range(2).all(func(i): return Tires.police_chance(i) <= 0.05), "the first bullets of the police hardly ever find a tire")
	t._check(Tires.police_chance(5) > Tires.police_chance(3) and Tires.police_chance(500) < 0.5, "later ones more often, never as a rule")
	for by: Array in [Tires.CURB, Tires.HYDRANT, Tires.WALL]:
		t._check(Tires.knock_chance(by, 12.0) == 0.0, "nothing bursts one at 27 mph")
		t._check(Tires.knock_chance(by, 27.0) >= 0.6 and Tires.knock_chance(by, 27.0) < 1.0, "at 60 mph it mostly does")
	t._check(Tires.pulls([1, 0, 0, 0]) < 0.0 and Tires.pulls([0, 1, 0, 0]) > 0.0 and absf(Tires.pulls([0, 0, 1, 0])) < absf(Tires.pulls([1, 0, 0, 0])), "it pulls to the side of the flat, one in front harder")
	for of: Array in [Tires.TOP, Tires.PULL, Tires.BRAKES, Tires.HOLD]:
		t._check(of[0] == 1.0 and of[1] < 0.85 and of[2] < of[1] - 0.15 and of[4] > 0.2, "a second one makes it much worse, none makes it hopeless")

## How far a wheel's face is off its axle at most through a turn, degrees.
static func _wobbles(b: Node3D, k: int) -> float:
	var most := 0.0
	for i in 12:
		b._spun = i * TAU / 12.0
		b._process(0.0)
		most = maxf(most, rad_to_deg((b._wheels[k].basis * Vector3.RIGHT).angle_to(Vector3.RIGHT)))
	return most

static func _looks(t: SceneTree) -> void:
	for id: String in Cars.MODELS.keys() + Cars.COATS.keys():
		var b: Node3D = CarBody.new()
		t.root.add_child(b)
		b.setup(Cars.make(id))
		b._left = 0.0
		var ok := true
		for k in 4:
			var hub: Vector3 = b._wheels[k].position
			ok = ok and b.flatten(k, true) and not b.flatten(k, true) and b.flats() == 1
			b._process(2.0)
			for j in 4:
				ok = ok and (_wobbles(b, j) > 15.0 if j == k else _wobbles(b, j) < 0.01)
			var corner: float = (b.lean() * Vector3(hub.x, 0.4, hub.z)).y - 0.4
			var across: float = (b.lean() * Vector3(-hub.x, 0.4, -hub.z)).y - 0.4
			ok = ok and corner < -0.03 and corner > -0.09 and across > -0.01 and b._wheels[k].position.y < hub.y - 0.05
			for i in 40:
				b.ride(0.0, 0.0, 10.0, 0.0, 1.0)
			ok = ok and b.tires[k] == Tires.RIM and b._sparks[k] != null and b._sparks[k].emitting
			b._process(2.0)
			var rim: Mesh = b._wheels[k].get_child(0).mesh
			ok = ok and rim.get_aabb().size.y < b._radius * 1.6 and absf(b._wheels[k].position.y - rim.get_aabb().size.y * 0.5) < 0.03
			b.ride(0.0, 0.0, 0.0, 0.0, DT)
			ok = ok and not b._sparks[k].emitting
			ok = ok and b.new_tires() == 1 and b.flats() == 0 and b._wheels[k].position == hub
			b._process(1.0)
			ok = ok and _wobbles(b, k) < 0.01 and b.lean().is_equal_approx(Transform3D.IDENTITY)
		t._check(ok, "%s: only the flat wheel leans and wobbles, the car sinks at that corner, in time it runs on the rim, and a new tire makes it good" % id)
		b.free()
	# Seen from far off a car is one piece; not with a flat.
	var b: Node3D = CarBody.new()
	t.root.add_child(b)
	b.setup(Cars.make("sedan80"))
	b._set_far(true)
	b.flatten(1, true)
	t._check(b._wheels[1].visible and b._shell.mesh == b._parts.body, "it shows from far off too")
	b.new_tires()
	t._check(not b._wheels[1].visible and b._shell.mesh == b._whole, "and is over with it")
	b.free()

static func _sounds(t: SceneTree) -> void:
	for n in ["burst", "hiss", "flap", "scrape"]:
		var s := CrashFx.sound(n)
		var loud := 0
		for i in range(0, s.data.size(), 2):
			loud = maxi(loud, absi(s.data.decode_s16(i)))
		t._check(loud > 6000, "there is a sound for '%s' (%d)" % [n, loud])
	var turns := []
	for pace: float in [5.0, 15.0]:
		var b: Node3D = CarBody.new()
		t.root.add_child(b)
		b.setup(Cars.make("sedan80"))
		b.flatten(2, true)
		for i in 60:
			b.ride(0.0, 0.0, pace, 0.0, DT)
		turns.append(b.flapped)
		b.free()
	t._check(turns[0] >= 2 and turns[1] >= turns[0] * 2, "the flapping follows the speed (%s a second)" % [turns])

static func _car(root: Node3D, at := Vector3(X0, 0.02, 0)) -> Node3D:
	var c: Node3D = DrivableCar.new()
	c.model = Cars.make("sedan80")
	c.position = at
	root.add_child(c)
	c.set_physics_process(false)
	return c

static func _handling(t: SceneTree, root: Node3D) -> void:
	var by := []
	for flat: Array in [[], [0], [1], [2], [0, 1], [0, 1, 2, 3]]:
		var c := _car(root)
		await t.physics_frame
		for k in flat:
			c.body.flatten(k, true)
		# Flat out for a while, holding it straight; then the brakes; then hands off.
		for i in 60 * 9:
			c.drive_input(1.0, clampf(c.rotation.y * 4.0, -1.0, 1.0), false, DT)
			c.global_position.z = 0.0
		var top: float = c.speed
		c.velocity = c.global_basis.z * 12.0
		var secs := 0.0
		while c.speed > 0.3 and secs < 9.0:
			c.drive_input(-1.0, clampf(c.rotation.y * 4.0, -1.0, 1.0), false, DT)
			secs += DT
		c.rotation.y = 0.0
		c.velocity = Vector3(0, 0, 8)
		for i in 60:
			c.drive_input(0.3, 0.0, false, DT)
		var drift := rad_to_deg(c.rotation.y)
		c.rotation.y = 0.0
		c.velocity = Vector3(0, 0, 16)
		c._steer = 1.0
		var slid := 0.0
		for i in 40:
			c.drive_input(0.3, 1.0 if not 1 in flat else -1.0, false, DT)
			slid = maxf(slid, absf(c.velocity.dot(c.global_basis.x)))
		by.append({"top": top, "brake": secs, "drift": drift, "slid": slid, "turned": absf(rad_to_deg(c.rotation.y))})
		c.free()
	print("flat tires: ", by)
	t._check(by[0].top > 22.0 and absf(by[0].drift) < 0.5, "without a flat it drives as ever")
	t._check(by[1].top > 13.0 and by[1].top < by[0].top * 0.75, "with one it is slower, but goes (%.0f mph)" % (by[1].top * 2.237))
	t._check(by[1].brake > by[0].brake * 1.25, "brakes worse (%.2f s, %.2f)" % [by[1].brake, by[0].brake])
	t._check(by[1].slid > by[0].slid * 1.2 and by[1].turned < by[0].turned * 0.85, "slides more (%.2f m/s, %.2f) and takes a corner wider (%.0f degrees, %.0f)" % [by[1].slid, by[0].slid, by[1].turned, by[0].turned])
	t._check(by[1].drift > 5.0 and by[2].drift < -5.0 and by[3].drift > 2.0 and by[3].drift < by[1].drift, "it pulls to the side of the flat (%.0f, %.0f, rear %.0f degrees in a second)" % [by[1].drift, by[2].drift, by[3].drift])
	t._check(by[4].top < by[1].top * 0.75 and by[4].brake > by[1].brake * 1.2, "a second flat makes it much worse (%.0f mph)" % (by[4].top * 2.237))
	t._check(by[5].top > 5.0, "on four it still gets away (%.0f mph)" % (by[5].top * 2.237))
	# Hands off from a standstill, and down a block on the keyboard: only short taps against the pull.
	var off := []
	for flat: Array in [[0], [2], [0, 2]]:
		var c := _car(root)
		await t.physics_frame
		for k in flat:
			c.body.flatten(k, true)
		for i in 144:
			c.drive_input(1.0, 0.0, false, DT)
		var turned := rad_to_deg(c.rotation.y)
		c.rotation.y = 0.0
		c.global_position = Vector3(X0, 0.02, 0)
		c.velocity = Vector3(0, 0, 12)
		c._steer = 0.0
		off.append(_taps(c).merged({"turned": turned}))
		c.free()
	print("taps: ", off)
	t._check(off[0].turned > 12.0 and off[0].turned < 35.0 and off[1].turned > 5.0, "hands off, one flat is clearly felt but no U-turn (%.0f degrees in 2.4 s, rear %.0f)" % [off[0].turned, off[1].turned])
	t._check(off[0].aside < 1.0 and off[1].aside < 1.0 and off[0].held < 0.35, "short taps keep it in its lane at 27 mph (%.2f m off, a key down %.0f%% of the time)" % [off[0].aside, off[0].held * 100.0])
	t._check(off[2].turned > off[0].turned * 1.5, "two on one side stay hard (%.0f degrees)" % off[2].turned)
	# Worn out besides, it still pulls away.
	var c := _car(root)
	await t.physics_frame
	c.health = 5.0
	for k in 4:
		c.body.flatten(k, true)
	for i in 240:
		c.drive_input(1.0, 0.0, false, DT)
	t._check(c.speed > 1.9, "nearly wrecked besides, too (%.1f m/s)" % c.speed)
	c.free()
	# Lenny's truck, to the shop: his time is for the walk there too, and no street is longer than this.
	var order: Dictionary = Jobs.by_id("steal_order")
	t._check(order.seconds > 400.0 / (by[4].top * 0.5), "the special order can be won on two flats (%.0f s for it)" % order.seconds)

## 120 m at 27 mph by somebody with a keyboard: a tap of 0.12 s against the pull when the car has
## been off by two degrees or 0.3 m for a quarter of a second, and never two within 0.2 s.
static func _taps(c: Node3D) -> Dictionary:
	var aside := 0.0
	var down := 0
	var n := 0
	var seen := 0.0
	var tap := 0.0
	var rest := 0.0
	var way := 0.0
	while c.global_position.z < 120.0 and n < 60 * 30:
		var off: float = c.rotation.y + (c.global_position.x - X0) * 0.1
		seen = seen + DT if absf(off) > 0.035 else 0.0
		tap -= DT
		rest -= DT
		if tap <= 0.0 and rest <= 0.0 and seen > 0.25:
			tap = 0.12
			rest = 0.32
			way = signf(off)
		c.drive_input(1.0 if c.speed < 12.0 else 0.0, way if tap > 0.0 else 0.0, false, DT)
		aside = maxf(aside, absf(c.global_position.x - X0))
		down += 1 if tap > 0.0 else 0
		n += 1
	return {"aside": aside, "held": float(down) / n, "secs": n * DT, "end": c.global_position.z}

static func _causes(t: SceneTree, root: Node3D, gs: Node) -> void:
	Tires.luck = 0.0  # if it can burst, it does
	Ground.now = Street.new()
	for go: Array in [[9.0, 0.0, false], [14.0, 0.0, false], [27.0, PI * 0.35, false], [24.0, 0.0, true]]:  # m/s, how much along the curb
		var c := _car(root)
		c.rotation.y = PI * 0.5 - go[1]
		await t.physics_frame
		c.velocity = c.global_basis.z * go[0]
		c._on_road = true
		for i in 60:
			c.drive_input(0.2, 0.0, false, DT)
		t._check((c.body.flats() > 0) == go[2] and c.global_position.x > X0 + 5.0, "up a curb at %.0f mph%s: %s" % [go[0] * 2.237, " at a slant" if go[1] > 0.0 else "", "it bursts" if go[2] else "nothing"])
		if go[2]:
			t._check(c.body.flats() == 1 and c.body.tires[0] + c.body.tires[1] == Tires.FLAT, "one of the front ones")
		c.free()
	var down := _car(root, Vector3(X0 - 9.0, 0.02, 0))
	down.rotation.y = PI * 0.5
	down._on_road = false
	await t.physics_frame
	down.velocity = down.global_basis.z * 24.0
	for i in 15:
		down.drive_input(0.2, 0.0, false, DT)
	t._check(down.body.flats() == 0 and down._on_road, "down a curb never")
	down.free()
	Ground.now = null
	# A wall.
	var wall := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 4, 1)
	cs.shape = box
	wall.add_child(cs)
	wall.position = Vector3(X0, 2, 30)
	root.add_child(wall)
	for pace: float in [8.0, 12.0, 20.0]:
		var c := _car(root, Vector3(X0, 0.02, 25.0))
		await t.physics_frame
		c.velocity = Vector3(0, 0, pace)
		for i in 60:
			c.drive_input(0.0, 0.0, false, DT)
		t._check(c.body.flats() == (1 if pace > 15.0 else 0), "into a wall at %.0f mph: %d flat" % [pace * 2.237, c.body.flats()])
		c.free()
	wall.free()
	# A hydrant, through what knocks it over.
	for pace: float in [8.0, 13.0, 22.0]:
		var k: Node3D = Knocks.new()
		root.add_child(k)
		k.set_physics_process(false)
		var n := MeshInstance3D.new()
		n.mesh = BoxMesh.new()
		(n.mesh as BoxMesh).size = Vector3(0.35, 0.8, 0.35)
		var holder := Node3D.new()
		holder.position = Vector3(X0 + 0.6, 0.0, 12.0)
		n.position.y = 0.4
		holder.add_child(n)
		root.add_child(holder)
		var solid = load("res://scripts/world/solid.gd").new()
		solid.block(Vector3.ZERO, Vector3(0.35, 0.8, 0.35))
		solid.position = holder.position
		root.add_child(solid)
		k.add_node("hydrant", holder, solid.get_child(0), root)
		var c := _car(root)
		await t.physics_frame
		c.velocity = Vector3(0, 0, pace)
		for i in 90:
			c.drive_input(0.3, 0.0, false, DT)
			k._tick += 1
			k.cars = [c]
			k._car(c, Knocks.speed_of(c), DT)
		t._check(k.hits > 0 and c.body.tires[0] == (Tires.FLAT if pace > 15.0 else Tires.WHOLE) and c.body.flats() < 2, "over a hydrant at %.0f mph: %d flat" % [pace * 2.237, c.body.flats()])
		k.cars = []
		for x in [c, holder, solid, k]:
			x.free()
	# With luck against it, nothing bursts however fast.
	Tires.luck = 0.999
	var c := _car(root)
	c._knock_a_tire(Tires.WALL, 28.0, c.global_position)
	t._check(c.body.flats() == 0, "and even then it is a matter of luck")
	c.free()
	# The driver is told once.
	Tires.luck = 0.0
	gs.flat_told = false
	var toasts := []
	var on_toast := func(s: String): toasts.append(s)
	gs.toast.connect(on_toast)
	var driver := Node3D.new()
	driver.add_to_group("player")
	root.add_child(driver)
	c = _car(root)
	c.occupant = driver
	c.burst(1)
	c.burst(3)
	t._check(toasts.size() == 1 and toasts[0].contains("front right") and toasts[0].contains(Garage.TITLE), "the first flat of a run says which tire and what to do: %s" % [toasts])
	gs.toast.disconnect(on_toast)
	c.occupant = null
	c.free()
	driver.free()

static func _shots(t: SceneTree, root: Node3D, gs: Node) -> void:
	var space := root.get_world_3d().direct_space_state
	var gun: Dictionary = Gun.WeaponCatalog.by_id("handgun")
	var you := Shooter.new()
	you.add_to_group("player")
	root.add_child(you)
	var street := {"pts": PackedVector2Array([Vector2(X0 + 100, -100), Vector2(X0 + 100, 100)]), "w": 10.0}
	var parked: Node3D = ParkedCar.new()
	parked.model = "wagon84"
	parked.position = Vector3(X0 + 60, 0, 0)
	root.add_child(parked)
	var patrol := _on(root, PatrolCar, street, you, 100.0)
	var mine := _car(root, Vector3(X0 + 40, 0.02, 0))
	for i in 3:
		await t.physics_frame
	for of: Array in [[mine, mine, "a car left there"], [patrol, patrol, "a patrol car"], [parked, parked._solid, "a parked car"]]:
		var car: Node3D = of[1]
		var at: Array = car.wheels_at()
		var w: Array = at[1]
		var hub: Vector3 = at[0] * Vector3(w[0], w[1], w[2])
		var side: Vector3 = at[0].basis.x.normalized()
		var from := hub + side * 9.0 + Vector3(0, 1.1, 0)
		var chest := Gun.fire(from, (hub + Vector3(0, 0.9, 0.3) - from), space, [], gun, you)
		t._check(not chest.has("tire"), "%s: a shot at the body leaves the tires alone" % of[2])
		var ahead: Vector3 = at[0].basis.z.normalized() * 6.0
		var through := Gun.fire(from + ahead, (at[0] * Vector3(-w[0], w[1], w[3]) - from - ahead), space, [], gun, you)
		t._check(not through.has("tire"), "%s: the wheel on the far side is out of reach" % of[2])
		var shot := Gun.fire(from, hub - from, space, [], gun, you)
		t._check(shot.get("tire") == 0 and shot.burst and shot.hit == car, "%s: aimed at the front left tire, that is what bursts (%s)" % [of[2], shot])
		shot = Gun.fire(from, hub - from, space, [], gun, you)
		t._check(shot.get("tire") == 0 and not shot.burst, "%s: only once" % of[2])
	t._check(mine.health < 100.0, "the shot at the body cost the car its share")
	# Behind a wall it is safe.
	var wall := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.3, 4, 20)
	cs.shape = box
	wall.add_child(cs)
	wall.position = Vector3(X0 + 41.5, 2, 0)
	root.add_child(wall)
	mine.new_tires()
	await t.physics_frame
	await t.physics_frame
	var m: Array = mine.wheels_at()
	var hub: Vector3 = m[0] * Vector3(m[1][0], m[1][1], m[1][2])
	var shot := Gun.fire(hub + Vector3(9, 1, 0), Vector3(-9, -1, 0), space, [], gun, you)
	t._check(not shot.has("tire") and mine.body.flats() == 0, "a wall in between stops it")
	wall.free()
	await t.physics_frame
	# The police, at the car with you in it: by chance, never more than two.
	mine.occupant = you
	var cop := Node3D.new()
	root.add_child(cop)
	Tires.luck = 0.05
	var from := mine.global_position + Vector3(8, 1, 1.4)
	for i in 2:
		shot = Gun.fire(from, Vector3(-1, 0, 0), space, [], gun, cop)
	t._check(mine.body.flats() == 0 and mine.health < 100.0, "the first bullets of the police hit the body")
	mine.health = 100.0
	for i in 12:
		shot = Gun.fire(from, Vector3(-1, 0, 0), space, [], gun, cop)
	t._check(mine.body.flats() == Tires.POLICE_FLATS and mine.body.tires[0] == Tires.FLAT, "later ones find a tire, the one nearest to them, and at most two (%s)" % [mine.body.tires])
	mine.occupant = null
	Tires.luck = 1.0
	for x in [mine, patrol, parked, you, cop]:
		x.free()

static func _on(root: Node3D, kind: GDScript, street: Dictionary, player: Node3D, along: float) -> Node3D:
	var c: Node3D = kind.new()
	root.add_child(c)
	c.set_physics_process(false)
	c.network = [street]
	c.player = player
	c.start(street.pts, street.w * 0.5, 0, 1)
	c._t = along
	c._speed = 8.0
	for i in 40:
		c._apply()
	return c

static func _others(t: SceneTree, root: Node3D, gs: Node) -> void:
	t.fast()
	gs.heat = 0.0
	var street := {"pts": PackedVector2Array([Vector2(X0 + 100, -200), Vector2(X0 + 100, 200)]), "w": 12.0}
	var you := Shooter.new()
	root.add_child(you)
	you.position = Vector3(X0 + 130, 0, 0)
	var car := _on(root, TrafficCar, street, you, 60.0)
	var next := _on(root, TrafficCar, street, you, 30.0)
	await t.physics_frame
	car.burst(1)
	var fastest := 0.0
	var stood := -1.0
	var passed := -1.0
	var secs := 0.0
	var most_x := 0.0
	var blinked := false
	var aside := 0.0
	while secs < 45.0 and passed < 0.0:
		await t.physics_frame
		for c in [car, next]:
			c._physics_process(DT)
		secs += DT
		if secs > 1.5:
			fastest = maxf(fastest, car._speed)
		if stood < 0.0 and car._stands and car._speed == 0.0:
			stood = secs
			aside = car._lane_shift
			most_x = car.global_position.z
		blinked = blinked or (car._stands and car.blinker_meshes.all(func(m): return m.visible))
		if next.global_position.z > car.global_position.z + 6.0:
			passed = secs
	t._check(fastest <= Tires.LIMP + 0.1, "traffic with a flat rolls on slowly (%.1f m/s)" % fastest)
	t._check(stood > Tires.LIMP_FOR and stood < Tires.LIMP_FOR + Tires.LIMP_MOST + 3.0 and aside < -1.0 and blinked, "pulls over with its hazard lights on (after %.1f s, %.1f m aside)" % [stood, -aside])
	t._check(passed > 0.0, "and the others get past it (after %.0f s)" % passed)
	next.free()
	while secs < 90.0 and car.flat_t >= 0.0:
		car._physics_process(DT)
		secs += DT
	for i in 240:
		car._physics_process(DT)
	t._check(car.flat_t < 0.0 and car.chassis.flats() == 0 and car._speed > 5.0, "in the end it drives on, on a new tire (%.0f s)" % secs)
	car.burst(0)
	t._check(car.model_copy().has_meta("tires"), "carjacked, it still has the flat")
	car.respawn_away(Vector2(X0 + 100, 0))
	t._check(car.chassis.flats() == 0 and car.flat_t < 0.0, "and the next car in traffic has none")
	car.free()
	t.fast(false)

	# A patrol car on a chase.
	var director = Director.new()
	director.player = CharacterBody3D.new()
	root.add_child(director.player)
	director.player.position = Vector3(X0 + 100, 0, 0)
	root.add_child(director)
	director.set_physics_process(false)
	var patrol := _on(root, PatrolCar, street, you, 150.0)
	director.patrol = patrol
	director.city = root
	director.places = null
	patrol.pursuing = true
	t._check(director.patrol_cars() == [patrol] and patrol.pursuing, "a patrol car gives chase")
	patrol.burst(2)
	patrol.pursuing = true
	t._check(not patrol.pursuing and director.patrol_cars().is_empty(), "with a flat it drops out: no chase, no looking, no boxing in")
	patrol.flat_t = 1.0
	t._check(not director._may_replace(patrol), "none takes its place right away")
	patrol.flat_t = Tires.POLICE_BACK + 1.0
	director.player.global_position = Vector3(X0 + 100, 0, 600)
	t._check(director._may_replace(patrol), "only later, out of sight")
	for x in [director.player, director, patrol, you]:
		x.free()

static func _repair(t: SceneTree, root: Node3D, gs: Node) -> void:
	var shop: Node3D = Garage.new()
	root.add_child(shop)
	shop.position = Vector3(X0, 0, 0)
	var c := _car(root, Vector3(X0, 0.02, 5.0))
	await t.physics_frame
	gs.cash = 100
	t._check(Garage.offer(c) == "" and not Garage.serve(c), "nothing to sell to a car on good tires")
	c.body.flatten(0, true)
	c.body.flatten(3, true)
	t._check(Garage.offer(c).ends_with("2 new tires, $%d" % (Tires.PRICE * 2)), "the body shop offers new ones: %s" % Garage.offer(c))
	c.speed = 5.0
	t._check(Garage.offer(c) == "", "not to one that drives by")
	c.speed = 0.0
	gs.cash = Tires.PRICE
	t._check(not Garage.serve(c) and gs.cash == Tires.PRICE and c.body.flats() == 2, "not without the money")
	gs.cash = 100
	t._check(Garage.serve(c) and gs.cash == 100 - Tires.PRICE * 2 and c.body.flats() == 0, "paid for, it is as good as new")
	c.body.flatten(0, true)
	c.global_position.z = 30.0
	t._check(Garage.offer(c) == "", "only at its door")
	c.free()
	shop.free()

## A parked car with a flat is taken with it, and one brought back is whole. The run's file knows only
## whether the first one was explained; one from before that loads.
static func _goes_along(t: SceneTree, root: Node3D, gs: Node) -> void:
	var parked: Node3D = ParkedCar.new()
	parked.model = "van92"
	parked.position = Vector3(X0 + 200, 0, 0)
	root.add_child(parked)
	parked._solid.burst(2)
	parked._solid.chassis._worn[2] = 50.0
	var c: Node3D = EnterExit._spawn(parked, parked.model_copy())
	c.set_physics_process(false)
	t._check(c.body.tires == [0, 0, 1, 0] and c.body._worn[2] == 50.0, "a parked car with a flat still has it when it is taken")
	c.body.flatten(1, true)
	t._check(parked._solid.chassis.flats() == 1, "each has its own tires")
	parked.take()
	t._check(parked._solid.wheels_at().is_empty(), "one that is gone can't be hit")
	parked.release()
	t._check(parked._solid.chassis.flats() == 0, "back at its curb it is whole")
	c.free()
	parked.free()
	gs.flat_told = true
	var d: Dictionary = gs.to_save()
	t._check(d.get("flat_told") == true, "the run remembers that it was explained")
	d.erase("flat_told")
	d = d.duplicate(true)
	gs.load_save(d)
	t._check(gs.flat_told == false and gs.cash == d.cash, "and one from before that loads")
