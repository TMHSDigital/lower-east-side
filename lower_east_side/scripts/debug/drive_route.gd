extends RefCounted
## A scripted driver for the autotest and the drive pose and bench: follows a route of
## street points in the right-hand lane (as traffic drives), steering for a point a
## little way ahead, slowing for bends and for a car in front, and stopping at the end.
## Debug only: in play the player drives. Hand `controls` to a drivable car's `scripted`.

var route := PackedVector2Array()
var cruise := 13.0  # m/s on the straight
var _i := 1  # the route point the car is heading for
var _pinned := 0.0  # seconds against something that isn't traffic, with the road ahead clear
var _backing := 0.0  # seconds left of backing off it, and then of driving along it
var done := false  # the end was reached and the car has stopped

## A route of about `length` metres along the drivable streets (`network`, [{pts, w}]),
## from the street point nearest `start`, the way closest to `heading`, carrying on at
## each corner onto the straightest street (turning round at a dead end), one-way streets
## their own way only. Each point is moved into the right-hand lane of its street.
static func along_streets(network: Array, start: Vector2, heading: Vector2, length: float) -> PackedVector2Array:
	var best = null
	var best_d := INF
	for st in network:
		var pts: PackedVector2Array = st.pts
		for i in pts.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(start, pts[i], pts[i + 1])
			var d := q.distance_to(start)
			if d < best_d:
				best_d = d
				best = [st, i, q]
	if best == null:
		return PackedVector2Array()
	var st: Dictionary = best[0]
	var pts: PackedVector2Array = st.pts
	var seg: int = best[1]
	var dir := 1 if st.get("oneway", false) or (pts[seg + 1] - pts[seg]).dot(heading) >= 0.0 else -1
	var raw: Array = [[best[2], st.w]]
	var total := 0.0
	var at: int = seg + 1 if dir == 1 else seg
	var guard := 0
	while total < length and guard < 400:
		guard += 1
		var p: Vector2 = pts[at]
		total += p.distance_to(raw[-1][0])
		raw.append([p, st.w])
		var next := at + dir
		if next >= 0 and next < pts.size():
			at = next
			continue
		# The end of this street: the straightest street on from here, else turn round.
		var came := (p - pts[at - dir]).normalized()
		var pick = null
		var pick_dot := -0.5
		for other in network:
			var ops: PackedVector2Array = other.pts
			if ops == pts:
				continue
			for k in ops.size():
				if ops[k].distance_to(p) > 3.0:
					continue
				for step in [1, -1] if not other.get("oneway", false) else [1]:
					var k2: int = k + step
					if k2 < 0 or k2 >= ops.size():
						continue
					var dot := (ops[k2] - ops[k]).normalized().dot(came)
					if dot > pick_dot:
						pick_dot = dot
						pick = [other, k2, step]
		if pick == null:
			if st.get("oneway", false):
				break  # no turning round here: the route ends
			dir = -dir
			at += dir
			if at < 0 or at >= pts.size():
				break
		else:
			st = pick[0]
			pts = st.pts
			at = pick[1]
			dir = pick[2]
	return _in_lane(raw)

## The shortest way along the streets from near `from` to near `to`, as traffic may drive it:
## one-way streets their own way, and no doubling back at a corner. Empty if there is none.
static func between(network: Array, from: Vector2, to: Vector2) -> PackedVector2Array:
	var at := {}  # cell of 4 m -> [[street, point]]: the corners near a point
	for s in network.size():
		for k in network[s].pts.size():
			var c := Vector2i((network[s].pts[k] / 4.0).floor())
			if not at.has(c):
				at[c] = []
			at[c].append(Vector2i(s, k))
	var start := _nearest_point(network, from)
	var goal := _nearest_point(network, to)
	var cost := {start: 0.0}
	var came := {}
	var heading := {}
	var todo := [start]
	var done_with := {}
	var goal_p: Vector2 = network[goal.x].pts[goal.y]
	var end := Vector2i(-1, -1)
	while not todo.is_empty():
		var best := 0
		for i in todo.size():
			if cost[todo[i]] < cost[todo[best]]:
				best = i
		var n: Vector2i = todo[best]
		todo.remove_at(best)
		if done_with.has(n):
			continue
		done_with[n] = true
		var p: Vector2 = network[n.x].pts[n.y]
		if p.distance_to(goal_p) <= 3.0:  # the same corner, by whichever street
			end = n
			break
		var c := Vector2i((p / 4.0).floor())
		for x in range(c.x - 1, c.x + 2):
			for y in range(c.y - 1, c.y + 2):
				for here: Vector2i in at.get(Vector2i(x, y), []):
					var st: Dictionary = network[here.x]
					if st.pts[here.y].distance_to(p) > 3.0:
						continue
					for step in [1, -1] if not st.get("oneway", false) else [1]:
						var on := Vector2i(here.x, here.y + step)
						if on.y < 0 or on.y >= st.pts.size() or done_with.has(on):
							continue
						var way: Vector2 = st.pts[on.y] - st.pts[here.y]
						if heading.has(n) and way.normalized().dot(heading[n]) < -0.5:
							continue
						var d: float = cost[n] + way.length()
						if d < cost.get(on, INF):
							cost[on] = d
							came[on] = n
							heading[on] = way.normalized()
							todo.append(on)
	if end.x < 0:
		return PackedVector2Array()
	var raw := []
	var n := end
	while true:
		raw.push_front([network[n.x].pts[n.y], network[n.x].w])
		if not came.has(n):
			break
		n = came[n]
	return _in_lane(raw)

