extends RefCounted
## The fighter brain: it sees in a 110 degree, 25 m cone and not through a wall; it hears
## a gunshot at 59 m but not 61 m; each trigger moves it to the right state; friends of
## its crew within 20 m join a fight; badly hurt it flees unless cornered; it goes down
## knocked out or killed, gets up after 15 s or fades after 20 s; and a fighter that is
## not hostile never attacks.

const GROUP := "fighter"
const Perception := preload("res://scripts/npc/perception.gd")
const Fighter := preload("res://scripts/npc/fighter.gd")
const Damage := preload("res://scripts/combat/damage.gd")
const Dummy := preload("res://scripts/combat/training_dummy.gd")

const DT := 1.0 / 60.0

static func _wall(t: SceneTree, at: Vector3, size: Vector3) -> StaticBody3D:
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	wall.add_child(cs)
	t.root.add_child(wall)
	wall.global_position = at
	return wall

## A fighter at `at` facing +Z toward `target`, driven by hand: physics processing off,
## time moved on with _run().
static func _fighter(t: SceneTree, at: Vector3, target: Node3D, opts := {}) -> Node3D:
	var f: Node3D = Fighter.new()
	f.crew = opts.get("crew", "")
	f.hostile_to_player = opts.get("hostile", false)
	f.loadout = {"melee": opts.get("melee", ""), "gun": opts.get("gun", "")}
	f.position = at
	t.root.add_child(f)
	f.set_physics_process(false)
	f.target = target
	f.rotation.y = 0.0  # facing +Z
	return f

static func _dummy(t: SceneTree, at: Vector3) -> Node3D:
	var d: Node3D = Dummy.new()
	t.root.add_child(d)
	d.global_position = at
	return d

static func _flat_dist(a: Node3D, b: Node3D) -> float:
	return Vector2(a.global_position.x - b.global_position.x, a.global_position.z - b.global_position.z).length()

static func _run(f: Node3D, seconds: float) -> void:
	var n := int(ceil(seconds / DT))
	for i in n:
		if not is_instance_valid(f):
			return
		f.step(DT)

