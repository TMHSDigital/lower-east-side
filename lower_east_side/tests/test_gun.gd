extends RefCounted
## The handgun: damage falls off from full at 15 m to half at its 40 m range; a shot
## hits the first thing on its line and a wall stops it; a round is spent per shot and
## a reload fills the magazine from the spare rounds; two shots take Calm to Wanted
## (day or night) and the fighters' group hears them; and held keys (aim, block, the
## stash hold) let go when the key is no longer down, even with no release event.

const GROUP := "gun"
const Gun := preload("res://scripts/combat/gun.gd")
const Targeting := preload("res://scripts/combat/targeting.gd")
const Damage := preload("res://scripts/combat/damage.gd")
const Dummy := preload("res://scripts/combat/training_dummy.gd")
const Inventory := preload("res://scripts/combat/inventory.gd")
const WeaponCatalog := preload("res://scripts/catalog/weapons.gd")
const StreetRules := preload("res://scripts/street_rules.gd")

## Stands in for a fighter (Task 15) to hear gunshots.
class Listener extends Node:
	var heard: Array = []
	func on_gunfire(pos: Vector3, dist: float) -> void:
		heard.append([pos, dist])

static func _dummy(t: SceneTree, at: Vector3) -> Node3D:
	var d: Node3D = Dummy.new()
	t.root.add_child(d)
	d.global_position = at
	return d

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.heat, gs.heat_scale, gs.weapons.duplicate(), gs.ammo.duplicate()]
	var hg := WeaponCatalog.by_id("handgun")

	# Falloff.
	t._check(is_equal_approx(Gun.damage_at(hg, 5.0), 24.0) and is_equal_approx(Gun.damage_at(hg, 15.0), 24.0), "full damage (24) up to 15 m")
	t._check(is_equal_approx(Gun.damage_at(hg, 27.5), 18.0), "halfway from 15 to 40 m: three quarters (%.2f)" % Gun.damage_at(hg, 27.5))
	t._check(is_equal_approx(Gun.damage_at(hg, 40.0), 12.0), "half at the 40 m range")
	t._check(Gun.damage_at(hg, 40.5) == 0.0, "nothing past the range")

	# What is seen of a shot: a thin faint streak that flies off, and a light too weak to bleach a face.
	var seen := Node3D.new()
	t.root.add_child(seen)
	Gun.effects(seen, Vector3.ZERO, Vector3(0, 0, 30))
	var streak: MeshInstance3D = seen.get_child(0)
	var glow: Array = seen.find_children("*", "OmniLight3D", true, false)
	t._check((streak.mesh as BoxMesh).size.x < 0.02 and streak.scale.z < 4.0 and ((streak.mesh as BoxMesh).material as StandardMaterial3D).albedo_color.a < 0.5, "a tracer is short, thin and faint")
	t._check(glow.size() == 1 and glow[0].light_energy < 1.0 and glow[0].position.z > 0.4, "the flash lights the street in front more than the face behind it")
	seen.free()

	# Hitscan: a wall stops the shot; the first body on the line is hit.
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 4, 0.3)
	cs.shape = box
	wall.add_child(cs)
	t.root.add_child(wall)
	wall.global_position = Vector3(200, 1.5, -5)
	var hidden := _dummy(t, Vector3(200, 0, -10))
	var front := _dummy(t, Vector3(210, 0, -6))
	var back := _dummy(t, Vector3(210, 0, -12))
	var far := _dummy(t, Vector3(220, 0, -30))
	await t.physics_frame
	await t.physics_frame
	var space := t.root.get_world_3d().direct_space_state
	var down := Vector3(0, 0, -1)
	var r := Gun.fire(Vector3(200, 1.2, 0), down, space, [], hg, null)
	t._check(r.hit == null and is_equal_approx(hidden.health.hp, 40.0) and absf(r.point.z - (-4.85)) < 0.1,
		"a wall stops the shot: nobody behind it is hurt (ended at z %.2f)" % r.point.z)
	r = Gun.fire(Vector3(210, 1.2, 0), down, space, [], hg, t.root)
	t._check(r.hit == front and is_equal_approx(front.health.hp, 16.0) and is_equal_approx(back.health.hp, 40.0),
		"the first body on the line takes 24, the one behind none")
	r = Gun.fire(Vector3(210, 1.2, 0), down, space, [], hg, t.root)
	t._check(front.health.is_down() and front.health.outcome() == &"killed", "two handgun hits down a 40 hp dummy, killed")
	r = Gun.fire(Vector3(220, 1.2, 0), down, space, [], hg, null)
	t._check(r.hit == far and absf(far.health.hp - (40.0 - Gun.damage_at(hg, 29.7))) < 0.3, "a hit at about 30 m lands with falloff (hp %.2f)" % far.health.hp)
	r = Gun.fire(Vector3(230, 1.2, 0), down, space, [], hg, null)
	t._check(r.hit == null and r.point.distance_to(Vector3(230, 1.2, -40)) < 0.01, "a miss ends at the gun's range")

	# Ammo.
	var inv: Object = Inventory.new()
	t._check(not inv.fire_round() and not inv.reload(), "no gun: nothing to fire or reload")
	inv.give("handgun")
	inv.add_ammo("handgun", 20)
	var changes := [0]
	inv.changed.connect(func(): changes[0] += 1)
	t._check(inv.fire_round() and inv.in_mag() == 11 and inv.ammo.handgun == 31 and inv.spare("handgun") == 20, "a shot spends one round from the magazine")
	t._check(changes[0] == 1, "firing emits changed (the save's ammo follows)")
	for i in 11:
		inv.fire_round()
	t._check(inv.in_mag() == 0 and not inv.fire_round(), "an empty magazine won't fire")
	t._check(inv.reload() and inv.in_mag() == 12 and inv.spare("handgun") == 8 and changes[0] == 13, "a reload fills 12 from the 20 spare, leaving 8, and emits changed")
	t._check(not inv.reload(), "a full magazine has nothing to reload")
	for i in 12:
		inv.fire_round()
	t._check(inv.reload() and inv.in_mag() == 8 and inv.spare("handgun") == 0, "the last 8 spare load as 8")
	for i in 8:
		inv.fire_round()
	t._check(not inv.reload() and inv.ammo.handgun == 0, "no rounds left: no reload")

	# Heat and who hears it.
	var listener := Listener.new()
	t.root.add_child(listener)
	listener.add_to_group("hears_gunfire")
	gs.heat = 0.0
	gs.heat_scale = 0.75  # night
	StreetRules.gunfire(t, Vector3(1, 0, 2))
	t._check(gs.heat_level() < 2, "one shot isn't Wanted yet (heat %.1f)" % gs.heat)
	StreetRules.gunfire(t, Vector3(1, 0, 2))
	t._check(gs.heat_level() == 2, "two shots take Calm to Wanted, even at night (heat %.1f)" % gs.heat)
	t._check(listener.heard.size() == 2 and listener.heard[0][0] == Vector3(1, 0, 2) and listener.heard[0][1] == 60.0,
		"fighters hear each shot, with its place and the 60 m reach")
	listener.queue_free()

	# Held keys follow the key as it is, each frame: no stuck guard, aim or stash hold.
	var player: Node = load("res://scripts/player.gd").new()
	t.root.add_child(player)
	player.global_position = Vector3(300, 0.5, 0)
	await t.process_frame
	Input.action_press("block")
	await t.process_frame
	t._check(player.blocking, "a held block key raises the guard")
	Input.action_release("block")  # no release event reaches the player: as if let go while paused
	await t.process_frame
	t._check(not player.blocking, "a block key no longer down drops the guard next frame")
	player.inventory.give("handgun")
	Input.action_press("aim")
	await t.process_frame
	t._check(player.aiming, "holding aim with the gun in hand aims")
	Input.action_release("aim")
	await t.process_frame
	t._check(not player.aiming and player.locked == null, "an aim key no longer down lowers the gun")
	player.inventory.current = "fists"
	Input.action_press("aim")
	await t.process_frame
	t._check(not player.aiming, "no aiming with fists")
	Input.action_release("aim")
	player._stash_hold = 0.3
	await t.process_frame
	t._check(player._stash_hold == 0.0, "a stash hold with the key up is let go, taking nothing out")
	await _stash_down(t, player)
	t._check(player.shoot().is_empty(), "no gun in hand: no shot")

	# A lock lets go only for a firm pull: small corrections spread over time keep it.
	var ground := StaticBody3D.new()
	var fcs := CollisionShape3D.new()
	var fbox := BoxShape3D.new()
	fbox.size = Vector3(30, 1, 30)
	fcs.shape = fbox
	ground.add_child(fcs)
	t.root.add_child(ground)
	ground.global_position = Vector3(400, -0.5, 0)
	player.global_position = Vector3(400, 0.1, 0)
	player.face_yaw(0.0)  # looking along -z
	var target := _dummy(t, Vector3(400, 0, -6))
	player.inventory.current = "handgun"
	await t.physics_frame
	await t.physics_frame
	await t.process_frame  # the camera turns to the new yaw
	await t.process_frame
	Input.action_press("aim")
	await t.process_frame
	t._check(player.aiming and player.locked == target, "aim locks on to the dummy ahead (aiming %s, locked %s)" % [player.aiming, player.locked])
	for i in 8:
		player.pull_lock(30.0)  # 240 px in all, 30 at a time over about 1.5 s
		await t.create_timer(0.2).timeout
	t._check(player.locked == target, "small sideways corrections over time keep the lock")
	player.pull_lock(100.0)
	t._check(player.locked == null, "one firm pull lets go into free aim")
	Input.action_release("aim")
	await t.process_frame
	target.queue_free()
	ground.queue_free()
	player.queue_free()

	gs.heat = saved[0]
	gs.heat_scale = saved[1]
	gs.weapons = saved[2]
	gs.ammo = saved[3]
	for n in [wall, hidden, front, back, far]:
		n.queue_free()
	t._finished.append(GROUP)

