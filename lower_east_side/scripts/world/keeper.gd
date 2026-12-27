extends RefCounted
## Somebody who works at one spot on the sidewalk (the card dealer, the dice shooter, the fence, a
## contact) and what a car does there (world/knocks.gd). They see it coming and get out of its
## way, always: nobody the game needs is ever run over. Their table and crates go flying. Once
## the cars are gone they walk back, set it all up again and go on; until then there is nothing to
## do there.

const Look := preload("res://scripts/look.gd")
const Waterfront := preload("res://scripts/world/waterfront.gd")

enum { AT_WORK, ASIDE, BACK, FIXING }

const SEES := 0.9  # seconds ahead of a car they see where it goes
const LEAP := 5.5  # m/s out of its way
const WALK := 1.7
const CLEAR := 1.75  # meters from the line of a car's middle that they are out of its way
const CALM := 2.0  # seconds without a car near before they come back
const NEAR := 6.5  # meters round their spot that has to be free of cars
const EACH := 0.45  # seconds from one thing they pick up to the next
const FROM := 60.0  # meters from the player that anybody bothers

var place: Area3D
var who: Node3D
var solid: CollisionShape3D  # what stops the player at them
var knocks: Node3D
var things: Array = []  # knocks.gd's, that they see to
var state := AT_WORK
var home := Transform3D()  # among the place's own
var _to := Vector3.ZERO
var _calm := 0.0
var _next := 0.0

func setup(at: Area3D, person: Node3D, shape: CollisionShape3D, with: Node3D) -> void:
	place = at
	who = person
	solid = shape
	knocks = with
	home = person.transform

func busy() -> bool:
	return state != AT_WORK

func step(delta: float) -> void:
	if not is_instance_valid(place) or not is_instance_valid(who) or not place.visible:
		return
	if state == AT_WORK and is_instance_valid(knocks.player) and knocks.player.global_position.distance_to(place.global_position) > FROM:
		return
	if state == AT_WORK and who.has_meta("taker") and who.get_meta("taker").state != 4:
		return  # both hands full of what the player gave them
	var danger = _danger()
	if danger != null:
		_calm = 0.0
		_leap(danger)
	elif state == AT_WORK and things.any(func(t): return t.state != knocks.STANDS):
		_leave()
		_to = who.global_position
	match state:
		ASIDE:
			_go(_to, LEAP, delta)
			_calm = 0.0 if _cars_near() else _calm + delta
			if _calm > CALM:
				state = BACK
		BACK:
			if _go(place.global_transform * home.origin, WALK, delta):
				state = FIXING
				_next = EACH
		FIXING:
			Look.move(who, 0.0)
			who.basis = who.basis.slerp(home.basis, minf(delta * 6.0, 1.0))
			_next -= delta
			if _next > 0.0:
				return
			_next = EACH
			var left := things.filter(func(t): return t.state != knocks.STANDS)
			for t in left:
				if t.state == knocks.LIES:
					knocks.hop(t)
					return
			if left.is_empty():
				_settle()

func _leave() -> void:
	state = ASIDE
	place.set_deferred("monitoring", false)  # nothing to do here for now
	if solid:
		solid.set_deferred("disabled", true)

func _settle() -> void:
	state = AT_WORK
	who.transform = home
	place.set_deferred("monitoring", true)
	if solid:
		solid.set_deferred("disabled", false)
		if knocks.player is CharacterBody3D and knocks.player.global_position.distance_to(who.global_position) < 1.0:
			knocks.Solid.let_out(knocks.player)

## The car that is about to be where they stand: [it, its way], or null.
func _danger() -> Variant:
	var at := who.global_position
	for c in knocks.cars:
		if not is_instance_valid(c):  # traffic takes cars away at any time
			continue
		var v: Vector3 = knocks.speed_of(c)
		var spd := v.length()
		var off: Vector3 = at - c.global_position
		off.y = 0.0
		if spd < 0.6 or off.length() > spd * SEES + 4.5:
			continue
		var fwd := v / spd
		var ahead := off.dot(fwd)
		if ahead > -2.4 and ahead < spd * SEES + 2.9 and absf(off.dot(Vector3(fwd.z, 0, -fwd.x))) < 1.35:
			return [c, fwd]
	return null

func _leap(danger: Array) -> void:
	var fwd: Vector3 = danger[1]
	var left := Vector3(fwd.z, 0, -fwd.x)
	var at := who.global_position
	var over: float = (at - danger[0].global_position).dot(left)
	var side := 1.0 if over >= 0.0 else -1.0
	var far := CLEAR - absf(over)
	if _wall(at, left * side * (far + 0.3)) and not _wall(at, -left * side * (CLEAR + absf(over) + 0.3)):
		side = -side
		far = CLEAR + absf(over)
	if state == AT_WORK:
		_leave()
	state = ASIDE
	_to = at + left * side * maxf(far, 0.2)

func _wall(at: Vector3, by: Vector3) -> bool:
	var from := Vector3(at.x, 0.9, at.z)
	return not who.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + by, 1 | 32 | Waterfront.LOW_WALL, knocks.not_solid())).is_empty()

func _cars_near() -> bool:
	return knocks.cars.any(func(c): return is_instance_valid(c) and c.global_position.distance_to(place.global_transform * home.origin) < NEAR \
		and (knocks.speed_of(c).length() > 0.6 or c.global_position.distance_to(place.global_transform * home.origin) < 3.4))

## On the way to a spot: true once they are there.
func _go(to: Vector3, pace: float, delta: float) -> bool:
	var d := (to - who.global_position) * Vector3(1, 0, 1)
	if d.length() < 0.05:
		Look.move(who, 0.0)
		return true
	var by := d.limit_length(pace * delta)
	if state == ASIDE and _wall(who.global_position, by + d.normalized() * 0.3):
		Look.move(who, 0.0)
		return true
	who.global_position += by
	who.global_basis = who.global_basis.orthonormalized().slerp(Basis(Vector3.UP, atan2(d.x, d.z)), minf(delta * 12.0, 1.0)).orthonormalized()
	Look.move(who, pace)
	return false
