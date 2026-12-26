extends RefCounted
## Armed police in a Manhunt: five of them put down someone who stands in the open in about 6
## to 8 seconds, never in the first two; they shoot one after another and not in volleys; the
## first shots stray more, and more again at a runner. A rival crew shoots as it always did, and
## below a Manhunt there are only batons.

const GROUP := "police_fire"
const Cop := preload("res://scripts/cop.gd")
const Fighter := preload("res://scripts/npc/fighter.gd")
const Health := preload("res://scripts/combat/health.gd")
const DT := 1.0 / 60.0
const SEEDS := 16

class Body extends CharacterBody3D:
	var health: Node

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.heat, gs._bust_grace, gs._since_crime]
	gs._bust_grace = 1e9
	gs.heat = 140.0
	var o := Vector3(4000, 0, 4000)
	var ground := StaticBody3D.new()
	ground.add_child(_shape(BoxShape3D.new()))
	(ground.get_child(0).shape as BoxShape3D).size = Vector3(80, 1, 80)
	ground.position = o - Vector3(0, 0.5, 0)
	t.root.add_child(ground)
	var you := Body.new()
	you.collision_layer = 2
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	you.add_child(_shape(capsule))
	you.get_child(0).position.y = 0.9
	you.health = Health.new()
	you.add_child(you.health)
	you.position = o
	t.root.add_child(you)
	you.set_process(false)
	var cops := []
	for i in 5:
		var c: Node3D = Cop.new()
		c.target = you
		t.root.add_child(c)
		c.set_physics_process(false)
		cops.append(c)
	var all := []
	var fastest := INF
	var closest := INF
	for far: float in [6.6, 9.0, 11.8]:
		var times := []
		for i in cops.size():
			var way := Vector3.BACK.rotated(Vector3.UP, (i - 2) * 0.5)
			cops[i].global_position = o + way * far
			cops[i].rotation.y = atan2(-way.x, -way.z)
		await t.physics_frame
		await t.physics_frame
		for s in SEEDS:
			var r := _shoot(you, cops, s)
			times.append(r.secs)
			fastest = minf(fastest, r.secs)
			closest = minf(closest, r.gap)
		var mean := _mean(times)
		all.append(mean)
		t._check(mean >= 3.5 and mean <= 10.5, "five armed cops %.0f m off put you down in %.1f s on average" % [far, mean])
	t._check(_mean(all) >= 6.0 and _mean(all) <= 8.0, "in the open that is 6 to 8 s over the distances (%.1f)" % _mean(all))
	t._check(all[0] < all[1] and all[1] < all[2], "the closer, the quicker (%s)" % [all])
	t._check(fastest >= 2.0, "and never before you can move (%.1f s at the least)" % fastest)
	t._check(closest >= Cop.TURN - 0.05, "they shoot one after another (%.2f s apart at the least)" % closest)

	# How far a shot strays.
	var c: Node3D = cops[2]
	c._on_you = 0.0
	var first: float = c._spread(you, 9.0)
	c._on_you = Cop.SURE_AFTER
	var sure: float = c._spread(you, 9.0)
	var line := (you.global_position - c.global_position) * Vector3(1, 0, 1)
	you.velocity = line.normalized().cross(Vector3.UP) * 8.0
	var runner: float = c._spread(you, 9.0)
	you.velocity = line.normalized() * 8.0
	var straight: float = c._spread(you, 9.0)
	t._check(first > sure and runner > sure * 1.4, "the first shot strays more, and one at a runner (%.1f, %.1f, %.1f degrees)" % [first, sure, runner])
	t._check(absf(straight - sure) < 0.01, "running straight away from it is no help to your cover")
	var rival: Node3D = Fighter.new()
	t.root.add_child(rival)
	rival.set_physics_process(false)
	t._check(is_equal_approx(rival._spread(you, 10.0), 4.5) and rival._shot_rest() == 0.5, "a rival shoots as before")
	rival.free()
	gs.heat = 80.0
	c.think()
	t._check(not c._has_gun(), "Hunted: batons only")
	for n in cops + [you, ground]:
		n.free()
	gs.heat = saved[0]
	gs._bust_grace = saved[1]
	gs._since_crime = saved[2]
	t._finished.append(GROUP)

## Everybody fresh, then time runs until you are down: how long, and the shortest time between two shots.
static func _shoot(you: Node3D, cops: Array, s: int) -> Dictionary:
	you.health.revive(1.0)
	for i in cops.size():
		var c: Node3D = cops[i]
		c.health.revive(1.0)
		c._rng.seed = s * 100 + i
		c._on_you = 0.0
		c._aim_t = -1.0
		c._reload_t = 0.0
		c._cool = 0.0
		c._rounds = 12
		c.state = Fighter.State.FIGHT
	var secs := 0.0
	var last := -INF
	var gap := INF
	var fired := _fired(cops)
	while not you.health.is_down() and secs < 40.0:
		secs += DT
		for c in cops:
			c.step(DT)
		var now := _fired(cops)
		if now > fired:
			gap = 0.0 if now > fired + 1 else minf(gap, secs - last)
			last = secs
			fired = now
	return {"secs": secs, "gap": gap}

static func _fired(cops: Array) -> int:
	return cops.reduce(func(n, c): return n + c.shots_fired, 0)

static func _mean(v: Array) -> float:
	return v.reduce(func(a, b): return a + b, 0.0) / v.size()

static func _shape(s: Shape3D) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	cs.shape = s
	return cs
