extends RefCounted
## The hands at work: a wallet goes when the hand is in the pocket (scripts/pickpocket.gd), the dice
## on the sidewalk show what the panel says (scripts/dice.gd), and the paint goes on where the
## player stands with the can (scripts/graffiti.gd).

const GROUP := "hustles"
const Dice := preload("res://scripts/dice.gd")
const Errand := preload("res://scripts/errand.gd")
const FAR := Vector3(7000, 0, 7000)

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var kept := [gs.cash, gs.heat, gs.heat_scale, gs.wallets, gs.rep, gs.tags.duplicate(), gs.look]
	gs.heat_scale = 1.0
	gs.look = gs.Look.clean({})
	_steps(t)
	await _dice(t)
	var floor := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 1, 60)
	cs.shape = box
	cs.position.y = -0.5
	floor.add_child(cs)
	t.root.add_child(floor)
	floor.global_position = FAR
	var p: CharacterBody3D = load("res://scripts/player.gd").new()
	t.root.add_child(p)
	p.global_position = FAR
	for i in 6:
		await t.physics_frame
	await _reach(t, p)
	await _lift(t, gs, p)
	await _tag(t, gs, p)
	await _game(t, gs, p)
	p.free()
	floor.free()
	for k in ["cash", "heat", "heat_scale", "wallets", "rep", "tags", "look"]:
		gs.set(k, kept.pop_front())
	t._finished.append(GROUP)

## Waits until `done` says so, at most `secs` of game time.
static func _until(t: SceneTree, secs: float, done: Callable) -> bool:
	for i in int(secs * 60.0):
		if done.call():
			return true
		await t.physics_frame
		await t.process_frame
	return done.call()

static func _steps(t: SceneTree) -> void:
	var e := Errand.new(func(): return Vector3(3, 0, 0), func(): return Vector3(3, 0, -1), 2.0)
	t._check(is_equal_approx(e.way(Vector3.ZERO).x, 2.0) and not e.close(Vector3.ZERO), "an errand goes to its place")
	t._check(e.way(Vector3(2.9, 0, 0)).length() < 1.0 and e.there(Vector3(2.9, 5, 0)), "and slows down over the last bit")
	t._check(e.facing(Vector3(3, 0, 0)).is_equal_approx(Vector3(0, 0, -1)), "facing the work")

static func _dice(t: SceneTree) -> void:
	var d := Dice.new()
	t.root.add_child(d)
	var wrong := 0
	for a in range(1, 7):
		for b in range(1, 7):
			d.throw([a, b], func(): return d.to_global(Vector3(-0.3, 0.3, 0.6)))
			for i in 90:
				d._process(1.0 / 60.0)
			if d.shows(0) != a or d.shows(1) != b or d.dice[0].position.distance_to(d.dice[1].position) < Dice.SIZE * sqrt(2.0):
				wrong += 1
			if absf(d.dice[0].position.y - Dice.SIZE * 0.5) > 0.002:
				wrong += 1
	t._check(wrong == 0, "the dice come to rest on the ground, showing what was rolled (%d of 36 wrong)" % wrong)
	# Chance puts them too close about once in some hundred throws, so: many resting places.
	d.rng.seed = 1
	var closest := INF
	var pushed := 0
	var astray := 0
	for i in 5000:
		var at: Array[Transform3D] = d._resting([i % 6 + 1, i / 6 % 6 + 1])
		var gap := at[0].origin.distance_to(at[1].origin)
		closest = minf(closest, gap)
		pushed += 1 if gap < Dice.APART + 0.0001 else 0
		for k in 2:
			var off := at[k].origin - Dice.LIE[k]
			if absf(off.y - Dice.SIZE * 0.5) > 0.0001 or Vector2(off.x, off.z).length() > 0.09:
				astray += 1
	t._check(closest > Dice.SIZE * sqrt(2.0) and closest > Dice.APART - 0.0001 and pushed > 0,
		"however they lie, they never touch (%.4f m apart at the least in 5000, %d moved apart)" % [closest, pushed])
	t._check(astray == 0, "and stay on the ground by their places (%d didn't)" % astray)
	d.free()

static func _reach(t: SceneTree, p: CharacterBody3D) -> void:
	var at := FAR + Vector3(-0.2, 1.1, 0.4)
	var arm = p.reach(func(): return at)
	t._check(arm != null, "the player has an arm to reach with")
	if arm == null:
		return
	await _until(t, 1.0, func(): return arm.fist().distance_to(at) < 0.05)
	t._check(arm.fist().distance_to(at) < 0.05, "the hand gets to what it reaches for (%.2f m off)" % arm.fist().distance_to(at))
	p.let_go()
	t._check(await _until(t, 1.0, func(): return not arm.active), "and comes back")

