extends RefCounted
## Health and damage kinds: damage clamps at 0 and downs once; the killing blow's kind
## decides knocked out vs killed; regen waits 6 s after a hit and never revives a body.

const GROUP := "health"
const HealthScript := preload("res://scripts/combat/health.gd")
const DamageKinds := preload("res://scripts/combat/damage.gd")

static var _downs := 0

static func _make(t: SceneTree):
	var h: Node = HealthScript.new()
	t.root.add_child(h)
	return h

static func _on_down(_k: int, _s: Node) -> void:
	_downs += 1

static func run(t: SceneTree) -> void:
	t._check(DamageKinds.outcome(DamageKinds.MELEE) == &"knocked_out", "melee knocks out")
	t._check(DamageKinds.outcome(DamageKinds.GUN) == &"killed", "a gun kills")

	var h = _make(t)
	_downs = 0
	h.downed.connect(_on_down)
	h.take(30.0, DamageKinds.MELEE, null)
	t._check(is_equal_approx(h.hp, 70.0) and not h.is_down(), "damage lowers hp")
	h.take(0.0, DamageKinds.MELEE, null)
	h.take(-20.0, DamageKinds.MELEE, null)
	t._check(is_equal_approx(h.hp, 70.0), "zero and negative amounts are ignored")
	h.take(500.0, DamageKinds.MELEE, null)
	t._check(h.hp == 0.0 and h.is_down() and _downs == 1, "hp clamps at 0 and downed fires once")
	h.take(10.0, DamageKinds.GUN, null)
	t._check(_downs == 1 and h.outcome() == &"knocked_out", "taking damage while down does nothing")
	h.free()

	var a = _make(t)
	a.take(40.0, DamageKinds.MELEE, null)
	a.take(60.0, DamageKinds.GUN, null)
	t._check(a.outcome() == &"killed", "40 melee then 60 gun -> killed")
	a.free()
	var b = _make(t)
	b.take(60.0, DamageKinds.GUN, null)
	b.take(40.0, DamageKinds.MELEE, null)
	t._check(b.outcome() == &"knocked_out", "60 gun then 40 melee -> knocked out")
	b.revive()
	t._check(is_equal_approx(b.hp, 50.0) and not b.is_down() and b.outcome() == &"", "revive brings back half hp")
	b.free()

	var r = _make(t)
	r.take(50.0, DamageKinds.MELEE, null)
	r._process(5.9)
	t._check(is_equal_approx(r.hp, 50.0), "no regen before 6 s")
	r._process(1.1)
	r._process(1.0)
	t._check(r.hp > 50.0, "regen starts after 6 s")
	r.take(10.0, DamageKinds.MELEE, null)
	var after: float = r.hp
	r._process(3.0)
	t._check(is_equal_approx(r.hp, after), "a new hit restarts the delay")
	r.free()

	var d = _make(t)
	d.take(100.0, DamageKinds.MELEE, null)
	d._process(60.0)
	t._check(d.is_down() and d.hp == 0.0, "regen never revives a downed body")
	d.free()
	t._finished.append(GROUP)
