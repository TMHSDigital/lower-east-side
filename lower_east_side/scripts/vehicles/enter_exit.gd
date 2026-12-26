extends RefCounted
## Getting into cars: which car the player can take from where they stand, the prompt
## for it, and taking it. A parked car (car_target.gd) is stolen (car_theft heat) and
## swapped for a drivable copy of itself; a traffic car (traffic_car.gd) that is
## stopped or crawling is carjacked (carjack heat): its driver gets out and runs, and
## the traffic car itself re-enters traffic far away; a drivable car left somewhere is
## just got back into. Getting out is drivable_car.gd's vacate().

const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const Pedestrian := preload("res://scripts/pedestrian.gd")
const Thrown := preload("res://scripts/thrown.gd")
const Controls := preload("res://scripts/controls.gd")

const REACH := 1.6  # metres from a car's side within which you can get in
const CARJACK_SPEED := 3.0  # m/s: a traffic car slower than this can be carjacked
const HALF := Vector2(0.95, 2.2)  # a car's half width and half length

## How far p is from the outside of a car's footprint (0 inside it).
static func box_distance(car: Node3D, p: Vector3) -> float:
	var local := car.global_transform.affine_inverse() * p
	return Vector2(maxf(absf(local.x) - HALF.x, 0.0), maxf(absf(local.z) - HALF.y, 0.0)).length()

## &"drivable", &"parked" or &"traffic", by the car's groups.
static func kind_of(car: Node) -> StringName:
	if car.is_in_group("drivable"):
		return &"drivable"
	if car.is_in_group("parked_cars"):
		return &"parked"
	return &"traffic"

## Whether this car can be got into now: a drivable car nobody is in and not wrecked, a
## parked car still at the curb, or a traffic car that is stopped or crawling.
static func can_take(car: Node) -> bool:
	if car == null or not is_instance_valid(car) or not car.is_inside_tree() or car.is_queued_for_deletion():
		return false
	if car.is_in_group("patrol"):
		return false  # a police car is never yours to take
	var kind := kind_of(car)
	if kind == &"drivable":
		return car.occupant == null and not car.is_wrecked()
	if kind == &"parked":
		return not car.taken
	return car.has_method("current_speed") and car.current_speed() < CARJACK_SPEED and car.visible

## The car within REACH of `at` that can be got into, nearest first, or null.
static func nearest(tree: SceneTree, at: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d := REACH
	for group in ["drivable", "parked_cars", "traffic"]:
		for c in tree.get_nodes_in_group(group):
			if not (c is Node3D) or absf(c.global_position.y - at.y) > 2.5:
				continue
			var d := box_distance(c, at)
			if d <= best_d and can_take(c):
				best_d = d
				best = c
	return best

## The prompt for a car: "F: Drive", or "F: Carjack" for one in traffic.
static func prompt(car: Node) -> String:
	if car == null:
		return ""
	return "%s: %s" % [Controls.drive_key(), "Carjack" if kind_of(car) == &"traffic" else "Drive"]

## Takes `car` for `player` and returns the drivable car they are now in, or null if it
## can't be taken. Heat and the toast follow the kind of car.
static func take(car: Node3D, player: Node3D) -> Node3D:
	if not can_take(car):
		return null
	var tree := car.get_tree()
	var d: Node3D
	match kind_of(car):
		&"drivable":
			d = car
		&"parked":
			d = _spawn(car, car.model_copy())
			d.origin = car
			car.take()
			GameState.add_heat_event(&"car_theft")
			Pedestrian.react_to_crime(tree, car.global_position)
			if car.alarm:
				Art.sfx(tree, "alert")
			GameState.toast.emit("Stole a car.%s Heat's up." % (" The alarm went off!" if car.alarm else ""))
		_:
			d = _spawn(car, car.model_copy())
			_driver_flees(car, player, d)
			car.respawn_away(Vector2(player.global_position.x, player.global_position.z))
			GameState.add_heat_event(&"carjack")
			Pedestrian.react_to_crime(tree, d.global_position)
			GameState.toast.emit("Carjacked! The driver ran off. Heat's up.")
	d.occupy(player)
	return d

## A drivable car in the same place and facing as `from`, showing `model`.
static func _spawn(from: Node3D, model: Node3D) -> Node3D:
	var d: Node3D = DrivableCar.new()
	d.model = model
	var xf := from.global_transform
	var f := xf.basis.z
	f.y = 0.0
	var yaw := atan2(f.x, f.z) if f.length() > 0.01 else 0.0
	d.transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(xf.origin.x, 0.02, xf.origin.z))
	from.get_parent().add_child(d)
	return d

