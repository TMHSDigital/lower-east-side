extends RefCounted
## How fighting and moving feel: a blow counts in the moment the fist arrives (within 0.03 s, on the
## skeleton itself), it pushes and rocks its target and both hold still for a blink; the jog, the jump
## and the landing have moves of their own; the gun, the bat and the baton are in the hand of whoever
## uses them, and the shot leaves the barrel; people on foot go round parked cars, not through them.

const GROUP := "feel_b"
const Melee := preload("res://scripts/combat/melee.gd")
const Damage := preload("res://scripts/combat/damage.gd")
const Fighter := preload("res://scripts/npc/fighter.gd")
const Dummy := preload("res://scripts/combat/training_dummy.gd")
const Look := preload("res://scripts/look.gd")
const Crowd := preload("res://scripts/crowd.gd")
const Held := preload("res://scripts/held.gd")
const Sway := preload("res://scripts/sway.gd")
const Player := preload("res://scripts/player.gd")
const DT := 1.0 / 60.0

static func run(t: SceneTree) -> void:
	var figures := {"the player": Look.person(Look.DEFAULT), "a rival": Crowd.person("Male_Adult_18", 1.8)}
	for who in figures:
		t.root.add_child(figures[who])
		_contact(t, figures[who], who)
		_in_hand(t, figures[who], who)
	_sway(t, figures["a rival"])
	_leaps(t, figures["the player"])
	for who in figures:
		figures[who].free()
	await _blow(t)
	await _round_a_car(t)
	t._finished.append(GROUP)

## The striking hand is as far out as it goes when the blow counts, for the player's quick blows
## and for a rival's slower ones.
static func _contact(t: SceneTree, who: Node3D, name: String) -> void:
	var ap := Art.anim_player(who)
	var sk: Skeleton3D = who.find_children("*", "Skeleton3D", true, false)[0]
	for anim: StringName in Melee.BLOWS:
		var from: float = Melee.BLOWS[anim][0]
		var hand := "l" if anim == &"punch_2" else "r"
		var bone := maxi(sk.find_bone("hand_" + hand), sk.find_bone("Bip01 %s Hand" % hand.to_upper()))
		var far := -INF
		var when := 0.0
		var reach := []
		ap.play(anim, 0.0)
		var at := from
		while at < 0.6:
			ap.seek(at, true)
			reach.append([at, (sk.global_transform * sk.get_bone_global_pose(bone)).origin.z])
			far = maxf(far, reach[-1][1])
			at += 0.005
		for r in reach:
			if r[1] >= far - 0.03:
				when = r[0]
				break
		for after in [Melee.contact_after(anim), Fighter.SWING_WIND_UP]:
			var speed: float = (Melee.BLOWS[anim][1] - from) / after
			var off: float = (when - from) / speed - after
			t._check(absf(off) <= 0.03, "%s, %s landing after %.2f s: the hand arrives within 0.03 s of the damage (%.3f s off)" % [name, anim, after, off])

static func _in_hand(t: SceneTree, who: Node3D, name: String) -> void:
	t._check(Held.shown(who) == "", "%s starts with empty hands" % name)
	Held.show(who, "fists")
	t._check(Held.shown(who) == "", "%s: fists are nothing to see" % name)
	var chest := who.global_position + Vector3(0, 1.3, 0)
	t._check(Held.muzzle(who, chest) == chest, "with no gun a shot starts where it is told to")
	var ap := Art.anim_player(who)
	for weapon in ["bat", "baton", "handgun"]:
		Held.show(who, weapon)
		var box: AABB = Held.mesh(weapon).get_aabb()
		t._check(Held.shown(who) == weapon and box.get_longest_axis_size() > 0.15 and box.get_longest_axis_size() < 0.95,
			"%s has the %s in hand, true to size (%.2f m)" % [name, weapon, box.get_longest_axis_size()])
	ap.play(&"pistol_aim", 0.0)
	ap.seek(0.0, true)
	var at := Held.muzzle(who, chest)
	t._check(at.z > 0.45 and at.z < 0.95 and absf(at.y - 1.47) < 0.15 and absf(at.x) < 0.3, "%s aiming: the barrel ends in front, at eye level (%s)" % [name, at])
	Held.show(who, "")
	t._check(Held.shown(who) == "", "%s puts it away" % name)

static func _sway(t: SceneTree, who: Node3D) -> void:
	var s: Node = Sway.of(who)
	t._check(s != null and Sway.of(who) == s, "one sway for each figure")
	s.hit(Vector3(0, 0, 1), 1.0)
	var most := 0.0
	for i in 60:
		s.step(DT)
		most = maxf(most, s.over().y)
	t._check(most > 0.08 and most <= Sway.MOST and s.over().length() < 0.01, "a blow rocks the body away from it and back within a second (%.2f rad)" % most)
	s.hold(0.05)
	t._check(s.holding() and Art.anim_player(who).process_mode == Node.PROCESS_MODE_DISABLED, "the moves stand still for a blink")
	for i in 4:
		s.step(DT)
	t._check(not s.holding() and Art.anim_player(who).process_mode == Node.PROCESS_MODE_INHERIT, "and go on")

