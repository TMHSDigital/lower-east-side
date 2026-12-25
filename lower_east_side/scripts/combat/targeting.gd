extends RefCounted
## Lock-on: who holding aim snaps to, and the order Switch target goes through.
## Pure functions over a list of candidates (Node3Ds with an optional `health`), so the
## player now, and anyone else later, can share them.

const WORLD_MASK := 1  # buildings, walls, parked cars: what a lock can't see through
const CHEST := 1.2  # metres above a body's feet that a lock aims at

## Where on a body a lock aims (and a locked shot goes).
static func aim_point(target: Node3D) -> Vector3:
	return target.global_position + Vector3(0, CHEST, 0)

## The targets a lock could take from `from` looking along `view_dir`: still up, within
## `max_range` metres, within `max_angle_deg` of the view on the ground plane, and (when
## a physics `space` is given) with nothing on the world layer in the way. Ordered left
## to right across the view, so cycling sweeps the way the eye does. `exclude` holds
## RIDs the sight line ignores (the aimer's own body).
static func visible_targets(from: Vector3, view_dir: Vector3, candidates: Array, max_range: float,
		max_angle_deg: float, space: PhysicsDirectSpaceState3D = null, exclude: Array[RID] = []) -> Array:
	var fwd := Vector2(view_dir.x, view_dir.z)
	if fwd.length_squared() < 0.0001:
		return []
	fwd = fwd.normalized()
	var limit := deg_to_rad(max_angle_deg)
	var found: Array = []
	for c in candidates:
		if not is_instance_valid(c) or not c is Node3D:
			continue
		var h = c.get("health")
		if h != null and h.is_down():
			continue
		var p := aim_point(c)
		if from.distance_to(p) > max_range:
			continue
		var to := Vector2(p.x - from.x, p.z - from.z)
		var ang := fwd.angle_to(to) if to.length() > 0.05 else 0.0
		if absf(ang) > limit:
			continue
		if space != null and not clear_line(space, from, c, exclude):
			continue
		found.append([ang, c])
	found.sort_custom(func(a, b): return a[0] < b[0])
	return found.map(func(e): return e[1])

## `targets` without the walkers (group "pedestrians"), unless nothing but walkers is left:
## a lock never prefers a bystander to a fighter in the same cone.
static func prefer_fighters(targets: Array) -> Array:
	var others := targets.filter(func(n): return not n.is_in_group("pedestrians") and not n.is_in_group("regulars"))
	return others if not others.is_empty() else targets

## The target holding aim snaps to: of the visible_targets, the nearest, with a target
## near the middle of the view counting as closer than one at the cone's edge (up to
## twice as close). Null if there is none.
static func best(from: Vector3, view_dir: Vector3, candidates: Array, max_range: float, max_angle_deg: float,
		space: PhysicsDirectSpaceState3D = null, exclude: Array[RID] = []) -> Node3D:
	var fwd := Vector2(view_dir.x, view_dir.z).normalized()
	var top: Node3D = null
	var top_score := INF
	for c in prefer_fighters(visible_targets(from, view_dir, candidates, max_range, max_angle_deg, space, exclude)):
		var p := aim_point(c)
		var to := Vector2(p.x - from.x, p.z - from.z)
		var off := absf(fwd.angle_to(to)) / maxf(deg_to_rad(max_angle_deg), 0.001) if to.length() > 0.05 else 0.0
		var score := from.distance_to(p) * (1.0 + off)
		if score < top_score:
			top_score = score
			top = c
	return top

## The next target after `current` in `ordered` (a visible_targets list), wrapping
## round. The first one if `current` isn't in it; `current` itself if it is the only
## one; null if the list is empty.
static func cycle(current: Node3D, ordered: Array) -> Node3D:
	if ordered.is_empty():
		return null
	var i := ordered.find(current)
	if i < 0:
		return ordered[0]
	return ordered[(i + 1) % ordered.size()]

## True while a lock on `target` from `from` still holds: it is up, in range and not
## behind a wall. The view cone doesn't matter once locked (you can circle a target).
static func still_valid(from: Vector3, target: Node3D, max_range: float,
		space: PhysicsDirectSpaceState3D = null, exclude: Array[RID] = []) -> bool:
	if not is_instance_valid(target) or not target.is_inside_tree():
		return false
	var h = target.get("health")
	if h != null and h.is_down():
		return false
	if from.distance_to(aim_point(target)) > max_range:
		return false
	return space == null or clear_line(space, from, target, exclude)

## True if nothing on the world layer stands between `from` and the target's chest.
static func clear_line(space: PhysicsDirectSpaceState3D, from: Vector3, target: Node3D, exclude: Array[RID] = []) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, aim_point(target), WORLD_MASK, exclude)
	var hit := space.intersect_ray(q)
	return hit.is_empty() or hit.collider == target
