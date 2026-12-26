extends RefCounted
## Melee: a swing reaches only so far and so wide, not through a wall; the combo goes
## 0, 1, 2 and starts over after a pause; a guard halves melee blows and not bullets;
## the third combo hit or a bat staggers, and a staggered target is taken down at once.

const GROUP := "melee"
const Melee := preload("res://scripts/combat/melee.gd")
const Damage := preload("res://scripts/combat/damage.gd")
const HealthScript := preload("res://scripts/combat/health.gd")
const Dummy := preload("res://scripts/combat/training_dummy.gd")
const WeaponCatalog := preload("res://scripts/catalog/weapons.gd")

static func _dummy(t: SceneTree, at: Vector3) -> Node3D:
	var d: Node3D = Dummy.new()
	t.root.add_child(d)
	d.global_position = at
	return d

static func run(t: SceneTree) -> void:
	var o := Vector3.ZERO
	var f := Vector3(0, 0, -1)
	var ahead := _dummy(t, Vector3(0, 0, -1.5))
	var far := _dummy(t, Vector3(0, 0, -1.7))
	var side := _dummy(t, Vector3(1.0, 0, -0.5))  # 63 degrees off the facing
	var behind := _dummy(t, Vector3(0, 0, 1.0))
	var all: Array = [far, side, behind, ahead]
	var got := Melee.hit_targets(o, f, 1.6, 100.0, all)
	t._check(got.size() == 1 and got[0] == ahead, "reach 1.6, arc 100: only the one 1.5 m ahead is hit")
	got = Melee.hit_targets(o, f, 1.8, 100.0, all)
	t._check(got.size() == 2 and got[0] == ahead and got[1] == far, "a longer reach takes the next one too, nearest first")
	got = Melee.hit_targets(o, f, 1.8, 130.0, all)
	t._check(side in got and not behind in got, "a 130 degree arc takes the one 63 degrees off, never the one behind")
	t._check(Melee.hit_targets(o, Vector3.ZERO, 2.0, 360.0, all).is_empty(), "no facing, no hits")
	ahead.health.take(500.0, Damage.MELEE, null)
	t._check(not ahead in Melee.hit_targets(o, f, 1.8, 100.0, all), "someone already down isn't hit again")

	# A wall on the world layer between attacker and target blocks the swing.
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 3, 0.2)
	cs.shape = box
	wall.add_child(cs)
	t.root.add_child(wall)
	wall.global_position = Vector3(10, 1.5, -0.7)
	var past := _dummy(t, Vector3(10, 0, -1.4))
	var clear := _dummy(t, Vector3(14, 0, -1.4))
	await t.physics_frame
	await t.physics_frame
	var space := t.root.get_world_3d().direct_space_state
	t._check(Melee.hit_targets(Vector3(10, 0, 0), f, 1.6, 100.0, [past], space).is_empty(), "a target behind a wall is not hit")
	t._check(Melee.hit_targets(Vector3(14, 0, 0), f, 1.6, 100.0, [clear], space) == [clear], "the same swing with no wall lands")

	# Combo.
	t._check(Melee.combo_step(-1, 0.0) == 0, "the first swing is step 0")
	t._check(Melee.combo_step(0, 0.4) == 1 and Melee.combo_step(1, 0.4) == 2, "quick swings go 0, 1, 2")
	t._check(Melee.combo_step(2, 0.4) == 0, "after the third it goes round to 0")
	t._check(Melee.combo_step(1, 0.81) == 0, "a pause over 0.8 s starts over")
	var slow := float(WeaponCatalog.by_id("bat").rate)
	t._check(Melee.combo_step(0, slow + 0.1, slow) == 1 and Melee.combo_step(0, slow + 0.5, slow) == 0, "a bat is slow, but its second swing can be reached")

	# Block.
	t._check(is_equal_approx(Melee.blocked(20.0, Damage.MELEE, true), 10.0), "a guard halves a melee blow")
	t._check(is_equal_approx(Melee.blocked(20.0, Damage.GUN, true), 20.0), "a guard does nothing against a bullet")
	t._check(is_equal_approx(Melee.blocked(20.0, Damage.MELEE, false), 20.0), "no guard, full damage")
	var h: Node = HealthScript.new()
	t.root.add_child(h)
	h.blocking = true
	h.take(20.0, Damage.MELEE, null)
	h.take(10.0, Damage.GUN, null)
	t._check(is_equal_approx(h.hp, 80.0), "Health with a guard up: 10 from a 20 melee blow, 10 from a 10 bullet (hp %.1f)" % h.hp)
	h.free()

	# Stagger and takedown.
	var fists := WeaponCatalog.by_id("fists")
	var bat := WeaponCatalog.by_id("bat")
	var d := _dummy(t, Vector3(20, 0, 0))
	t._check(Melee.strike(d, fists, 0, null) == &"hit" and not d.staggered, "a first punch doesn't stagger")
	Melee.strike(d, fists, 1, null)
	Melee.strike(d, fists, 2, null)
	t._check(d.staggered and is_equal_approx(d.health.hp, 22.0), "the third combo hit staggers (hp %.1f)" % d.health.hp)
	t._check(Melee.strike(d, fists, 0, t.root) == &"takedown" and d.health.is_down() and d.health.outcome() == &"knocked_out",
		"a takedown on a staggered target downs it at once, knocked out")
	var e := _dummy(t, Vector3(22, 0, 0))
	Melee.strike(e, bat, 0, null)
	t._check(e.staggered and is_equal_approx(e.health.hp, 20.0), "a bat staggers on the first hit")
	t._check(Melee.strike(null, fists, 0, null) == &"", "nothing to hit, nothing happens")
	var plain := Node3D.new()
	t._check(not Melee.is_staggered(plain), "a target with no stagger (the player) is never staggered")
	plain.free()
	t._check(Melee.swing_anim("bat", 1) == &"swing_2" and Melee.swing_anim("fists", 2) == &"punch_3", "bats swing, fists punch")
	var last := &""
	var twice := 0
	for i in 9:  # three combos on end
		var anim := Melee.swing_anim("bat", i % Melee.COMBO_STEPS, last)
		twice += 1 if anim == last else 0
		last = anim
	t._check(twice == 0, "the bat never swings the same way twice in a row")
	t._check(Melee.swing_anim("baton", 0) == &"baton_1" and Melee.swing_anim("baton", 1) == &"baton_2", "a baton is swung with one hand")

	for n in [ahead, far, side, behind, wall, past, clear, d, e]:
		n.queue_free()
	t._finished.append(GROUP)
