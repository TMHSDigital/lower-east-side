extends RefCounted
## Bystanders (scripts/pedestrian.gd, Task 17): a blow within 15 m (anyone's) or a shot within
## 40 m sends walkers running, farther off they stroll on; hurting one as the player costs
## "assault_civilian" heat and 5 rep once per downing; a hit walker is knocked down, gets up
## after a few seconds and runs; a gun kill is the "kill" event and fades; walkers never fight
## back; a lock prefers a fighter to a walker. A faded body with no open spot to come back
## at waits hidden and tries again, so the streets don't thin out (Task 28).

const GROUP := "bystanders"
const Ped := preload("res://scripts/pedestrian.gd")
const StreetRules := preload("res://scripts/street_rules.gd")
const Melee := preload("res://scripts/combat/melee.gd")
const Damage := preload("res://scripts/combat/damage.gd")
const Targeting := preload("res://scripts/combat/targeting.gd")
const WeaponCatalog := preload("res://scripts/catalog/weapons.gd")

static func _walker(t: SceneTree, x: float) -> Node3D:
	var w: Node3D = Ped.new()
	t.root.add_child(w)
	w.start(PackedVector2Array([Vector2(-200, 0), Vector2(200, 0)]), 5.0, 0, 1.0, 1, 200.0 + x)
	return w

static func _player(t: SceneTree) -> Node3D:
	var p := Node3D.new()
	p.add_to_group("player")
	t.root.add_child(p)
	return p

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.heat, gs.heat_scale, gs.rep]
	gs.heat_scale = 1.0
	gs.heat = 0.0
	gs.rep = 20
	_radii(t)
	_downing(t, gs)
	_no_fight_back(t)
	_lock(t)
	_respawn_retry(t)
	_struck(t)
	_shop_fronts(t)
	_meeting(t)
	_corners(t)
	gs.heat = saved[0]
	gs.heat_scale = saved[1]
	gs.rep = saved[2]
	t._finished.append(GROUP)

## Where streets meet: ways that cross at once or nearly, two lines that all but lie on each other, and
## one set down right behind another. Nobody goes through anybody, and all of them get on.
static func _corners(t: SceneTree) -> void:
	var e := PackedVector2Array([Vector2(6000, 6000), Vector2(6100, 6000)])
	for kind in [["crossing at once", 40.0, 40.0, 0.0], ["crossing just before", 40.0, 40.4, 0.0], ["crossing just after", 40.4, 40.0, 0.0],
			["coming the other way, 0.3 m to the right", 40.0, 46.0, 0.3], ["coming the other way, 0.3 m to the left", 40.0, 46.0, -0.3], ["one right behind another", 40.0, 40.25, 0.0]]:
		var a: Node3D = load("res://scripts/pedestrian.gd").new()
		var b: Node3D = load("res://scripts/pedestrian.gd").new()
		t.root.add_child(a)
		t.root.add_child(b)
		a.start(e, 5.0, 0, 1.0, 1, kind[1])
		var y: float = a.position.z
		if kind[0].begins_with("crossing"):  # south to north, over a's line 5 m ahead of 40
			var x: float = 6045.0 - 5.0 - a.CURB
			b.start(PackedVector2Array([Vector2(x + 2.0 * (5.0 + a.CURB), y - 45.0), Vector2(x + 2.0 * (5.0 + a.CURB), y + 55.0)]), 5.0, 0, 1.0, 1, kind[2])
			t._check(absf(b.position.x - 6045.0) < 0.01, "their ways cross where they should (%.2f)" % b.position.x)
		else:
			b.start(PackedVector2Array([e[0] + Vector2(0, kind[3]), e[1] + Vector2(0, kind[3])]), 5.0, 0, 1.0, -1 if kind[0].begins_with("coming") else 1, kind[2])
		var from := [a.position, b.position]
		var least := INF
		var end := INF
		for i in 60 * 10:
			for w in [a, b]:
				w._physics_process(1.0 / 60.0)
			end = a.position.distance_to(b.position)
			if i > 90 or not kind[0].begins_with("one"):
				least = minf(least, end)
		t._check(least > 0.5, "%s: they don't go through each other (%.2f m apart)" % [kind[0], least])
		t._check(minf(a.position.distance_to(from[0]), b.position.distance_to(from[1])) > 9.0, "%s: and both walk on (%.1f and %.1f m in 10 s)" % [kind[0], a.position.distance_to(from[0]), b.position.distance_to(from[1])])
		a.free()
		b.free()