static func run(t: SceneTree) -> void:
	var S = Fighter.State
	var ground := _wall(t, Vector3(300, -0.5, 300), Vector3(1200, 1, 1200))  # ground to stand on
	# --- Perception: sight cone, range and walls; hearing. ---
	var eye := Vector3(0, 1.6, 0)
	var fwd := Vector3(0, 0, 1)
	t._check(Perception.sees(eye, fwd, Vector3(0, 1.4, 20)), "seen 20 m straight ahead")
	t._check(not Perception.sees(eye, fwd, Vector3(0, 1.4, 26)), "not seen at 26 m (range 25)")
	t._check(Perception.sees(eye, fwd, Vector3(10, 1.4, 10)), "seen 45 degrees off (inside the 110 cone)")
	t._check(Perception.sees(eye, fwd, Vector3(10, 1.4, 7.6)), "seen 53 degrees off (just inside 55)")
	t._check(not Perception.sees(eye, fwd, Vector3(10, 1.4, 6.4)), "not seen 57 degrees off (just outside 55)")
	t._check(not Perception.sees(eye, fwd, Vector3(0, 1.4, -5)), "not seen behind")
	t._check(Perception.sees(eye, fwd, Vector3(0, 1.4, -0.3)), "someone right on top is felt whatever the facing")
	var wall := _wall(t, Vector3(100, 1.5, 5), Vector3(4, 3, 0.3))
	await t.physics_frame
	await t.physics_frame
	var space := t.root.get_world_3d().direct_space_state
	t._check(not Perception.sees(Vector3(100, 1.6, 0), fwd, Vector3(100, 1.4, 10), 110.0, 25.0, space), "a wall blocks the line of sight")
	t._check(Perception.sees(Vector3(110, 1.6, 0), fwd, Vector3(110, 1.4, 10), 110.0, 25.0, space), "the same look with no wall sees")
	t._check(Perception.hears(Vector3.ZERO, Vector3(59, 0, 0), 60.0), "a gunshot (60 m) is heard at 59 m")
	t._check(not Perception.hears(Vector3.ZERO, Vector3(61, 0, 0), 60.0), "... and not at 61 m")

	# --- Sight drives the states. ---
	var base := Vector3(200, 0, 0)
	var man := _dummy(t, base + Vector3(0, 0, 10))  # stands in for the player
	var calm := _fighter(t, base, man)
	_run(calm, 1.0)
	t._check(calm.state == S.IDLE, "not hostile: seeing the player changes nothing (%s)" % calm.state_name())
	var mean := _fighter(t, base + Vector3(3, 0, 0), man, {"hostile": true})
	_run(mean, 0.3)
	t._check(mean.state == S.THREATEN, "hostile and sees the player: squares up (%s)" % mean.state_name())
	_run(mean, 1.6)
	t._check(mean.state == S.FIGHT, "after squaring up 1.5 s: fights (%s)" % mean.state_name())
	var blind := _fighter(t, base + Vector3(6, 0, 0), man, {"hostile": true})
	blind.rotation.y = PI  # back to the player
	_run(blind, 1.0)
	t._check(blind.state == S.IDLE, "hostile but looking away: doesn't notice (%s)" % blind.state_name())
	for n in [calm, mean, blind]:
		n.free()

	# --- Hearing. ---
	var deaf := _fighter(t, base + Vector3(30, 0, 0), man)  # 61 m from the shot
	var heard := _fighter(t, base + Vector3(32, 0, 0), man)  # 59 m from it
	t.call_group("hears_gunfire", "on_gunfire", base + Vector3(91, 0, 0), 60.0)
	t._check(heard.state == S.ALERT, "a gunshot 59 m off: goes to look (%s)" % heard.state_name())
	t._check(deaf.state == S.IDLE, "a gunshot 61 m off: not heard (%s)" % deaf.state_name())
	_run(heard, 8.5)
	t._check(heard.state == S.IDLE, "after 8 s of looking: back to idle (%s)" % heard.state_name())
	var squaring := _fighter(t, base + Vector3(3, 0, 0), man, {"hostile": true})
	_run(squaring, 0.3)
	squaring.on_gunfire(base, 60.0)
	t._check(squaring.state == S.FIGHT, "a gunshot while squaring up: fights (%s)" % squaring.state_name())
	for n in [deaf, heard, squaring]:
		n.free()

	# --- provoke() and friends. ---
	var b2 := base + Vector3(0, 0, 100)
	var target2 := _dummy(t, b2 + Vector3(0, 0, -80))  # far behind them: nobody sees it
	var leader := _fighter(t, b2, target2, {"crew": "reds"})
	var pal := _fighter(t, b2 + Vector3(15, 0, 0), target2, {"crew": "reds"})
	var far_pal := _fighter(t, b2 + Vector3(25, 0, 0), target2, {"crew": "reds"})
	var stranger := _fighter(t, b2 + Vector3(-5, 0, 0), target2, {"crew": "blues"})
	var loner := _fighter(t, b2 + Vector3(-8, 0, 0), target2)
	leader.provoke()
	t._check(leader.hostile_to_player and leader.state == S.FIGHT, "provoke(): hostile and fighting")
	t._check(pal.state == S.FIGHT and pal.hostile_to_player, "a friend of the crew 15 m off joins (%s)" % pal.state_name())
	t._check(far_pal.state == S.IDLE, "a friend 25 m off (radius 20) doesn't (%s)" % far_pal.state_name())
	t._check(stranger.state == S.IDLE and loner.state == S.IDLE, "another crew and a crewless fighter don't")
	t._check(loner.call_friends() == 0, "a fighter with no crew calls nobody")
	_run(leader, 6.5)
	t._check(leader.state == S.ALERT, "in a fight but nobody seen for 6 s: goes to look (%s)" % leader.state_name())
	for n in [leader, pal, far_pal, stranger, loner, target2]:
		n.free()

	# --- Hurt: provoked by the player, flees when badly hurt, unless cornered. ---
	var b3 := base + Vector3(0, 0, 200)
	var p3 := Node3D.new()  # a stand-in player: in the "player" group
	p3.add_to_group("player")
	t.root.add_child(p3)
	p3.global_position = b3 + Vector3(0, 0, 2)
	var hurt := _fighter(t, b3, p3)
	hurt.health.take(10.0, Damage.MELEE, p3)
	t._check(hurt.hostile_to_player and hurt.state == S.FIGHT, "hit by the player: hostile and fighting (%s)" % hurt.state_name())
	hurt.health.take(40.0, Damage.MELEE, p3)  # 10 of 60 left
	t._check(hurt.state == S.FLEE, "under a quarter of its health in the open: flees (%s)" % hurt.state_name())
	var startp: Vector3 = hurt.global_position
	_run(hurt, 1.0)
	t._check(_flat_dist(hurt, p3) > Vector2(startp.x - p3.global_position.x, startp.z - p3.global_position.z).length() + 2.0,
		"a fleeing fighter runs away from the player")
	# Boxed in on three sides with the player at the open side: cornered.
	var b4 := base + Vector3(0, 0, 300)
	var walls := [_wall(t, b4 + Vector3(0, 1.5, -1.2), Vector3(3, 3, 0.3)),
		_wall(t, b4 + Vector3(-1.2, 1.5, 1.5), Vector3(0.3, 3, 6)),
		_wall(t, b4 + Vector3(1.2, 1.5, 1.5), Vector3(0.3, 3, 6))]
	var p4 := _dummy(t, b4 + Vector3(0, 0, 1.6))
	await t.physics_frame
	await t.physics_frame
	var boxed := _fighter(t, b4, p4)
	boxed.provoke()
	boxed.health.take(50.0, Damage.MELEE, p4)
	t._check(boxed.state == S.FIGHT, "badly hurt but cornered: fights on (%s)" % boxed.state_name())
	for n in [hurt, boxed, p4] + walls:
		n.free()

	# --- A fighter that is not hostile never attacks; a hostile one does. ---
	var b5 := base + Vector3(0, 0, 400)
	var victim := _dummy(t, b5 + Vector3(0, 0, 1.2))
	victim.health.max_hp = 1000.0
	victim.health.hp = 1000.0
	victim.health.regen_per_sec = 0.0
	var peace := _fighter(t, b5, victim, {"melee": "bat", "gun": "handgun"})
	await t.physics_frame
	_run(peace, 6.0)
	peace.on_gunfire(b5, 60.0)
	_run(peace, 6.0)
	t._check(victim.health.hp == 1000.0 and peace.shots_fired == 0, "not hostile: never attacks, even after a gunshot (hp %.0f)" % victim.health.hp)
	peace.free()
	var brawler := _fighter(t, b5, victim, {"hostile": true, "melee": "bat"})
	brawler.provoke()
	_run(brawler, 0.2)
	t._check(victim.health.hp == 1000.0, "a swing doesn't land before its wind-up")
	_run(brawler, 2.0)
	t._check(victim.health.hp < 1000.0, "hostile with a bat: the blow lands (hp %.0f)" % victim.health.hp)
	brawler.free()
	victim.free()  # staggered and perhaps taken down by now: a fresh one for the gun
	victim = _dummy(t, b5 + Vector3(0, 0, 9))
	var gunman := _fighter(t, b5, victim, {"hostile": true, "gun": "handgun"})
	gunman.provoke()
	_run(gunman, 0.35)
	t._check(gunman.shots_fired == 0, "the gun is raised 0.4 s before the first shot")
	_run(gunman, 4.0)
	t._check(gunman.shots_fired >= 2, "a hostile gunman 9 m off keeps shooting (%d shots)" % gunman.shots_fired)
	t._check(Vector2(gunman.global_position.x - b5.x, gunman.global_position.z - b5.z).length() < 0.5, "at 9 m (6 to 12) a gunman holds its ground")
	gunman.free()
	victim.free()

	# --- More triggers: coming close while it squares up, seen while alert, the target down. ---
	var b8 := base + Vector3(300, 0, 0)
	var close_man := _dummy(t, b8 + Vector3(0, 0, 3))
	var squarer := _fighter(t, b8, close_man, {"hostile": true})
	_run(squarer, 0.5)
	t._check(squarer.state == S.FIGHT, "hostile with the target 3 m off (inside 4): fights before the 1.5 s threat is up (%s)" % squarer.state_name())
	squarer.free()
	close_man.free()
	var seen_man := _dummy(t, b8 + Vector3(20, 0, 10))
	var looker := _fighter(t, b8 + Vector3(20, 0, 0), seen_man)
	looker.on_gunfire(looker.global_position, 60.0)  # look right here: it stays put, facing the target
	t._check(looker.state == S.ALERT, "a shot sends it to look (%s)" % looker.state_name())
	looker.hostile_to_player = true
	_run(looker, 0.25)
	t._check(looker.state == S.FIGHT, "alert, hostile and sees the target: fights on the next look (%s)" % looker.state_name())
	seen_man.health.take(500.0, Damage.MELEE, null)
	_run(looker, 0.25)
	t._check(looker.state == S.IDLE, "the target goes down: the fight is over, back to idle (%s)" % looker.state_name())
	looker.free()
	seen_man.free()

	# --- A fleeing fighter despawns: past 60 m whatever, past 35 m out of the player's sight. ---
	var b7 := base + Vector3(0, 0, 600)
	var cases := [[Vector3(0, 0, 0), 61.0, false, true, "61 m off (past 60): gone"],
		[Vector3(100, 0, 0), 40.0, true, true, "40 m off behind a wall (past 35, out of sight): gone"],
		[Vector3(200, 0, 0), 40.0, false, false, "40 m off in plain view: still running"]]
	var walls7 := []
	var chasers := []
	for c in cases:
		var at: Vector3 = b7 + c[0]
		var chaser := Node3D.new()  # a stand-in player with no body: only walls block the view
		t.root.add_child(chaser)
		chaser.global_position = at + Vector3(0, 0, c[1])
		chasers.append(chaser)
		if c[2]:
			walls7.append(_wall(t, at + Vector3(0, 1.5, c[1] * 0.5), Vector3(6, 3, 0.3)))
	await t.physics_frame
	await t.physics_frame
	for i in cases.size():
		var c = cases[i]
		var runner := _fighter(t, b7 + c[0], chasers[i], {"hostile": true})
		runner.provoke()
		runner.health.take(50.0, Damage.MELEE, null)  # 10 of 60 left, nobody near: flees
		t._check(runner.state == S.FLEE, "badly hurt with the target far off: flees (%s)" % runner.state_name())
		var left := [false]
		runner.gone.connect(func(): left[0] = true)
		_run(runner, 0.25)
		t._check(left[0] == c[3], "a fleeing fighter %s" % c[4])
		if is_instance_valid(runner):
			runner.free()
	for m in walls7 + chasers:
		m.free()

	# --- Down: knocked out gets up after 15 s and walks off; killed fades after 20 s. ---
	var b6 := base + Vector3(0, 0, 500)
	var p6 := _dummy(t, b6 + Vector3(0, 0, 3))
	var ko := _fighter(t, b6, p6, {"hostile": true})
	var outs := []
	ko.downed.connect(func(o): outs.append(o))
	ko.health.take(500.0, Damage.MELEE, p6)
	t._check(ko.state == S.DOWN and outs == [&"knocked_out"], "a melee knockout: down, signal says knocked_out (%s)" % [outs])
	t._check(not ko.is_in_group("fightable") and not ko.is_in_group("hears_gunfire"), "a downed fighter can't be targeted or hear")
	_run(ko, 14.5)
	t._check(ko.state == S.DOWN, "still down at 14.5 s")
	_run(ko, 0.6)
	t._check(ko.state == S.FLEE and ko.is_in_group("fightable") and not ko.health.is_down(), "up after 15 s and walking off (%s)" % ko.state_name())
	var dead := _fighter(t, b6 + Vector3(4, 0, 0), p6, {"hostile": true})
	dead.downed.connect(func(o): outs.append(o))
	dead.health.take(500.0, Damage.GUN, p6)
	t._check(outs.back() == &"killed", "a gunshot death: signal says killed")
	_run(dead, 19.8)
	t._check(is_instance_valid(dead) and not dead._fading, "still lying there at 19.8 s")
	_run(dead, 0.3)
	t._check(dead._fading, "fading after 20 s")
	await t.create_timer(Fighter.FADE_TIME + 0.3).timeout
	t._check(not is_instance_valid(dead), "faded out and gone")
	for n in [ko, p6, p3, man, wall, ground]:
		if is_instance_valid(n):
			n.free()
	t._finished.append(GROUP)
