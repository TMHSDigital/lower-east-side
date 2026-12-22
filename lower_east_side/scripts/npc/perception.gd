extends RefCounted
## What a fighter (a rival crew member or a cop) can see and hear. Pure functions, so
## the fighter brain and the tests share them: a sight cone with a line-of-sight ray on
## the world layer, and hearing by distance against how far a sound carries.

const WORLD_MASK := 1 | 8  # buildings, walls, traffic, and decks overhead (waterfront.gd): what blocks a line of sight
const SIGHT_FOV := 110.0  # degrees, the whole cone, centred on the way the fighter faces
const SIGHT_RANGE := 25.0  # metres
const NEAR_TARGET := 0.6  # a sight ray that stops this close to the target got there

## True if `target` is within `max_range` metres of `from`, inside a cone of `fov_deg`
## degrees about `facing` on the ground plane, and (when a physics `space` is given)
## nothing on the world layer stands between them. `exclude` holds RIDs the ray passes
## through (the looker's and the target's own bodies). Someone almost on top of the
## looker (under 0.5 m) is seen whatever way it faces: you feel them.
static func sees(from: Vector3, facing: Vector3, target: Vector3, fov_deg := SIGHT_FOV, max_range := SIGHT_RANGE,
		space: PhysicsDirectSpaceState3D = null, exclude: Array[RID] = []) -> bool:
	if from.distance_to(target) > max_range:
		return false
	var to := Vector2(target.x - from.x, target.z - from.z)
	var fwd := Vector2(facing.x, facing.z)
	if to.length() > 0.5:
		if fwd.length_squared() < 0.0001:
			return false
		if absf(fwd.normalized().angle_to(to)) > deg_to_rad(fov_deg) * 0.5:
			return false
	if space == null:
		return true
	var q := PhysicsRayQueryParameters3D.create(from, target, WORLD_MASK, exclude)
	var hit := space.intersect_ray(q)
	return hit.is_empty() or (hit.position as Vector3).distance_to(target) < NEAR_TARGET

## True if a sound at `event_pos` that carries `loudness_m` metres reaches `from`.
## A gunshot carries StreetRules.GUNFIRE_HEAR_DIST (60 m).
static func hears(from: Vector3, event_pos: Vector3, loudness_m: float) -> bool:
	return from.distance_to(event_pos) <= loudness_m
