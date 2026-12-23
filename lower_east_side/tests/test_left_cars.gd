extends RefCounted
## Traffic and cars a player has left standing somewhere: at a junction, just before or after a
## corner, across a street, at its end, on the FDR, on a ramp. Whatever comes along gets past
## without touching it and without standing there for good, if there is a way round.

const GROUP := "left_cars"
const Car := preload("res://scripts/traffic_car.gd")
const PatrolCar := preload("res://scripts/patrol_car.gd")
const Pursuit := preload("res://scripts/vehicles/pursuit.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const DT := 1.0 / 60.0
const O := Vector2(5700, 300)  # the junction, far from everything else
const PATIENT := 8.0  # seconds a car may stand at a time while it finds its way round

## The cases together take minutes: a normal run does half of those at the T junction and every
## fifth of the others. Five shares no factor with the seven cases for each distance from a corner:
## with seven it was always the same one of them. LEFT_CARS=all in the environment does the lot.
static var _every := 1
static var _case := 0
static var _ran := 0

static func run(t: SceneTree) -> void:
	_ran = 0
	_case = 0
	t.fast()
	_every = 2
	await _t_junction(t)
	_every = 5
	await _near_a_corner(t)
	await _where_the_width_changes(t)
	await _another_way(t)
	await _at_the_end(t)
	await _on_the_map(t)
	await _hemmed_in(t)
	await _it_leaves(t)
	await _looks_now_and_then(t)
	await _gives_way(t)
	await _makes_room(t)
	t.fast(false)
	t._check(_ran > 150, "%d of %d cases tried" % [_ran, _case])
	t._finished.append(GROUP)

## Counts a case, and says whether this run does it.
static func _runs() -> bool:
	_case += 1
	if _case % _every != 0 and OS.get_environment("LEFT_CARS") != "all":
		return false
	_ran += 1
	return true

## Checks what _drive() returned for some cases. That none of them ran is a failure too.
static func _all_well(t: SceneTree, tried: Array, what: String) -> void:
	var bad := tried.filter(func(line): return line != "")
	t._check(not tried.is_empty() and bad.is_empty(), "%s (%s)" % [what, "no case ran" if tried.is_empty() else "; ".join(bad)])

## The side street that ends at the junction, and the ways on along the street across it, seen by
## a car that comes up the side street towards -z: "left" and "right", a side street straight on.
static func _street(to: Vector2, more := {}) -> Dictionary:
	var st := {"pts": PackedVector2Array([O, O + to]), "w": 10.0}
	st.merge(more, true)
	return st

static func _coming() -> Dictionary:
	return {"pts": PackedVector2Array([O + Vector2(0, 60), O]), "w": 10.0}

static func _turns() -> Dictionary:
	return {"left": _street(Vector2(-70, 0)), "right": _street(Vector2(70, 0))}

static func _t_junction(t: SceneTree) -> void:
	for kind in [Car, PatrolCar]:
		for turned in [0.0, 0.35, -0.35]:
			var tried := []
			for turn in ["left", "right"]:
				for opposite in [false, true]:
					for off in [1.0, 0.0, -0.4, -0.9, -1.4, -2.4, -3.4]:
						# Along the far curb, as anyone parks there.
						var left := [O + Vector2(Car.lane_of(5.0) + off, -3.4 + absf(turned) * 0.6), PI / 2 + turned]
						var parked := []
						if opposite:
							for x in [4.5, 9.0]:
								parked.append(O + Vector2(-x if turn == "left" else x, 3.4 if turn == "left" else -3.4))
						if opposite and turn == "right" and off > -0.9:
							parked.pop_front()  # the left car is there
						tried.append_array(await _drive(t, kind, [_coming(), _turns()[turn]], _coming(), 30.0, [left], parked, "%s, %.1f m off%s" % [turn, off, ", parked opposite" if opposite else ""]))
			_all_well(t, tried, "a %s turns past a car left across a T junction, turned %.2f" % ["car" if kind == Car else "patrol car on a chase", turned])

static func _near_a_corner(t: SceneTree) -> void:
	for kind in [Car, PatrolCar]:
		var who := "car" if kind == Car else "patrol car on a chase"
		for turn in ["left", "right", "straight on"]:
			var on: Dictionary = _street(Vector2(0, -70)) if turn == "straight on" else _turns()[turn]
			var way: Vector2 = on.pts[1] - on.pts[0]
			way = way.normalized()
			var right := Vector2(-way.y, way.x)
			var lane := Car.lane_of(5.0)
			for turned in [0.0, 0.5, PI / 2]:
				var before := []
				var after := []
				var sidewalk := []
				for d in [1.0, 3.0, 5.0, 7.0, 10.0, 14.0]:
					for off in [-0.7, 0.0, 0.7]:
						var what := "%s, %.0f m, %.1f m off" % [turn, d, off]
						before.append_array(await _drive(t, kind, [_coming(), on], _coming(), 20.0, [[O + Vector2(lane + off, d), turned]], [], what))
						after.append_array(await _drive(t, kind, [_coming(), on], _coming(), 30.0, [[O + way * d + right * (lane + off), atan2(way.x, way.y) + turned]], [], what))
					sidewalk.append_array(await _drive(t, kind, [_coming(), on], _coming(), 30.0, [[O + way * d + right * 4.8, atan2(way.x, way.y) + turned]], [], "%s, %.0f m" % [turn, d]))
				_all_well(t, before, "a %s gets past one left just before the corner, %s, turned %.1f" % [who, turn, turned])
				_all_well(t, after, "and just after it")
				_all_well(t, sidewalk, "and half on the sidewalk")

## Straight on from a narrow street into a wide one, where the lane lies further to the right, and
## the other way round.
static func _where_the_width_changes(t: SceneTree) -> void:
	for wide_first in [false, true]:
		var tried := []
		for d in [2.0, 3.0, 4.5, 6.0, 9.0]:
			for right in [2.6, 3.2, 4.0]:
				for turned in [0.0, 0.5, PI / 2]:
					var from := {"pts": PackedVector2Array([O + Vector2(0, 60), O]), "w": 14.0 if wide_first else 6.0}
					var on := _street(Vector2(0, -70), {"w": 6.0 if wide_first else 14.0})
					tried.append_array(await _drive(t, Car, [from, on], from, 30.0, [[O + Vector2(right, d if wide_first else -d), turned]], [], "%.1f m, %.1f m to the right, turned %.1f" % [d, right, turned]))
		_all_well(t, tried, "a car gets past one left where the street gets %s" % ["narrower" if wide_first else "wider"])

## A car stands right across the middle of a crossing, or across the narrow street straight on, so that
## there is no way past it there. The side streets are free: it takes one of those.
static func _another_way(t: SceneTree) -> void:
	var on := _street(Vector2(0, -70), {"w": 6.0})
	for what in ["straight on", "left", "right"]:
		var tried := []
		for d in [-2.0, -1.0, 0.0, 1.0, 2.0, 3.0]:
			for turned in [PI / 2, 1.1]:
				var net := [_coming(), _turns().left, _turns().right] + ([on] if what == "straight on" else [])
				var to: Dictionary = on if what == "straight on" else net[1 if what == "left" else 2]
				tried.append_array(await _drive(t, Car, net, net[0], 30.0, [[O + Vector2(0, -d), turned]], [], "%.0f m into it, turned %.1f" % [d, turned], PackedVector2Array(), 0, true, to))
		_all_well(t, tried, "meaning to go %s with a car left across the crossing, a car finds a way" % what)

## A dead end, the edge of the map, a one-way street.
static func _at_the_end(t: SceneTree) -> void:
	for what in ["dead end", "edge of the map", "one-way street"]:
		var street := _coming()
		if what == "one-way street":
			street["oneway"] = true
		if what != "dead end":
			street.pts = PackedVector2Array([O + Vector2(0, 60), O + Vector2(0, -60)])
		var edge := PackedVector2Array()
		if what == "edge of the map":
			edge = PackedVector2Array([O + Vector2(-90, -8), O + Vector2(90, -8), O + Vector2(90, 90), O + Vector2(-90, 90)])
		var tried := []
		for d in [-9.0, -4.0, 0.0, 3.0, 6.0, 10.0]:
			for off in [-2.8, -1.4, 0.0, 0.7]:
				for turned in [0.0, 0.5, PI / 2]:
					if what == "dead end" and turned > 1.0 and d > 0.0 and d < 7.0 and off > -2.0:
						continue  # nowhere to go back
					tried.append_array(await _drive(t, Car, [street], street, 25.0, [[O + Vector2(Car.lane_of(5.0) + off, d), turned]], [], "%.0f m, %.1f m off, turned %.1f" % [d, off, turned], edge))
		_all_well(t, tried, "a car gets past one left at a %s" % what)

## The FDR's lanes and the ramp by (463, 894), on the real streets.
static func _on_the_map(t: SceneTree) -> void:
	var net: Array = t.les().builder.traffic_paths
	var spots := []
	var fdr := net.filter(func(st): return st.get("fast", false) and st.pts.size() > 2)
	for i in 6:
		var st: Dictionary = fdr[i * fdr.size() / 6]
		spots.append(["the FDR", st, st.pts.size() / 2 - 1])
	for st in net:
		for k in st.pts.size() - 1:
			if st.pts[k].distance_to(Vector2(463, 894)) < 45.0 and st.pts[k].distance_to(st.pts[k + 1]) > 1.0:
				spots.append(["the ramp", st, k])
	for where in ["the FDR", "the ramp"]:
		var tried := []
		for s in spots:
			if s[0] != where:
				continue
			var st: Dictionary = s[1]
			for turned in [0.0, 0.5, PI / 2]:
				for off in [-0.7, 0.0, 0.7]:
					var a: Vector2 = st.pts[s[2]]
					var way: Vector2 = (st.pts[s[2] + 1] - a).normalized()
					var at: Vector2 = a.lerp(st.pts[s[2] + 1], 0.5) + Vector2(-way.y, way.x) * (Car.lane_of(st.w * 0.5) + off)
					var room: float = st.w * 0.5 + Car.lane_of(st.w * 0.5) + off - 0.95 * cos(turned) - 2.2 * sin(turned)
					tried.append_array(await _drive(t, Car, net, st, -30.0, [[at, atan2(way.x, way.y) + turned]], [], "%s w %.1f, %.1f m off, turned %.1f" % [at.round(), st.w, off, turned], PackedVector2Array(), s[2], room > 2.6))
		_all_well(t, tried, "a car gets past one left on %s" % where)

## Held up behind a left car, with another in traffic standing beside it that it can't move over
## for: they would wait for each other. It backs up, as in any knot.
static func _hemmed_in(t: SceneTree) -> void:
	var cars := _hemmed_cars(t)
	var most := 0.0
	var back := 0.0
	var hit := 0
	for i in 60 * 14:
		await t.physics_frame
		cars[0]._physics_process(DT)
		most = maxf(most, cars[0]._t)
		back = maxf(back, most - cars[0]._t)
		hit += 1 if Pursuit.footprint_gap(cars[0].global_transform, cars[1].global_transform) <= 0.0 else 0
	t._check(back > 2.0 and hit == 0, "hemmed in between a left car and one in traffic, a car backs up (%.1f m, from %.1f, shift %.1f, %d steps of contact)" % [back, most, cars[0]._lane_shift, hit])
	for c in cars:
		c.free()

## [the car, the one in traffic beside where it will stand, the left one].
static func _hemmed_cars(t: SceneTree) -> Array:
	var street := {"pts": PackedVector2Array([O + Vector2(0, 60), O + Vector2(0, -60)]), "w": 10.0}
	var left := _left_at(t, O + Vector2(Car.lane_of(5.0), 0))
	var cars := []
	for along in [40.0, 50.5]:
		var c: Node3D = Car.new()
		t.root.add_child(c)
		c.set_physics_process(false)
		c.network = [street]
		c.start(street.pts, 5.0, 0, 1)
		c._t = along
		c._speed = 0.0
		cars.append(c)
	cars[1]._lane_shift = 2.4  # beside where the other will stand
	for i in 40:
		cars[0]._apply()
		cars[1]._apply()
	return cars + [left]

## A car left standing there, facing -z.
static func _left_at(t: SceneTree, at: Vector2) -> Node3D:
	var left: Node3D = DrivableCar.new()
	t.root.add_child(left)
	left.set_physics_process(false)
	left.global_transform = Transform3D(Basis(Vector3.UP, PI), Vector3(at.x, 0.02, at.y))
	return left

## The same, but the one beside it drives off while it backs up. Then the way is free, and it goes on.
static func _it_leaves(t: SceneTree) -> void:
	var cars := _hemmed_cars(t)
	var car: Node3D = cars[0]
	var backed := 0
	var backing := false
	for i in 60 * 30:
		await t.physics_frame
		car._physics_process(DT)
		if car._back > 0.0 and not backing:
			backed += 1
			if backed == 1:
				cars[1].free()
		backing = car._back > 0.0
		if car._t > 70.0:
			break
	t._check(backed == 1 and car._t > 70.0, "once the one beside it has gone, a car that backed up goes on (backed up %d times, %.1f m along)" % [backed, car._t])
	if backed == 0:
		cars[1].free()
	car.free()
	cars[2].free()

## Counts the steps in which it looks for a way past.
class Looking extends Car:
	var looked: Array[int] = []
	var step := 0

	func _shift_past(cars: Array) -> float:
		if looked.is_empty() or looked[-1] != step:
			looked.append(step)
		return super(cars)

## With no way past a left car, neither the car behind it nor the next in the queue, nor one that a
## player on foot holds up, looks for one in every step. Each still sees soon that the way is free.
static func _looks_now_and_then(t: SceneTree) -> void:
	var street := {"pts": PackedVector2Array([O + Vector2(0, 60), O + Vector2(0, -60)]), "w": 8.0}
	for on_foot in [false, true]:
		var left := _left_at(t, O + Vector2(Car.lane_of(4.0), 0))
		var opposite := StaticBody3D.new()
		opposite.collision_layer = 4
		var cs := CollisionShape3D.new()
		cs.shape = BoxShape3D.new()
		cs.shape.size = Vector3(1.9, 1.4, 4.4)
		opposite.add_child(cs)
		t.root.add_child(opposite)
		opposite.global_position = Vector3(O.x - 2.0, 0.7, O.y + 3.0)
		var me: Node3D = null
		if on_foot:
			var fake := GDScript.new()
			fake.source_code = "extends Node3D\nvar vehicle = null\nvar velocity := Vector3.ZERO\n"
			fake.reload()
			me = fake.new()
			t.root.add_child(me)
			me.global_position = Vector3(O.x + Car.lane_of(4.0), 0.0, O.y + 5.0)
		var cars: Array[Node3D] = []
		for along in ([40.0] if on_foot else [40.0, 28.0]):
			var c: Node3D = Looking.new()
			t.root.add_child(c)
			c.set_physics_process(false)
			c.network = [street]
			c.player = me
			c.start(street.pts, 4.0, 0, 1)
			c._t = along
			for i in 40:
				c._apply()
			cars.append(c)
		await t.physics_frame
		await t.physics_frame
		var hit := [0]
		var past := {}
		var step := func(i: int) -> void:
			await t.physics_frame
			for c in cars:
				c.step = i
				c._physics_process(DT)
				hit[0] += 1 if Pursuit.footprint_gap(c.global_transform, left.global_transform) <= 0.0 else 0
				if c._t > 70.0:
					past[c] = true
		for i in 60 * 10:
			await step.call(i)
		for k in cars.size():
			var c: Node3D = cars[k]
			var who: String = "one held up by a player on foot" if on_foot else ["the first car", "the second in the queue"][k]
			var least := 60 * 10
			for j in range(1, c.looked.size()):
				least = mini(least, c.looked[j] - c.looked[j - 1])
			t._check(c.looked.size() > 5 and least >= Car.PASS_RETRY, "with no way past a left car, %s looks for one now and then (%d times in 600 steps, %d apart at least)" % [who, c.looked.size(), least])
			t._check(c._speed == 0.0 and c._t < 57.0 and hit[0] == 0, "and stands (%.1f m along, %.1f m/s, %d steps of contact)" % [c._t, c._speed, hit[0]])
		opposite.free()
		for i in Car.PASS_RETRY + 1:
			await step.call(600 + i)
		t._check(cars.all(func(c): return c._swerve != 0.0), "the way is free: it is seen at once (%s)" % [cars.map(func(c): return c._swerve)])
		if on_foot:
			me.global_position.x += 30.0
		for i in 60 * 25:
			await step.call(700 + i)
			if past.size() == cars.size():
				break
		t._check(past.size() == cars.size() and hit[0] == 0, "and taken (by %d of %d, %d steps of contact)" % [past.size(), cars.size(), hit[0]])
		for c in cars + [left]:
			c.free()
		if me != null:
			me.free()

## Before it moves over for a left car it lets those coming the other way through, and while it makes
## room for others it gets back into its lane.
static func _gives_way(t: SceneTree) -> void:
	var street := {"pts": PackedVector2Array([O + Vector2(0, 90), O + Vector2(0, -90)]), "w": 10.0}
	var left: Node3D = DrivableCar.new()
	t.root.add_child(left)
	left.set_physics_process(false)
	left.global_transform = Transform3D(Basis(Vector3.UP, PI), Vector3(O.x + Car.lane_of(5.0), 0.02, O.y))
	var cars := []
	for along in [82.0, 66.0]:
		var c: Node3D = Car.new()
		t.root.add_child(c)
		c.set_physics_process(false)
		c.network = [street]
		c.start(street.pts, 5.0, 0, 1 if cars.is_empty() else -1)
		c._t = along
		for i in 40:
			c._apply()
		c._speed = 0.0
		cars.append(c)
	var car: Node3D = cars[0]
	var most := 0.0
	var stood := 0
	var passed := false
	for i in 60 * 20:
		await t.physics_frame
		car._physics_process(DT)
		if i > 80:  # it has stood long enough to pull out, and here the other one comes
			cars[1]._physics_process(DT)
			stood += 1 if i > 200 and cars[1]._speed < 0.5 else 0
		if cars[1].global_position.z < car.global_position.z:
			most = maxf(most, absf(car._lane_shift))
		if car.global_position.z < O.y - 12.0:
			passed = true
			break
	t._check(most < 0.1 and stood == 0 and passed, "a car lets one coming the other way through before it moves over (%.1f m over, %d steps stood, past %s)" % [most, stood, passed])
	cars[1].free()
	car.start(street.pts, 5.0, 0, 1)
	car._t = 50.0
	car._lane_shift = 3.2
	car._rest = 4.0
	car._speed = 0.0
	for i in 60 * 3:
		await t.physics_frame
		car._physics_process(DT)
	t._check(absf(car._lane_shift) < 0.05 and car._t < 50.1, "while it makes room it goes back into its lane (%.1f m over)" % car._lane_shift)
	car.free()
	left.free()

## A car that makes room for one coming the other way moves over only as far as the road there is
## clear: not into a car left askew beside its lane, a parked car or a wall. To the right, and to the
## left, where the other one stands on the wrong side.
static func _makes_room(t: SceneTree) -> void:
	var street := {"pts": PackedVector2Array([O + Vector2(0, 60), O + Vector2(0, -60)]), "w": 14.0}
	var lane := Car.lane_of(7.0)
	for what in ["a left car", "a parked car", "a wall"]:
		var hits := []
		var after := []
		var over := 0
		var cases := 0
		for side in [1.0, -1.0]:
			for turned in [0.6, -0.6] if what != "a wall" else [0.0]:
				for beside in [0.1, 0.3, 0.6]:
					for z in [-2.0, 1.0, 4.0]:
						for speed in [8.0, 3.0]:
							if not _runs():
								continue
							cases += 1
							# How far it reaches to the side, so that much is left between it and a car in its lane.
							var reach: float = 0.2 if what == "a wall" else 0.95 * cos(turned) + 2.2 * absf(sin(turned))
							var at := O + Vector2(lane + side * (0.95 + beside + reach), z)
							var thing: Node3D = _left_at(t, at) if what == "a left car" else StaticBody3D.new()
							if what != "a left car":
								var cs := CollisionShape3D.new()
								cs.shape = BoxShape3D.new()
								cs.shape.size = Vector3(0.4, 1.4, 4.4) if what == "a wall" else Vector3(1.9, 1.4, 4.4)
								thing.add_child(cs)
								thing.collision_layer = 1 if what == "a wall" else 4
								t.root.add_child(thing)
								thing.global_position = Vector3(at.x, 0.7, at.y)
							thing.rotation.y = turned
							var pair: Array[Node3D] = []
							for k in 2:
								var c: Node3D = Car.new()
								t.root.add_child(c)
								c.set_physics_process(false)
								c.network = [street]
								c.start(street.pts, 7.0, 0, 1 if k == 0 else -1)
								pair.append(c)
							pair[0]._t = 40.0
							pair[1]._t = 48.0  # 12 m past the middle, half in the way
							pair[1]._lane_shift = 2.0 * lane - side * 1.4
							for i in 40:
								pair[0]._apply()
								pair[1]._apply()
							pair[0]._speed = speed
							await t.physics_frame
							await t.physics_frame
							var hit := 0
							var most := 0.0
							for i in 60 * 5:
								await t.physics_frame
								pair[0]._physics_process(DT)
								most = maxf(most, absf(pair[0]._lane_shift))
								hit += 1 if _overlaps(pair[0], thing) else 0
							over += 1 if most > 0.2 else 0
							var which := "%s, turned %.1f, %.1f m beside the lane, %.0f m on, %.0f m/s" % ["right" if side > 0.0 else "left", turned, beside, z, speed]
							if hit > 0:
								hits.append("%s: %d steps" % [which, hit])
							# With the other car gone it goes back to its lane and on, past the thing.
							pair.pop_back().free()
							hit = 0
							var steps := 0
							while pair[0].global_position.z > at.y - 6.0 and steps < 60 * 20:
								await t.physics_frame
								pair[0]._physics_process(DT)
								hit += 1 if _overlaps(pair[0], thing) else 0
								steps += 1
							if hit > 0 or steps == 60 * 20:
								after.append("%s: touching it for %d steps, %.1f m short of it" % [which, hit, pair[0].global_position.z - at.y])
							pair[0].free()
							thing.free()
		t._check(hits.is_empty() and over > 0, "making room for one coming the other way, a car never moves into %s (%d of %d, moved over in %d; %s)" % [what, hits.size(), cases, over, "; ".join(hits.slice(0, 4))])
		t._check(after.is_empty() and cases > 0, "and with that one gone, it gets past %s without touching it (not in %d of %d; %s)" % [what, after.size(), cases, "; ".join(after.slice(0, 4))])

## Whether a car touches a thing, by the shape that thing has.
static func _overlaps(car: Node3D, thing: Node3D) -> bool:
	if thing is StaticBody3D:
		var q := PhysicsShapeQueryParameters3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.9, 1.0, 4.4)
		q.shape = box
		q.transform = car.global_transform.translated(Vector3(0, 0.7, 0))
		q.collision_mask = 1 | 4
		return car.get_world_3d().direct_space_state.intersect_shape(q, 8).any(func(h): return h.collider == thing)
	return Pursuit.footprint_gap(car.global_transform, thing.global_transform) <= 0.0