## Two on one sidewalk pass each other, each on their own right, and go back to their line; one
## runs round somebody slower; and nobody steps to where a wall is.
static func _meeting(t: SceneTree) -> void:
	var line := PackedVector2Array([Vector2(6000, 6000), Vector2(6100, 6000)])
	for kind in ["meet", "run", "wall"]:
		var a: Node3D = load("res://scripts/pedestrian.gd").new()
		var b: Node3D = load("res://scripts/pedestrian.gd").new()
		t.root.add_child(a)
		t.root.add_child(b)
		a.start(line, 5.0, 0, 1.0, 1, 40.0)
		b.start(line, 5.0, 0, 1.0, 1 if kind == "run" else -1, 46.0)
		var on: float = a.position.z
		if kind == "run":
			a._flee = 60.0
		if kind == "wall":
			a.open_check = func(p: Vector2) -> bool: return p.y < on + 0.1
		var least := INF
		var most_turn := 0.0
		for i in 60 * 6:
			var was: Vector3 = a.position
			for w in [a, b]:
				w._physics_process(1.0 / 60.0)
			least = minf(least, a.position.distance_to(b.position))
			most_turn = maxf(most_turn, absf(a.position.z - was.z) * 60.0)
		if kind == "wall":
			t._check(is_equal_approx(a.position.z, on) and least > 0.6, "one with a wall beside them stays on the line, the other steps aside for both (%.2f m)" % least)
		else:
			t._check(least > 0.6, "%s: they don't go through each other (%.2f m apart)" % [kind, least])
			t._check(a.position.x > b.position.x and absf(a.position.z - on) < 0.05 and absf(b.position.z - on) < 0.05, "%s: and are back on their line after it" % kind)
			t._check(most_turn < 1.3, "%s: stepping aside is a walk, not a jump (%.2f m/s)" % [kind, most_turn])
		a.free()
		b.free()

static func _radii(t: SceneTree) -> void:
	var near: Node3D = _walker(t, 14.0)
	var far: Node3D = _walker(t, 16.0)
	var shot_near: Node3D = _walker(t, 39.0)
	var shot_far: Node3D = _walker(t, 41.0)
	var at := Vector3(0, 0, 6.6)
	for w in [near, far, shot_near, shot_far]:
		w.position.z = 6.6
		w.position.x = w._t - 200.0
	StreetRules.fight(t, at)
	t._check(near.fleeing() and not far.fleeing() and not shot_near.fleeing(), "a blow sends walkers within 15 m running, not those at 16 m")
	for w in [near, far, shot_near, shot_far]:
		w._flee = 0.0
	StreetRules.npc_gunfire(t, at)
	t._check(near.fleeing() and far.fleeing() and shot_near.fleeing() and not shot_far.fleeing(), "a shot sends walkers within 40 m running, not those at 41 m")
	# Any landed blow (Melee.strike) does it, whoever swings.
	for w in [near, far, shot_near, shot_far]:
		w._flee = 0.0
	var brawler := Node3D.new()
	t.root.add_child(brawler)
	brawler.position = at
	var dummy: Node3D = load("res://scripts/combat/training_dummy.gd").new()
	t.root.add_child(dummy)
	dummy.position = at + Vector3(0, 0, 1)
	Melee.strike(dummy, WeaponCatalog.by_id("fists"), 0, brawler)
	t._check(near.fleeing() and not far.fleeing(), "a punch landing anywhere makes the walkers around it run")
	for n in [near, far, shot_near, shot_far, brawler, dummy]:
		n.queue_free()