static func _lift(t: SceneTree, gs: Node, p: CharacterBody3D) -> void:
	var w: Node3D = load("res://scripts/pedestrian.gd").new()
	t.root.add_child(w)
	var at := Vector2(FAR.x, FAR.z)
	w.start(PackedVector2Array([at - Vector2(100, 0), at + Vector2(100, 0)]), 5.0, 0, 1.0, 1, 100.0)
	var pick: Area3D = w.pickpocket
	pick.notice_chance = 0.0
	gs.cash = 0
	gs.heat = 0.0
	p.global_position = w.global_position - w.heading3() * 1.2
	pick.use(p)
	t._check(gs.cash == 0 and p.errand != null and pick.prompt(p) == "", "the wallet isn't gone the moment the key is pressed")
	var secs := 0.0
	while gs.cash == 0 and secs < 3.0:
		await t.physics_frame
		await t.process_frame
		secs += 1.0 / 60.0
	t._check(gs.cash >= pick.PAY_MIN and secs < 1.6, "a hand goes to the pocket and takes it (%.1f s)" % secs)
	t._check(w.global_position.distance_to(p.global_position) < 0.8, "from close behind (%.2f m)" % w.global_position.distance_to(p.global_position))
	t._check(await _until(t, 0.6, func(): return p.errand == null) and gs.cash <= pick.PAY_MAX, "once, and the hand comes back")
	pick.cooldown = 0.0
	gs.cash = 0
	p.global_position = w.global_position - w.heading3() * 1.2
	pick.use(p)
	w.scare(p.global_position)
	await _until(t, 0.5, func(): return p.errand == null)
	t._check(gs.cash == 0 and p.errand == null and pick.cooldown == 0.0, "somebody who runs off keeps their wallet")
	w.free()

static func _tag(t: SceneTree, gs: Node, p: CharacterBody3D) -> void:
	var spot: Node3D = load("res://scripts/graffiti.gd").new()
	t.root.add_child(spot)
	spot.global_position = FAR
	spot.apply_saved()
	gs.cash = 0
	p.global_position = FAR + Vector3(0.8, 0, 1.6)  # out toward the road
	spot.use(p)
	await t.physics_frame
	await t.process_frame
	t._check(spot.spraying() and spot.progress == 0.0, "no paint from the road")
	t._check(await _until(t, 3.0, func(): return spot.progress > 0.3), "the player goes to the gate, and then it starts")
	var gate_z: float = spot.global_position.z - spot.STAND
	t._check(p.global_position.z - gate_z < 0.9 and absf(angle_difference(p.figure().rotation.y, PI)) < 0.5, "close to it and facing it (%.2f m)" % (p.global_position.z - gate_z))
	var hand: Vector3 = load("res://scripts/reach.gd").of(p.figure(), false).fist()
	t._check(hand.y > 0.8 and hand.z - gate_z < 0.45 and absf(spot.to_local(hand).x - spot._front()) < 0.6, "the hand is where the paint is (%s, paint at %.2f)" % [spot.to_local(hand), spot._front()])
	t._check(spot._held_can != null and not spot.can.visible, "the can is in the hand and no longer on the ground")
	t._check(await _until(t, 4.0, func(): return spot.tagged) and gs.cash >= spot.pay, "and the tag gets done and paid")
	t._check(p.errand == null and spot._held_can == null, "with the hands free again")
	spot.free()

## A whole game with the player in it: down on a knee, the panel clear of them, up again.
static func _game(t: SceneTree, gs: Node, p: CharacterBody3D) -> void:
	var was := t.root.size
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	t.root.add_child(hud)
	var stoop: Node3D = load("res://scripts/street_dice.gd").new()
	t.root.add_child(stoop)
	stoop.global_position = FAR
	p.global_position = FAR + Vector3(0.2, 0, 1.6)
	gs.cash = 200
	gs.heat = 0.0
	await t.process_frame
	stoop.use(p)
	for size in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		t.root.size = size
		await t.process_frame
		await t.process_frame
		var box: Rect2 = stoop.panel.get_global_rect()
		var k: float = size.y / 720.0
		t._check(Rect2(Vector2.ZERO, size).encloses(box) and not box.intersects(Rect2(size.x * 0.5 - 200 * k, 0, 400 * k, size.y)),
			"the dice panel is on the screen and leaves the middle to the player at %s (%s)" % [size, box])
		var on := 0
		for r: Rect2 in hud.taken():
			on += 1 if r != box and r.intersects(box) else 0
		t._check(on == 0, "and lies on nothing at %s" % size)
	t.root.size = was
	var ap := Art.anim_player(p.figure())
	t._check(await _until(t, 4.0, func(): return ap.current_animation == "kneel_idle"), "the player goes down on a knee by the dice")
	var faces := [3, 4]
	stoop.panel.roll = func() -> int: return faces.pop_front()
	stoop.panel.roll_dice()
	t._check(await _until(t, 2.0, func(): return ap.current_animation == "dice_throw"), "and throws")
	t._check(await _until(t, 5.0, func(): return stoop.panel == null), "the game comes to an end")
	t._check(stoop.dice.shows(0) == 3 and stoop.dice.shows(1) == 4 and gs.cash == 225, "the dice lie as they were counted")
	t._check(not p.frozen and not p.lean_in and ap.current_animation == "kneel_up", "and the player gets up")
	stoop.free()
	hud.free()
