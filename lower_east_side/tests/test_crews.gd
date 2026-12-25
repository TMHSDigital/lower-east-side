extends RefCounted
## Task 19: the rival crew. One original crew in M1 with its name, colour, look, home
## zone and weapon mix; it turns on you at rep level 2 or once provoked (rep 1 is not
## enough, provoked at rep 0 is); provoking is for good and saves; about 70% of its
## guys carry a melee weapon or fists and 30% a handgun; a corner guy wears the crew's
## colours, and hurting one provokes the crew.

const GROUP := "crews"
const CrewCatalog := preload("res://scripts/catalog/crews.gd")
const CrewMember := preload("res://scripts/npc/crew_member.gd")
const Damage := preload("res://scripts/combat/damage.gd")
const WeaponCatalog := preload("res://scripts/catalog/weapons.gd")

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := {"crews": gs.crews.duplicate(true), "rep": gs.rep}

	t._check(CrewCatalog.ALL.size() == 1, "Milestone 1 has one crew")
	var c: Dictionary = CrewCatalog.ALL[0]
	for key in ["id", "name", "color", "hostile_rep", "home_zone", "loadout"]:
		t._check(c.has(key), "the crew has a %s" % key)
	t._check(CrewCatalog.TURF_REV == CrewCatalog.ALL.map(func(q): return int(q.get("rev", -1))).max() and CrewCatalog.ALL.all(func(q): return q.has("rev")),
		"every crew has a rev, and TURF_REV is the highest: older saves would never give a newer crew its turf")
	t._check(c.hostile_rep == 2 and c.color is Color, "it turns hostile at rep 2 and has a colour")
	t._check(is_equal_approx(c.loadout.melee, 0.7) and is_equal_approx(c.loadout.handgun, 0.3), "its mix is 70% melee, 30% handgun")
	t._check(c.melee.all(func(id): return not WeaponCatalog.by_id(id).is_empty()), "its melee weapons are in the weapon catalog")
	t._check(CrewCatalog.by_id(c.id) == c and CrewCatalog.by_id("nobody").is_empty(), "crews are found by id")

	var id: String = c.id
	gs.crews = {}
	var Rep = gs.RepCatalog
	gs.rep = Rep.LEVELS[1]
	t._check(not CrewCatalog.is_hostile(id), "rep level 1: not hostile")
	gs.rep = Rep.LEVELS[2]
	t._check(CrewCatalog.is_hostile(id), "rep level 2: hostile")
	gs.rep = 0
	t._check(not CrewCatalog.is_hostile(id) and not CrewCatalog.provoked(id), "rep 0, unprovoked: not hostile")
	CrewCatalog.provoke(id)
	t._check(CrewCatalog.is_hostile(id) and gs.crews.get(id) == {"hostile": true}, "provoked at rep 0: hostile, and kept in GameState.crews")
	var b = load("res://scripts/game_state.gd").new()
	b.load_save(JSON.parse_string(JSON.stringify(gs.to_save())))
	t._check(b.crews == {id: {"hostile": true}}, "the provocation saves and loads")
	b.free()
	t._check(not CrewCatalog.is_hostile("nobody"), "an unknown crew is never hostile")
	CrewCatalog.provoke("nobody")
	t._check(not gs.crews.has("nobody"), "provoking an unknown crew records nothing")

	var guns := 0
	var melee := {}
	for i in 100:
		var l := CrewCatalog.loadout_for(id, (i + 0.5) / 100.0, fmod(i * 0.37, 1.0))
		if l.gun == "handgun":
			guns += 1
		melee[l.melee] = true
	t._check(guns == 30, "30 of 100 evenly spread rolls give a handgun (%d)" % guns)
	t._check(melee.has("") and melee.has("bat") and melee.has("knuckles"), "the melee mix has fists, knuckles and bats (%s)" % [melee.keys()])

	# A corner guy: the crew's colours, its crew set, and hurting him provokes the crew.
	gs.crews = {}
	var player := Node3D.new()
	player.add_to_group("player")
	t.root.add_child(player)
	var g := CrewMember.new()
	g.setup(id, "z01", {"melee": "bat", "gun": ""})
	t.root.add_child(g)
	g.set_physics_process(false)
	g.target = player
	t._check(g.crew == id and g.zone_id == "z01" and g.figure in load("res://scripts/crowd.gd").CREW and g.is_in_group("crew_members"), "a corner guy is one of the crew's people, in its colours")
	t._check(not g.hostile_to_player and g.holding(), "he starts on his corner, not hostile")
	g.health.take(5.0, Damage.MELEE, player)
	t._check(CrewCatalog.provoked(id) and g.hostile_to_player, "hurting him provokes him and the crew")
	g.walk_off()
	t._check(not g.holding() and not g.hostile_to_player, "walking off, he no longer holds the corner")
	g.free()
	player.free()

	gs.crews = saved.crews
	gs.rep = saved.rep
	t._finished.append(GROUP)
