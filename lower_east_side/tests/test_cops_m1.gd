extends RefCounted
## Task 16: cops who fight back and the fifth heat level. Each heat event's effect;
## ordinary crimes stop under a Manhunt; cops carry a baton, and a handgun only in a
## Manhunt; they are hostile from Wanted up and not below; hitting one is a Manhunt at
## once, killing one the most heat there is; a knocked-out cop gets up and comes again
## while the heat is on (and walks off when it isn't); a cop on the ground can't
## arrest; the director's cop counts per level; the HUD names the new level.

const GROUP := "cops_m1"
const Cop := preload("res://scripts/cop.gd")
const CopDirector := preload("res://scripts/cop_director.gd")
const Fighter := preload("res://scripts/npc/fighter.gd")
const Melee := preload("res://scripts/combat/melee.gd")
const Damage := preload("res://scripts/combat/damage.gd")
const WeaponCatalog := preload("res://scripts/catalog/weapons.gd")
const StreetRules := preload("res://scripts/street_rules.gd")

const DT := 1.0 / 60.0

## A cop at `at`, made at the current heat, driven by hand (physics off).
static func _cop(t: SceneTree, at: Vector3, target: Node3D) -> Node3D:
	var c: Node3D = Cop.new()
	c.position = at
	t.root.add_child(c)
	c.set_physics_process(false)
	c.target = target
	return c

static func _run(c: Node3D, seconds: float) -> void:
	for i in int(ceil(seconds / DT)):
		if not is_instance_valid(c) or c.is_queued_for_deletion():
			return
		c.step(DT)