## Going down with the stash key held moves no money, then or when the key comes up (#137).
static func _stash_down(t: SceneTree, player: Node3D) -> void:
	var gs: Node = t.root.get_node("GameState")
	var had := [gs.cash, gs.stash]
	var code := GDScript.new()
	code.source_code = "extends Node3D\nfunc can_stash() -> bool:\n\treturn true\n"
	code.reload()
	var place := Node3D.new()
	place.set_script(code)
	t.root.add_child(place)
	place.global_position = player.global_position
	player._nearby.append(place)
	gs.cash = 40
	gs.stash = 900
	t._check(player.stash_press(), "at the stash the key is taken")
	player.stash_tick(0.7)
	t._check(gs.cash == 940 and gs.stash == 0, "held long enough, it all comes out")
	player.stash_release()
	gs.cash = 40
	gs.stash = 900
	player.stash_press()
	player.stash_tick(0.2)
	player.health.set_block_signals(true)
	player.health.take(1000.0, 0, null)
	player.health.set_block_signals(false)
	player.stash_tick(0.7)
	t._check(gs.cash == 40 and gs.stash == 900, "going down in the middle of it takes nothing out (%d on you, %d in it)" % [gs.cash, gs.stash])
	player.stash_release()
	t._check(gs.cash == 40 and gs.stash == 900, "nor does letting go put anything in")
	t._check(not player.stash_press(), "and lying there the key does nothing")
	player.health.revive(1.0)
	player._nearby.erase(place)
	place.free()
	gs.cash = had[0]
	gs.stash = had[1]