## A shop front across the sidewalk (#98): it has no collider, so the open-ground check
## doesn't see it, but walkers turn back before it as they do at a building.
static func _shop_fronts(t: SceneTree) -> void:
	var shop: Node3D = load("res://scripts/business.gd").new()
	shop.configure("bodega")
	t.root.add_child(shop)
	shop.position = Vector3(300, 0, 7.0)  # the walkers' line is z = 6.8
	shop.rotation.y = PI  # its door faces the street, -z
	t._check(shop.in_front(Vector2(301, 6.8)) and not shop.in_front(Vector2(302, 6.8)) and shop.in_front(Vector2(301.8, 6.8), 0.3),
		"a front is as wide as its awning, and a margin widens it")
	t._check(shop.in_front(Vector2(300, 7.4)) and not shop.in_front(Vector2(300, 7.6)) and not shop.in_front(Vector2(300, 5.0)),
		"it reaches from the wall to the fruit stand, not into the street")
	var w: Node3D = Ped.new()
	t.root.add_child(w)
	w.set_physics_process(false)
	w.start(PackedVector2Array([Vector2(280, 0), Vector2(320, 0)]), 5.0, 0, 1.0, 1, 5.0)
	var furthest := 0.0
	for i in 200:
		w.advance(0.1)
		furthest = maxf(furthest, w.position.x)
	t._check(w._dir == -1 and furthest > 296.0 and furthest < 298.2, "a walker turns back before a shop front (got to x=%.1f)" % furthest)
	# A carjacked driver can start out at one: they walk on out of it, and don't come back in.
	w.start(PackedVector2Array([Vector2(280, 0), Vector2(320, 0)]), 5.0, 0, 1.0, 1, 20.0)
	for i in 30:
		w.advance(0.1)
	t._check(w._dir == 1 and is_equal_approx(w.position.x, 303.0), "one who starts at a front walks out of it (x=%.1f)" % w.position.x)
	# Running, they turn round at the player rather than go through them.
	var player := _player(t)
	player.position = Vector3(306, 0, 6.8)
	w.player = player
	w._flee = 5.0
	var nearest := INF
	for i in 40:
		w._physics_process(1.0 / 60.0)
		nearest = minf(nearest, w.position.distance_to(player.position))
	t._check(w._dir == -1 and nearest > 0.9, "a running walker turns round at the player (%.1f m off)" % nearest)
	# Caught between the player and the front, with nowhere to run: they stand still.
	_caught(t, w, player, 25.0, "a shop front")
	shop.position.x = 900.0
	w.open_check = func(p: Vector2) -> bool: return p.x > 301.8
	_caught(t, w, player, 25.0, "a wall")
	w.open_check = Callable()
	_caught(t, w, player, 2.0, "the end of the street")
	for n in [shop, w, player]:
		n.free()

## A running walker who came from `from` metres along the street and got as far back as
## `what` lets them, with the player just ahead: no turning on the spot. Once the player
## steps away they run on.
static func _caught(t: SceneTree, w: Node3D, player: Node3D, from: float, what: String) -> void:
	w.start(PackedVector2Array([Vector2(280, 0), Vector2(320, 0)]), 5.0, 0, 1.0, -1, from)
	for i in 100:
		if w._dir == -1:
			w.advance(0.05)
	var x0 := w.position.x
	player.position = Vector3(x0 + 0.6, 0, 6.8)
	w._flee = 5.0
	var turns := 0
	var dir: int = w._dir
	for i in 30:
		w._physics_process(1.0 / 60.0)
		turns += int(w._dir != dir)
		dir = w._dir
	t._check(turns == 0 and absf(w.position.x - x0) < 0.1 and w._anim == -1.0,
		"a running walker caught between the player and %s stands still, not running on the spot (%d turns)" % [what, turns])
	player.position.x += 20.0
	for i in 30:
		w._physics_process(1.0 / 60.0)
	t._check(w.position.x > x0 + 1.0, "and runs on once the player steps away (%.1f m)" % (w.position.x - x0))