static func _event(gs: Node, from: float, event: StringName) -> float:
	gs.heat = from
	gs.add_heat_event(event)
	return gs.heat

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.heat, gs.heat_scale, gs._since_crime, gs.busts, gs.cash, gs._bust_grace, gs.weapons.duplicate(), gs.ammo.duplicate()]
	var S = Fighter.State

	# --- Heat levels and events. ---
	gs.heat_scale = 1.0
	t._check(gs.HEAT_LEVELS == [25.0, 50.0, 75.0, 100.0] and gs.HEAT_MAX == 150.0, "four level starts, heat up to 150")
	gs.heat = 100.0
	t._check(gs.heat_level() == 4, "heat 100 is level 4, the Manhunt")
	t._check(is_equal_approx(_event(gs, 0.0, &"assault_civilian"), 12.0), "assaulting a passer-by: +12")
	gs.heat_scale = 0.75
	t._check(is_equal_approx(_event(gs, 0.0, &"assault_civilian"), 9.0), "... a quarter less at night")
	t._check(is_equal_approx(_event(gs, 0.0, &"gunfire"), StreetRules.GUNFIRE_HEAT), "a gunshot: GUNFIRE_HEAT, the same at night")
	gs.heat_scale = 1.0
	var a := _event(gs, 0.0, &"assault_cop")
	t._check(gs.heat_level() == 4, "hitting a cop from Calm is a Manhunt at once (heat %.1f)" % a)
	t._check(is_equal_approx(_event(gs, 0.0, &"kill"), 40.0), "a killing: +40")
	t._check(is_equal_approx(_event(gs, 0.0, &"kill_cop"), 150.0), "killing a cop: level 4 and +50 (the top)")
	t._check(is_equal_approx(_event(gs, 0.0, &"car_theft"), 18.0), "stealing a car: +18")
	t._check(is_equal_approx(_event(gs, 0.0, &"carjack"), 30.0), "a carjacking: +30")
	t._check(is_equal_approx(_event(gs, 95.0, &"carjack"), gs.HUNTED_CEILING) and gs.heat_level() == 3,
		"ordinary crimes never make a Manhunt (%.1f)" % gs.heat)
	t._check(is_equal_approx(_event(gs, 90.0, &"gunfire"), 118.0) and gs.heat_level() == 4, "gunfire can (%.1f)" % gs.heat)
	gs.heat = 120.0
	gs.add_heat(10.0)
	t._check(is_equal_approx(gs.heat, 130.0), "in a Manhunt, any crime keeps it going (%.1f)" % gs.heat)
	for e in StreetRules.HEAT_EVENTS:
		t._check(StreetRules.HEAT_EVENTS[e].has("heat"), "heat event %s says how much" % e)

	# --- Loadouts and counts by level; the baton is the police's. ---
	for lvl in 4:
		t._check(Cop.loadout_for(lvl) == {"melee": "baton", "gun": ""}, "level %d: a baton, no gun" % lvl)
	t._check(Cop.loadout_for(4) == {"melee": "baton", "gun": "handgun"}, "Manhunt: a handgun too")
	t._check(not WeaponCatalog.buyable("baton") and WeaponCatalog.buyable("bat") and WeaponCatalog.by_id("baton").kind == "melee",
		"the baton is melee and never for sale")
	var counts := []
	for lvl in 5:
		counts.append(CopDirector.cops_wanted(lvl))
	t._check(counts == [0, 0, 2, 4, 5], "cops on foot per level: %s" % [counts])

	var ground := StaticBody3D.new()
	var gcs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 400)
	gcs.shape = box
	ground.add_child(gcs)
	t.root.add_child(ground)
	ground.global_position = Vector3(0, -0.5, 800)
	var p := Node3D.new()  # a stand-in player
	p.add_to_group("player")
	t.root.add_child(p)
	p.global_position = Vector3(0, 0, 812)

	# Spawned in a Manhunt they carry handguns; spawned while Wanted, batons only.
	gs.heat = 110.0
	var armed := _cop(t, Vector3(0, 0, 800), p)
	t._check(armed.loadout.gun == "handgun" and armed.hostile_to_player and armed.state == S.FIGHT,
		"a cop sent in a Manhunt has a handgun and comes for you")
	gs.heat = 60.0
	var beat := _cop(t, Vector3(6, 0, 800), p)
	t._check(beat.loadout == {"melee": "baton", "gun": ""} and beat.hostile_to_player, "a cop sent while Wanted has a baton only")
	gs.heat = 110.0
	beat.think()
	t._check(beat.loadout.gun == "handgun", "a Manhunt puts a handgun in a cop's hand")
	gs.heat = 60.0
	beat.think()
	t._check(beat.loadout.gun == "", "and the end of it holsters it")
	gs.heat = 30.0
	beat.think()
	t._check(not beat.hostile_to_player and beat.state == S.IDLE, "below Wanted a cop stands down (%s)" % beat.state_name())
	armed.free()

	# --- Hit a cop: a Manhunt at once, and it fights. ---
	gs.heat = 0.0
	var calm := _cop(t, Vector3(-6, 0, 800), p)
	t._check(not calm.hostile_to_player and calm.state == S.IDLE, "a cop while Calm leaves you be")
	Melee.strike(calm, WeaponCatalog.by_id("bat"), 0, p)
	t._check(gs.heat_level() == 4, "one bat hit on a cop is a Manhunt at once (heat %.1f)" % gs.heat)
	t._check(calm.hostile_to_player and calm.state == S.FIGHT, "and the cop fights back (%s)" % calm.state_name())
	t._check(beat.state == S.FIGHT, "with the cops nearby (%s)" % beat.state_name())
	calm.free()
	beat.free()

	# --- A knocked-out cop gets up and comes again while the heat is on. ---
	gs.heat = 60.0
	var ko := _cop(t, Vector3(0, 0, 800), p)
	ko.health.take(500.0, Damage.MELEE, p)
	t._check(ko.state == S.DOWN and gs.heat_level() == 4, "knocking out a cop: down, and a Manhunt (heat %.1f)" % gs.heat)
	# A cop on the ground can't arrest you, even at arm's length.
	p.global_position = ko.global_position + Vector3(1.0, 0, 0)
	_run(ko, 1.5)
	t._check(ko.catch_progress() == 0.0 and gs.busts == saved[3], "a cop on the ground makes no arrest")
	p.global_position = Vector3(0, 0, 812)  # out of reach, so getting up isn't an arrest
	_run(ko, Fighter.KO_GET_UP)
	t._check(ko.state == S.FIGHT and not ko._leaving and ko.hostile_to_player and not ko.health.is_down(),
		"up after 15 s and back on the chase (%s)" % ko.state_name())
	ko.free()
	var quiet := _cop(t, Vector3(0, 0, 800), p)
	quiet.health.take(500.0, Damage.MELEE, null)  # put down by someone else
	gs.heat = 10.0
	_run(quiet, Fighter.KO_GET_UP + 0.1)
	if is_instance_valid(quiet):
		t._check(quiet.state == S.FLEE and quiet._leaving, "with the heat gone, it gets up and walks off (%s)" % quiet.state_name())
		quiet.free()

	await _too_many(t, gs)

	# --- Killing a cop is the most heat there is; killing anyone else is a lot. ---
	gs.heat = 60.0
	var shot := _cop(t, Vector3(0, 0, 800), p)
	shot.health.take(500.0, Damage.GUN, p)
	t._check(shot.health.outcome() == &"killed" and gs.heat == gs.HEAT_MAX, "a cop shot dead: heat at the top (%.1f)" % gs.heat)
	shot.free()
	gs.heat = 0.0
	var rival: Node3D = Fighter.new()
	rival.position = Vector3(10, 0, 800)
	t.root.add_child(rival)
	rival.set_physics_process(false)
	rival.health.take(500.0, Damage.GUN, p)
	t._check(is_equal_approx(gs.heat, 40.0), "a rival shot dead by you: the kill heat (%.1f)" % gs.heat)
	rival.free()
	var ko_rival: Node3D = Fighter.new()
	t.root.add_child(ko_rival)
	ko_rival.set_physics_process(false)
	gs.heat = 0.0
	ko_rival.health.take(500.0, Damage.MELEE, p)
	t._check(gs.heat == 0.0, "knocking a rival out adds no kill heat")
	ko_rival.free()

	# --- A fighter that isn't hostile casts no sight ray (and so sees nothing). ---
	var idle: Node3D = Fighter.new()
	idle.position = p.global_position + Vector3(0, 0, -5)
	t.root.add_child(idle)
	idle.set_physics_process(false)
	idle.target = p
	idle.think()
	t._check(not idle._sees, "a fighter that isn't hostile doesn't look for you")
	idle.free()

	# --- The HUD names the new level and marks where it starts. ---
	var H = load("res://scripts/hud.gd")
	t._check(H.HEAT_NAMES.size() == 5 and H.HEAT_COLORS.size() == 5 and H.heat_text(4, false) == "Manhunt: armed police",
		"the HUD has a name and a colour for the Manhunt")
	gs.heat = 120.0
	var hud: CanvasLayer = H.new()
	t.root.add_child(hud)
	t._check(hud.heat_bar.max_value == 150.0 and hud.heat_bar.get_child_count() >= 4, "the heat bar runs to 150 with a mark at each level")
	hud._on_heat(120.0)
	t._check(hud._heat_fill.bg_color == H.HEAT_COLORS[4] and hud.heat_label.text.begins_with("Manhunt"), "a Manhunt shows in its own colour")
	hud.free()

	p.free()
	ground.free()
	gs.heat = saved[0]
	gs.heat_scale = saved[1]
	gs._since_crime = saved[2]
	gs.busts = saved[3]
	gs.cash = saved[4]
	gs._bust_grace = saved[5]
	gs.weapons = saved[6]
	gs.ammo = saved[7]
	t._finished.append(GROUP)