## The carjacked driver: gets out by the door away from the player (by the player's own, first,
## if there is no room on the other side), runs to the sidewalk and along it for a good while, and
## leaves once the player is far off. `d` is the car they get out of.
static func _driver_flees(tc: Node3D, player: Node3D, d: Node3D) -> void:
	if tc.path.size() < 2:
		return
	var walk: Array = [tc.path, tc.half_width] if tc.street.get("foot", true) else _verge(tc)
	if walk.is_empty():
		return  # nowhere to run to that isn't roadway
	var ped: Node3D = Pedestrian.new()
	ped.rng.randomize()
	ped.player = player
	ped.network = tc.network.filter(func(st): return st.get("foot", true))
	ped.open_check = tc.open_check
	ped.leave_when_far = true
	tc.get_parent().add_child(ped)
	if walk[0] != tc.path:
		ped.start(walk[0], walk[1], 0, 1.0, 1, VERGE_BACK)
	else:
		var seg: int = tc._seg
		var seg_len: float = tc.path[seg].distance_to(tc.path[seg + 1])
		var t: float = tc._t if tc._dir == 1 else seg_len - tc._t
		ped.start(tc.path, tc.half_width, seg, 1.0 if tc._dir == 1 else -1.0, tc._dir, clampf(t, 0.0, seg_len))
	ped.flee_from(player.global_position, Pedestrian.GET_UP_FLEE)
	var near := 1.0 if (d.global_transform.affine_inverse() * player.global_position).x >= -0.2 else -1.0
	for side in [-near, near]:
		var spot: Vector3 = d.door_spot(side)
		if d.spot_ok(spot) or side == near:
			ped.leave_car(d, side, spot)
			if side == near:
				d.set_meta("driver_out", ped.leaving())
			return

const VERGE_BACK := 10.0  # metres
const VERGE_ON := 45.0

## On the FDR Drive nobody runs along the roadway: the nearest line beside it, along the way
## the car was going, that is open ground and no road, as [line, the half width that puts a
## walker on it]; [] if there is none.
static func _verge(tc: Node3D) -> Array:
	var e: Array = tc.seg_ends()
	var fwd: Vector2 = (e[1] - e[0]).normalized()
	var here := Vector2(tc.global_position.x, tc.global_position.z)
	var behind := []  # the nearest, if there is a railing or a wall before every one
	for off in range(6, 26):
		for side in [1.0, -1.0]:
			var a: Vector2 = here + fwd.orthogonal() * float(off) * side - fwd * VERGE_BACK
			var b: Vector2 = a + fwd * (VERGE_BACK + VERGE_ON)
			var clear := true
			for k in 12:
				var p: Vector2 = a.lerp(b, k / 11.0)
				if (DrivableCar.roads != null and DrivableCar.roads.on_road(p, 0.5)) or (tc.open_check.is_valid() and not tc.open_check.call(p)):
					clear = false
					break
			if not clear:
				continue
			var line := [PackedVector2Array([a, b]), -Pedestrian.CURB]
			var to: Vector2 = here + fwd.orthogonal() * float(off) * side
			var ray := PhysicsRayQueryParameters3D.create(Vector3(here.x, 0.6, here.y), Vector3(to.x, 0.6, to.y), Thrown.HARD, [tc.get_rid()] if tc is CollisionObject3D else [])
			if tc.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
				return line
			if behind.is_empty():
				behind = line
	return behind