static func _downing(t: SceneTree, gs: Node) -> void:
	var player := _player(t)
	var w: Node3D = _walker(t, 0.0)
	w.player = player
	var fists := WeaponCatalog.by_id("fists")
	t._check(w.is_in_group("fightable") and w.health.max_hp == 30.0, "a walker is fightable, with 30 hp")
	gs.heat = 0.0
	var rep0: int = gs.rep
	Melee.strike(w, fists, 0, player)
	var one: float = gs.heat
	t._check(is_equal_approx(one, StreetRules.HEAT_EVENTS[&"assault_civilian"].heat) and gs.rep == rep0 - 5 and w.fleeing() and w.staggered,
		"the first punch: assault heat %.1f once, -5 rep, and the walker runs, flinching" % one)
	var r := Melee.strike(w, fists, 1, player)
	t._check(r == &"takedown" and w.is_down() and w.health.outcome() == &"knocked_out" and not w.is_in_group("fightable"),
		"a second punch takes a flinching walker down, knocked out")
	t._check(is_equal_approx(gs.heat, one) and gs.rep == rep0 - 5, "the downing adds no more heat or rep (heat %.1f)" % gs.heat)
	w.health.take(5.0, Damage.MELEE, player)
	t._check(is_equal_approx(gs.heat, one), "blows on a body already down do nothing")
	w.tick_down(Ped.KO_GET_UP - 0.5)
	t._check(w.is_down(), "still lying there just before the get-up time")
	w.tick_down(1.0)
	t._check(not w.is_down() and w.health.hp == w.health.max_hp and w.is_in_group("fightable") and w.fleeing(), "after %d s the walker gets up, whole, and runs" % Ped.KO_GET_UP)
	# A new beating is a new assault.
	Melee.strike(w, fists, 0, player)
	t._check(gs.heat > one + 1.0 and gs.rep == rep0 - 10, "hurting them again after they got up costs again")
	# A gun kill: "kill" event once, no get-up.
	gs.heat = 0.0
	var v: Node3D = _walker(t, 3.0)
	v.player = player
	v.health.take(24.0, Damage.GUN, player)
	t._check(not v.is_down() and v.fleeing() and is_equal_approx(gs.heat, 12.0), "one shot hurts and scares, no kill yet (heat %.1f)" % gs.heat)
	v.health.take(24.0, Damage.GUN, player)
	var expect: float = 12.0 + StreetRules.HEAT_EVENTS[&"kill"].heat
	t._check(v.health.outcome() == &"killed" and is_equal_approx(gs.heat, expect), "a gun kill adds the kill heat once (heat %.1f)" % gs.heat)
	v.tick_down(Ped.KO_GET_UP + 1.0)
	t._check(v.is_down(), "a killed walker doesn't get up")
	# A fighter's stray blow costs the player nothing.
	gs.heat = 0.0
	var other: Node3D = _walker(t, 6.0)
	other.health.take(60.0, Damage.GUN, Node3D.new())
	t._check(gs.heat == 0.0 and other.is_down(), "a walker someone else hurt costs the player no heat")
	for n in [w, v, other, player]:
		n.queue_free()

static func _no_fight_back(t: SceneTree) -> void:
	var player := _player(t)
	var w: Node3D = _walker(t, 0.0)
	w.player = player
	var hp0: float = 100.0
	var h = load("res://scripts/combat/health.gd").new()
	h.max_hp = hp0
	player.add_child(h)
	player.set("health", null)
	Melee.strike(w, WeaponCatalog.by_id("bat"), 0, player)
	for i in 600:
		w._physics_process(1.0 / 60.0)
	t._check(h.hp == hp0 and w.get_script().get_script_method_list().filter(func(m): return m.name in ["attack", "provoke", "step"]).is_empty(),
		"a hit walker has no attack at all: it runs, never swings")
	t._check(not w.is_in_group("fighters") and not w.is_in_group("hears_gunfire"), "walkers are not fighters")
	for n in [w, player]:
		n.queue_free()