## The heat falls and there are cops too many: none vanishes where the player can see it. It walks
## off, arrests nobody, and is gone once out of sight; hit it on the way and it is a Manhunt.
static func _too_many(t: SceneTree, gs: Node) -> void:
	var p := CharacterBody3D.new()
	p.add_to_group("player")
	t.root.add_child(p)
	var S = Fighter.State
	var director: Node = CopDirector.new()
	t.root.add_child(director)
	director.set_physics_process(false)
	director.player = p
	gs.heat = 60.0
	p.global_position = Vector3(0, 0, 812)
	var near := _cop(t, Vector3(0, 0, 810.6), p)
	var hidden := _cop(t, Vector3(30, 0, 812), p)
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1, 6, 20)
	shape.shape = box
	wall.add_child(shape)
	t.root.add_child(wall)
	wall.global_position = Vector3(15, 3, 812)
	await t.physics_frame
	await t.physics_frame
	gs.heat = 0.0
	director._process_cops()
	t._check(not near.is_queued_for_deletion() and near.dismissed, "calm again: a cop beside you doesn't vanish")
	t._check(hidden.is_queued_for_deletion(), "one behind a wall is gone at once")
	var from: float = near.global_position.distance_to(p.global_position)
	_run(near, 3.0)
	var off: float = near.global_position.distance_to(p.global_position)
	t._check(off > from + 2.0 and near.state == S.FLEE and not near.hostile_to_player, "it walks off (%.1f m, then %.1f m)" % [from, off])
	gs.heat = 60.0
	director._process_cops()
	near.think()
	t._check(not near.dismissed and near.state == S.FIGHT, "wanted again before it has gone, it comes back (%s)" % near.state_name())
	var busts: int = gs.busts
	near.dismiss()
	near.global_position = p.global_position + Vector3(0, 0, -1.0)
	for i in int(Cop.CATCH_TIME * 1.5 / DT):  # held at arm's length: it would have arrested you
		near.global_position = p.global_position + Vector3(0, 0, -1.0)
		near.step(DT)
	t._check(gs.busts == busts and near.catch_progress() == 0.0, "one on its way off arrests nobody")
	gs.heat = 0.0
	Melee.strike(near, WeaponCatalog.by_id("bat"), 0, p)
	near.think()
	t._check(gs.heat_level() == 4 and near.state == S.FIGHT and near.hostile_to_player, "hit on its way off, it is a Manhunt and fights (%s)" % near.state_name())
	# Five of them turning up is one piece of news, until the next time.
	var city := Node3D.new()
	t.root.add_child(city)
	director.city = city
	var said: Array[String] = []
	var hear := func(s): said.append(s)
	gs.toast.connect(hear)
	for i in 5:
		director._spawn_cop(Vector2(60 + i * 3, 812), Vector2(0, 812), "Police on the block.")
	t._check(said == ["Police on the block."], "said once for all of them (%s)" % [said])
	gs.heat = 0.0
	director._process_cops()
	director._spawn_cop(Vector2(90, 812), Vector2(0, 812), "Police on the block.")
	t._check(said.count("Police on the block.") == 2, "and again when they come the next time")
	gs.toast.disconnect(hear)
	city.free()
	for n in [near, director, wall, p]:
		n.free()
