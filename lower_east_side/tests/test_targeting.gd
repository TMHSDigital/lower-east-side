extends RefCounted
## Lock-on: the nearest target in the view cone and range wins; a downed target, one
## out of range or out of the cone, or one behind a wall is skipped; cycling goes left
## to right and round, and a lone target stays locked.

const GROUP := "targeting"
const Targeting := preload("res://scripts/combat/targeting.gd")
const Damage := preload("res://scripts/combat/damage.gd")
const Dummy := preload("res://scripts/combat/training_dummy.gd")

static func _dummy(t: SceneTree, at: Vector3) -> Node3D:
	var d: Node3D = Dummy.new()
	t.root.add_child(d)
	d.global_position = at
	return d

static func run(t: SceneTree) -> void:
	var eye := Vector3(0, 1.2, 0)
	var look := Vector3(0, 0, -1)
	var near := _dummy(t, Vector3(0, 0, -8))
	var far := _dummy(t, Vector3(1, 0, -20))
	var out_of_range := _dummy(t, Vector3(0, 0, -45))
	var wide := _dummy(t, Vector3(6, 0, -5))  # 50 degrees off the view
	var downed := _dummy(t, Vector3(0, 0, -4))
	downed.health.take(500.0, Damage.GUN, null)
	var all: Array = [far, out_of_range, wide, downed, near]
	t._check(Targeting.best(eye, look, all, 40.0, 30.0, null) == near, "the nearest live target in the cone is locked (not the downed one nearer)")
	var vis := Targeting.visible_targets(eye, look, all, 40.0, 30.0)
	t._check(not downed in vis and not out_of_range in vis and not wide in vis, "downed, out of range (45 m of 40) and 50 degrees off are all skipped")
	t._check(Targeting.best(eye, look, [out_of_range, downed], 40.0, 30.0) == null, "nothing to lock: null (free aim)")
	t._check(Targeting.best(eye, Vector3.ZERO, all, 40.0, 30.0) == null, "no view direction, no lock")
	# A target near the middle beats a slightly nearer one at the cone's edge.
	var edge := _dummy(t, Vector3(3.8, 0, -7))  # about 28 degrees off, 8 m
	var centre := _dummy(t, Vector3(0, 0, -9))
	t._check(Targeting.best(eye, look, [edge, centre], 40.0, 30.0) == centre, "the one in the middle of the view beats one at the edge about as near")

	# Cycling: left to right, round to the first; a lone target stays; an unknown current starts at the first.
	var left := _dummy(t, Vector3(-3, 0, -10))
	var mid := _dummy(t, Vector3(0, 0, -10))
	var right := _dummy(t, Vector3(3, 0, -10))
	var ordered := Targeting.visible_targets(eye, look, [right, left, mid], 40.0, 30.0)
	t._check(ordered == [left, mid, right], "visible targets run left to right across the view")
	t._check(Targeting.cycle(left, ordered) == mid and Targeting.cycle(mid, ordered) == right, "switch target steps to the right")
	t._check(Targeting.cycle(right, ordered) == left, "past the last it goes round to the first")
	t._check(Targeting.cycle(mid, [mid]) == mid, "cycling a single target stays on it")
	t._check(Targeting.cycle(null, ordered) == left, "with no lock, cycling takes the first")
	t._check(Targeting.cycle(mid, []) == null, "nothing to cycle to: null")

	# A wall on the world layer blocks a lock (and still_valid drops a lock behind one).
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 4, 0.3)
	cs.shape = box
	wall.add_child(cs)
	t.root.add_child(wall)
	wall.global_position = Vector3(100, 1.5, -5)
	var hidden := _dummy(t, Vector3(100, 0, -10))
	var seen := _dummy(t, Vector3(110, 0, -10))
	await t.physics_frame
	await t.physics_frame
	var space := t.root.get_world_3d().direct_space_state
	t._check(Targeting.best(Vector3(100, 1.2, 0), look, [hidden], 40.0, 30.0, space) == null, "a target behind a wall can't be locked")
	t._check(Targeting.best(Vector3(110, 1.2, 0), look, [seen], 40.0, 30.0, space) == seen, "the same lock with no wall holds")
	t._check(not Targeting.still_valid(Vector3(100, 1.2, 0), hidden, 40.0, space), "a lock behind a wall doesn't hold")
	t._check(Targeting.still_valid(Vector3(110, 1.2, 0), seen, 40.0, space), "a clear lock holds")
	t._check(not Targeting.still_valid(Vector3(110, 1.2, 0), seen, 5.0, space), "a lock out of range doesn't hold")
	seen.health.take(500.0, Damage.GUN, null)
	t._check(not Targeting.still_valid(Vector3(110, 1.2, 0), seen, 40.0, space), "a lock on a downed target doesn't hold")

	for n in [near, far, out_of_range, wide, downed, edge, centre, left, mid, right, wall, hidden, seen]:
		n.queue_free()
	t._finished.append(GROUP)