static func _lock(t: SceneTree) -> void:
	var w: Node3D = _walker(t, 0.0)
	w.position = Vector3(0, 0, 3)
	var thug := Node3D.new()
	thug.add_to_group("fightable")
	t.root.add_child(thug)
	thug.position = Vector3(0, 0, 9)
	var from := Vector3.ZERO
	var both := [w, thug]
	t._check(Targeting.best(from, Vector3(0, 0, 1), both, 30.0, 45.0) == thug, "a lock takes the fighter though a walker is nearer")
	t._check(Targeting.best(from, Vector3(0, 0, 1), [w], 30.0, 45.0) == w, "with only a walker in the cone, a lock may take them")
	t._check(Targeting.prefer_fighters(both) == [thug] and Targeting.prefer_fighters([w]) == [w], "switching target skips walkers while a fighter is in view")
	w.queue_free()
	thug.queue_free()

## Task 28: a killed walker whose respawn finds no open spot is parked (hidden, out of
## every group) and tries again, instead of being freed for good.
static func _respawn_retry(t: SceneTree) -> void:
	var player := _player(t)
	var v: Node3D = _walker(t, 3.0)
	v.player = player
	v.network = [{"pts": PackedVector2Array([Vector2(-200, 60), Vector2(200, 60)]), "w": 10.0}]
	var open := [false]
	v.open_check = func(_p: Vector2) -> bool: return open[0]
	v.health.take(60.0, Damage.GUN, null)
	t._check(v.is_down() and v.health.outcome() == &"killed", "the walker is killed")
	v._recycle()  # what the fade ends in
	t._check(is_instance_valid(v) and not v.is_queued_for_deletion() and v.is_parked() and not v.visible,
		"with no open spot the body isn't freed: it waits, hidden")
	t._check(not v.is_in_group("fightable") and not v.is_in_group("pedestrians"),
		"a parked walker is out of fights, shots and witness counts")
	v._physics_process(Ped.RESPAWN_RETRY + 0.1)
	t._check(v.is_parked(), "still parked while no spot is open")
	open[0] = true
	v._physics_process(Ped.RESPAWN_RETRY + 0.1)
	var d := Vector2(v.position.x, v.position.z).length()
	t._check(not v.is_parked() and v.visible and v.is_in_group("fightable") and v.is_in_group("pedestrians")
		and not v.is_down() and d >= Ped.NEAR_MIN - 1.0 and d <= Ped.NEAR_MAX + 1.0,
		"once a spot opens the walker comes back near the player, whole (%.1f m)" % d)
	for n in [v, player]:
		n.queue_free()

## Struck from behind, a walker is sent on a step, turns to whoever did it, and then runs.
static func _struck(t: SceneTree) -> void:
	var w: Node3D = Ped.new()
	t.root.add_child(w)
	w.set_physics_process(false)
	w.start(PackedVector2Array([Vector2(280, 0), Vector2(320, 0)]), 5.0, 0, 1.0, 1, 10.0)
	var brawler := Node3D.new()
	t.root.add_child(brawler)
	brawler.position = w.position - Vector3(1, 0, 0)
	var from := w.position
	Melee.strike(w, WeaponCatalog.by_id("fists"), 0, brawler)
	w.shove(Vector3(Melee.PUSH, 0, 0))
	for i in 24:
		w._physics_process(1.0 / 60.0)
	var gone: float = w.position.x - from.x
	t._check(gone > 0.1 and gone < 0.5, "a blow sends a walker back a step (%.2f m)" % gone)
	t._check(w.global_basis.z.x < -0.9, "and they turn to whoever struck them")
	for i in 60:
		w._physics_process(1.0 / 60.0)
	t._check(w.fleeing() and w.global_basis.z.dot(w.heading3()) > 0.95, "then they run, facing the way they go")
	w.free()
	brawler.free()