static func _leaps(t: SceneTree, who: Node3D) -> void:
	var ap := Art.anim_player(who)
	for n in [&"jog", &"jump", &"jump_air", &"jump_land"]:
		t._check(ap.has_animation(n), "the player has the '%s' move" % n)
	t._check(ap.get_animation(&"jog").loop_mode == Animation.LOOP_LINEAR and ap.get_animation(&"jump_air").loop_mode == Animation.LOOP_LINEAR
		and ap.get_animation(&"jump").loop_mode == Animation.LOOP_NONE, "the jog and the time in the air go on, the leap doesn't")
	Art.play(who, &"jump")
	Look.move(who, 0.0)
	t._check(ap.current_animation == "jump", "a leap is not cut off standing")
	Look.move(who, 4.5)
	t._check(ap.current_animation == "jog", "feet that run on end it (%s)" % ap.current_animation)

## A player's swing: nothing happens to the target until the fist arrives, then all of it at once.
static func _blow(t: SceneTree) -> void:
	var p: Node3D = Player.new()
	var gs = t.root.get_node("/root/GameState")
	var kept := [gs.weapons.duplicate(true), gs.ammo.duplicate(true), gs.heat, gs.rep]
	p.position = Vector3(900, 0.1, 0)
	t.root.add_child(p)
	p.set_physics_process(false)
	p.set_process(false)
	await t.process_frame
	var d: Node3D = Dummy.new()
	t.root.add_child(d)
	d.global_position = p.global_position + Vector3(0, 0, -1.1)
	await t.physics_frame
	await t.physics_frame
	var said := []
	p.blow_landed.connect(func(r): said.append(r))
	p.inventory.current = "fists"
	t._check(p.attack() == &"swing" and d.health.hp == Dummy.MAX_HP and said.is_empty(), "a swing begins and nothing is hurt yet")
	t._check(p.attack() == &"", "one swing at a time")
	var after := Melee.contact_after(&"punch_1")
	p._swing_tick(after - 0.02)
	t._check(d.health.hp == Dummy.MAX_HP, "still nothing a moment before the fist is there")
	p._swing_tick(0.02)
	t._check(d.health.hp == Dummy.MAX_HP - 6.0 and said == [&"hit"], "then the blow counts, once (%s)" % [said])
	t._check(p._shake > 0.0, "and the view shakes a little")
	p._swing_cool = 0.0
	d.global_position.z -= 5.0
	await t.physics_frame
	await t.physics_frame
	p.attack()
	p._swing_tick(1.0)
	t._check(said.back() == &"miss" and d.health.hp == Dummy.MAX_HP - 6.0, "somebody who got away in time is missed")
	p._swing_cool = 0.0
	p.attack()
	p.frozen = true
	p._swing_tick(1.0)
	t._check(said.size() == 3 and said.back() == &"miss" and p._blow.is_empty(), "going down in mid-swing: the blow comes to nothing")
	p.free()
	d.free()
	gs.weapons = kept[0]
	gs.ammo = kept[1]
	gs.heat = kept[2]
	gs.rep = kept[3]

static func _box(t: SceneTree, at: Vector3, size: Vector3, layer: int) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = layer
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	cs.shape = s
	b.add_child(cs)
	t.root.add_child(b)
	b.global_position = at
	return b

## Between a rival and you stands a parked car (either kind): they come round it, never through it.
static func _round_a_car(t: SceneTree) -> void:
	for layer in [32, 4]:
		var base := Vector3(1000 + layer * 10, 0, 0)
		var made: Array[Node] = [_box(t, base + Vector3(0, -0.5, 0), Vector3(60, 1, 60), 1), _box(t, base + Vector3(0, 0.7, 0), Vector3(4.8, 1.4, 1.9), layer)]
		var you: Node3D = Dummy.new()
		t.root.add_child(you)
		you.global_position = base + Vector3(0.6, 0, 3.6)
		var f: Node3D = Fighter.new()
		f.hostile_to_player = true
		f.position = base + Vector3(0.2, 0, -4)
		t.root.add_child(f)
		f.set_physics_process(false)
		f.target = you
		f.provoke()
		await t.physics_frame
		await t.physics_frame
		var inside := 0
		var there := -1.0
		for i in 60 * 6:
			f.step(DT)
			var l: Vector3 = f.global_position - base
			if absf(l.x) < 2.4 and absf(l.z) < 0.95:
				inside += 1
			if Vector2(f.global_position.x - you.global_position.x, f.global_position.z - you.global_position.z).length() < 1.6:
				there = i * DT
				break
		t._check(inside == 0 and there > 0.0, "a rival comes round a parked car on layer %d (%d steps inside it, there after %.1f s)" % [layer, inside, there])
		f.free()
		you.free()
		for m in made:
			m.free()