## Drives a car from `along` meters down the street until it is well past the first of the left
## cars. Returns what went wrong as one line, "" if nothing did, and [] for a case this run leaves
## out. A negative `along`: that far before the middle of stretch `seg`, if the street is that
## long. `to` is the street it means to take. Without a way round it only mustn't touch anything.
static func _drive(t: SceneTree, kind: GDScript, net: Array, street: Dictionary, along: float, left: Array, parked: Array, what: String, edge := PackedVector2Array(), seg := 0, way_round := true, to := {}) -> Array:
	if not _runs():
		return []
	var things: Array[Node3D] = []
	for l in left:
		var c: Node3D = DrivableCar.new()
		t.root.add_child(c)
		c.set_physics_process(false)
		c.global_transform = Transform3D(Basis(Vector3.UP, l[1]), Vector3(l[0].x, 0.02, l[0].y))
		things.append(c)
	for p in parked:
		var body := StaticBody3D.new()
		body.collision_layer = 4
		var cs := CollisionShape3D.new()
		cs.shape = BoxShape3D.new()
		cs.shape.size = Vector3(4.4, 1.4, 1.9)
		body.add_child(cs)
		t.root.add_child(body)
		body.global_position = Vector3(p.x, 0.7, p.y)
		things.append(body)
	var car: Node3D = kind.new()
	t.root.add_child(car)
	car.set_physics_process(false)
	car.network = net
	car.bounds = edge
	car.start(street.pts, street.w * 0.5, seg, 1)
	if along >= 0.0:
		car._t = along
	else:
		var left_to_go: float = -along
		var len: float = street.pts[seg].distance_to(street.pts[seg + 1])
		while left_to_go > len * 0.5 and car._seg > 0 and seg == car._seg or left_to_go > len and car._seg > 0:
			left_to_go -= len * 0.5 if car._seg == seg else len
			car._seg -= 1
			len = street.pts[car._seg].distance_to(street.pts[car._seg + 1])
		car._t = maxf((len * 0.5 if car._seg == seg else len) - left_to_go, 0.0)
	for i in 40:
		car._apply()
	car._speed = 8.0
	if not to.is_empty():
		for o in car._corner_options(car.seg_ends()[1], car.seg_ends()[1] - car.seg_ends()[0]):
			if o[0] == to:
				car._plan = {"opt": o, "side": 0}
		t._check(not car._plan.is_empty(), "it means to go straight on")
	var goal: Node3D = null
	if kind == PatrolCar:
		goal = Node3D.new()
		t.root.add_child(goal)
		goal.global_position = Vector3(O.x, 0, O.y + 900.0)
		car.chase_target = goal
		car.pursuing = true
	await t.physics_frame
	await t.physics_frame
	var hit := 0
	var still := 0
	var longest := 0
	var near := INF
	var gone := false
	var first: Node3D = things[0]
	for i in 60 * 25:
		if not to.is_empty():
			await t.physics_frame  # some of what it does when stuck goes by those
		car._physics_process(DT)
		still = still + 1 if car._speed < 0.1 else 0
		longest = maxi(longest, still)
		for x in things:
			hit += 1 if Pursuit.footprint_gap(car.global_transform, x.global_transform) <= 0.0 else 0
		var d := car.global_position.distance_to(first.global_position)
		near = minf(near, d)
		if d > near + 9.0 and d > 14.0 and car._speed > 3.0:
			gone = true
			break
	var out := [""]
	if hit > 0 or (way_round and (not gone or longest > PATIENT * 60)):
		out[0] = "%s: %d steps of contact, stood %.0f s, %s at %s" % [what, hit, longest * DT, "away" if gone else "STUCK", Vector2(car.global_position.x, car.global_position.z).snapped(Vector2.ONE * 0.1)]
	car.free()
	for x in things:
		x.free()
	if goal != null:
		goal.free()
	return out