static func _nearest_point(network: Array, p: Vector2) -> Vector2i:
	var best := Vector2i.ZERO
	var best_d := INF
	for s in network.size():
		for k in network[s].pts.size():
			var d: float = network[s].pts[k].distance_squared_to(p)
			if d < best_d:
				best_d = d
				best = Vector2i(s, k)
	return best

## [[point, street width], ...] moved into the right-hand lane.
static func _in_lane(raw: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in raw.size():
		var a: Vector2 = raw[i][0]
		var b: Vector2 = raw[mini(i + 1, raw.size() - 1)][0]
		if i == raw.size() - 1:
			a = raw[i - 1][0] if i > 0 else a
			b = raw[i][0]
		var f := (b - a).normalized()
		var lane: float = clampf(raw[i][1] * 0.5 - 3.6, 1.3, 3.5)
		out.append(raw[i][0] + Vector2(-f.y, f.x) * lane)
	return out

## How many metres of `route` a car can drive before a building is in the way (some
## mapped streets run under or into buildings: traffic, which glides, doesn't care).
## Checked with rays at bonnet height along the lane and a car's width either side, and
## for anything overhead every few metres (from inside a building its walls can't be
## seen, so a covered stretch counts as blocked).
static func clear_length(route: PackedVector2Array, space: PhysicsDirectSpaceState3D) -> float:
	var n := 0.0
	for i in route.size() - 1:
		var a := route[i]
		var b := route[i + 1]
		var steps := maxi(1, int(a.distance_to(b) / 4.0))
		for k in steps + 1:
			var c := a.lerp(b, float(k) / steps)
			if not space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(c.x, 80.0, c.y), Vector3(c.x, 2.5, c.y), 1)).is_empty():
				return n + a.distance_to(c)
		var f := (b - a).normalized()
		var side := Vector2(-f.y, f.x) * 1.1
		for off in [Vector2.ZERO, side, -side]:
			var q := PhysicsRayQueryParameters3D.create(Vector3(a.x + off.x, 0.9, a.y + off.y), Vector3(b.x + off.x, 0.9, b.y + off.y), 1)
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				return n + a.distance_to(Vector2(hit.position.x, hit.position.z) - off)
		n += a.distance_to(b)
	return n

## The driving controls for this step: [throttle, steer, handbrake]. For a drivable
## car's `scripted` (it calls this with itself and the step's delta).
func controls(car: Node3D, delta: float) -> Array:
	if route.size() < 2:
		return [0.0, 0.0, true]
	var p := Vector2(car.global_position.x, car.global_position.z)
	while _i < route.size() - 1 and (p.distance_to(route[_i]) < 5.0 or _passed(p, _i)):
		_i += 1
	var spd: float = car.speed
	var end_d := p.distance_to(route[-1])
	if _i >= route.size() - 1 and end_d < 6.0:
		done = absf(spd) < 0.5
		return [-1.0 if spd > 0.5 else 0.0, 0.0, true]
	var target := _ahead(p, 5.0 + absf(spd) * 0.5)
	var fwd: Vector3 = car.global_basis.z
	var f := Vector2(fwd.x, fwd.z).normalized()
	var to := (target - p).normalized()
	var angle := atan2(f.x * to.y - f.y * to.x, f.dot(to))  # > 0: the target is to the right
	var want := cruise * (1.0 - clampf(absf(angle) / 1.2, 0.0, 0.7))
	want = minf(want, maxf(end_d * 0.6, 3.0))
	var room := _room_ahead(car, p, f)
	want = minf(want, room)
	# Knocked off the road and nose to a wall, it backs off and drives along it a little, as anyone would.
	# It never does that for a car in front: there it waits, so a jam shows as one.
	_pinned = _pinned + delta if absf(spd) < 0.5 and want > 2.0 and room == INF else 0.0
	if _pinned > 2.0:
		_pinned = 0.0
		_backing = 5.5
	if _backing > 0.0 and room == INF:
		_backing -= delta
		var on := (route[_i] - route[_i - 1]).normalized()  # beside the road, the way the road goes
		var turn := clampf(atan2(f.cross(on), f.dot(on)) * 2.2, -1.0, 1.0)
		return [-1.0, -turn, false] if _backing > 3.5 else [clampf((6.0 - spd) * 0.4, -1.0, 1.0), turn, false]
	var throttle := clampf((want - spd) * 0.4, -1.0, 1.0)
	return [throttle, clampf(angle * 2.2, -1.0, 1.0), false]

## True once the car is past route point i (beyond the line across the route there).
func _passed(p: Vector2, i: int) -> bool:
	var along := (route[i] - route[i - 1]).normalized()
	return (p - route[i]).dot(along) > 0.0

## The point `dist` metres on along the route from the car's spot by point _i.
func _ahead(p: Vector2, dist: float) -> Vector2:
	var from := Geometry2D.get_closest_point_to_segment(p, route[_i - 1], route[_i])
	var left := dist
	var i := _i
	var at := from
	while i < route.size():
		var d := at.distance_to(route[i])
		if d >= left:
			return at + (route[i] - at).normalized() * left
		left -= d
		at = route[i]
		i += 1
	return route[-1]

## The speed to keep for traffic and cops in front: stop under 7 m, follow under 16 m.
func _room_ahead(car: Node3D, p: Vector2, f: Vector2) -> float:
	var limit := INF
	for group in ["traffic", "cops"]:
		for o in car.get_tree().get_nodes_in_group(group):
			var d := Vector2(o.global_position.x, o.global_position.z) - p
			var ahead := d.dot(f)
			var side := absf(d.dot(Vector2(-f.y, f.x)))
			if ahead > 0.0 and ahead < 16.0 and side < 2.6:
				limit = minf(limit, 0.0 if ahead < 7.0 else (ahead - 7.0) * 1.2)
	return limit
