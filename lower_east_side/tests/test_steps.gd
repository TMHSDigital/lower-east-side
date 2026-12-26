extends RefCounted
## Feet that go with a body that aims, guards or is shoved (scripts/steps.gd): whichever way it goes
## both feet step, a foot on the ground stays where it is, and none is left behind.

const GROUP := "steps"
const Steps := preload("res://scripts/steps.gd")
const DT := 1.0 / 60.0

static func run(t: SceneTree) -> void:
	for pace in [1.2, 1.8, 3.6]:
		for way: Vector3 in [Vector3.BACK, Vector3.FORWARD, Vector3.LEFT, Vector3.RIGHT, Vector3(1, 0, 1).normalized()]:
			_go(t, way, pace)

	var who := preload("res://scripts/crowd.gd").person("Male_Adult_07")
	t.root.add_child(who)
	Art.play(who, &"walk")
	Steps.walk(who, 2.0)
	t._check(not who.has_meta("steps") or not who.get_meta("steps").active, "a walk has feet of its own")
	Art.play(who, &"pistol_aim")
	Steps.walk(who, 0.0)
	t._check(not who.has_meta("steps") or not who.get_meta("steps").active, "standing still wakes nothing")
	Steps.walk(who, 2.0)
	t._check(who.get_meta("steps").active, "aiming on the move does")
	who.free()
	t._finished.append(GROUP)

static func _go(t: SceneTree, way: Vector3, pace: float) -> void:
	var s := Steps.new()
	var stance: Array[Vector3] = [Vector3(0.12, 0, 0.2), Vector3(-0.12, 0, -0.2)]
	var body := Transform3D()
	s._at = stance.duplicate()
	var slid := 0.0
	var furthest := 0.0
	var steps := [0, 0]
	for i in 180:
		if i < 120:
			body.origin += way * pace * DT
		var before := s.feet()
		var rest: Array[Vector3] = [body * stance[0], body * stance[1]]
		s.step(body, rest, DT)
		var now := s.feet()
		for f in 2:
			if before[f][1] and now[f][1]:
				slid = maxf(slid, before[f][0].distance_to(now[f][0]))
			elif before[f][1]:
				steps[f] += 1
			furthest = maxf(furthest, now[f][0].distance_to(body.origin))
	var at := "%.1f m/s toward %s" % [pace, way.snapped(Vector3.ONE * 0.1)]
	t._check(slid < 0.001, "a foot on the ground stays there, %s (%.3f m)" % [at, slid])
	t._check(steps[0] >= 3 and steps[1] >= 3, "both feet step, %s (%s)" % [at, steps])
	t._check(furthest < 0.75, "no foot is left behind, %s (%.2f m)" % [at, furthest])
	var end := s.feet()
	t._check(end[0][0].distance_to(body * stance[0]) < Steps.OFF + 0.01 and end[1][0].distance_to(body * stance[1]) < Steps.OFF + 0.01, "standing again, they are back in the stance, %s" % at)
	s.free()
