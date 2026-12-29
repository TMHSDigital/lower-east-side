extends RefCounted
## Quitting and continuing changes nothing (#133): health, a crew's push under way and what the block
## has thanked for today are in the save. Saves from before have none of it, and bad values do no harm.

const GROUP := "quit_and_continue"
const Pushes := preload("res://scripts/world/pushes.gd")
const Turf := preload("res://scripts/world/turf.gd")
const Zones := preload("res://scripts/world/zones.gd")
const RoadGrid := preload("res://scripts/road_grid.gd")
const Hydrants := preload("res://scripts/world/hydrants.gd")
const Damage := preload("res://scripts/combat/damage.gd")
const DAY := 480.0

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var keep: Dictionary = gs.to_save().duplicate(true)
	await _health(t, gs)
	_push(t, gs)
	_thanks(t, gs)
	_odd(t)
	gs.load_save(JSON.parse_string(JSON.stringify(keep)))
	gs.queued_toast = ""
	t._finished.append(GROUP)

static func _again(gs: Node, change := {}) -> void:
	var d: Dictionary = JSON.parse_string(JSON.stringify(gs.to_save()))
	d.merge(change, true)
	gs.load_save(d)

static func _health(t: SceneTree, gs: Node) -> void:
	var p: CharacterBody3D = load("res://scripts/player.gd").new()
	t.root.add_child(p)
	await t.process_frame
	p.set_physics_process(false)
	p.set_process(false)
	for down in [[20.0, Damage.MELEE, 20.0, "a save at 20 health"], [0.0, Damage.MELEE, 50.0, "one while knocked out, as they would get up"], [0.0, Damage.GUN, 100.0, "and one while lying dead, as they wake"]]:
		p.health.revive(1.0)
		p.health.rising = 0.0
		if down[0] > 0.0:
			p.health.hp = down[0]
		else:
			p.health.set_block_signals(true)  # only the blow, not what it costs
			p.health.take(1000.0, down[1], null)
			p.health.set_block_signals(false)
		gs.hp = p.save_health()
		p.health.revive(1.0)
		_again(gs)
		t._check(is_equal_approx(p.health.hp, down[2]) and not p.health.is_down(), "%s loads with %d (%.0f)" % [down[3], down[2], p.health.hp])
	var old: Dictionary = gs.to_save().duplicate(true)
	old.erase("hp")
	p.health.hp = 30.0
	gs.load_save(old)
	t._check(p.health.hp == 100.0, "a save from before health was in it loads with all of it")
	p.queue_free()
	await t.process_frame

static func _push(t: SceneTree, gs: Node) -> void:
	gs.turf = {}
	gs.on_title = false
	var g := RoadGrid.new()
	for k in 6:
		g.segs.append([Vector2(k * 100.0, -50.0), Vector2(k * 100.0, 550.0), 6.0])
		g.segs.append([Vector2(-50.0, k * 100.0), Vector2(550.0, k * 100.0), 6.0])
	g.build()
	var z := Zones.new()
	z.build(g, Rect2(0, 0, 500, 500))
	var turf := Turf.new()
	t.root.add_child(turf)
	turf.setup(z, Vector2(50, 50))
	var zone := ""
	var far := ""
	for q in z.zones:
		if turf.owner_of(q.id) == "" and turf.crew_next_to(q.id) != "":
			zone = q.id
		elif turf.owner_of(q.id) == "":
			far = q.id
	turf.add_control(zone, 100.0, &"job")
	turf.add_control(far, 100.0, &"job")
	var crew: String = turf.crew_next_to(zone)
	var a := _pushes(t, turf)
	a.start_push(zone)
	a.active.standing = 4
	for i in 30:
		a.advance(1.0)
	gs.push = a.to_save()
	a.free()
	_again(gs)
	t._check(turf.control(zone) == 70.0, "the turf comes back with the control it had (%.0f)" % turf.control(zone))
	var said := []
	var hear := func(s): said.append(s)
	gs.toast.connect(hear)
	var b := _pushes(t, turf)
	t._check(not b.active.is_empty() and b.active.get("zone") == zone and b.active.get("crew") == crew and is_equal_approx(b.time_left(), 60.0) and int(b.active.get("standing", 0)) == 4,
		"a push saved after 30 s goes on where it was (%s)" % [b.active])
	t._check(b.marker != null and said.size() == 1 and "still on" in said[0], "there is an arrow to it, and the player is told (%s)" % [said])
	t._check(gs.push == {}, "it is taken up once")
	b.advance(1.0)
	t._check(turf.control(zone) == 69.0, "and it goes on costing control")
	b.spawn_members()
	b.members[0].health.take(1000.0, Damage.MELEE, null)
	t._check(int(b.to_save().standing) == 3, "who has been put down stays down in the save")
	b.cancel()
	t._check(b.to_save() == {}, "with no push on, none is saved")
	b.free()
	var ok := {"zone": zone, "crew": crew, "left": 50.0, "standing": 3}
	for odd in [{"zone": "nowhere"}, {"zone": far}, {"crew": "nobody"}]:
		gs.push = gs.saved_push(ok.merged(odd, true))
		var c := _pushes(t, turf)
		t._check(c.active.is_empty() and gs.push == {}, "a push that can't be is dropped (%s)" % [odd])
		c.free()
	gs.push = gs.saved_push(ok.merged({"left": 1e9, "standing": 500}, true))
	var e := _pushes(t, turf)
	t._check(e.time_left() == Pushes.PUSH_SECS and int(e.active.standing) == Pushes.MAX_MEMBERS, "one that is too long or too big is cut to size")
	e.cancel()
	e.free()
	gs.on_title = true
	gs.queued_toast = "First."
	gs.push = ok
	said.clear()
	var f := _pushes(t, turf)
	t._check(said.is_empty() and gs.queued_toast.begins_with("First.\n") and "still on" in gs.queued_toast, "behind the title the word waits until play begins")
	f.cancel()
	f.free()
	gs.on_title = false
	gs.toast.disconnect(hear)
	turf.free()

static func _pushes(t: SceneTree, turf: Node) -> Node:
	var p := Pushes.new()
	p.set_process(false)
	t.root.add_child(p)
	p.start(turf, null, [{"name": "Test Street", "p": Vector2(250, 250)}])
	return p

static func _thanks(t: SceneTree, gs: Node) -> void:
	gs.thanked = {}
	gs.elapsed = DAY * 3.0 + 120.0
	gs.rep = 50
	var worth: int = gs.RepCatalog.GAINS[&"hydrant"]
	for i in 3:
		var h := Hydrants.new()
		h._thank(&"hydrant")
		h.free()
		_again(gs)
	t._check(gs.rep == 50 + worth, "an opened hydrant pays once a day, however often the run is loaded (%d)" % (gs.rep - 50))
	var h2 := Hydrants.new()
	h2._thank(&"spray_cap")
	t._check(gs.rep == 50 + worth + int(gs.RepCatalog.GAINS[&"spray_cap"]), "a spray cap is thanked for besides")
	gs.elapsed += DAY
	var now: int = gs.rep
	h2._thank(&"hydrant")
	t._check(gs.rep == now + worth, "and the next day pays again")
	h2.free()

## Whatever is in the file, it loads.
static func _odd(t: SceneTree) -> void:
	var gs2 = load("res://scripts/game_state.gd").new()
	for hp in ["much", null, -5, 0, {}, INF, NAN]:
		gs2.load_save({"hp": hp})
		t._check(gs2.hp == 100.0, "health %s in a save counts as full" % [hp])
	gs2.load_save({"hp": 900})
	t._check(gs2.hp == 100.0, "and never as more than that")
	for push in ["on", [], {"zone": 3}, {"zone": "z01", "crew": "vesper"}, {"zone": "z01", "crew": "vesper", "left": "soon", "standing": 2}, {"zone": "z01", "crew": "vesper", "left": 20, "standing": 0}, {"zone": "z01", "crew": "vesper", "left": -2, "standing": 2}]:
		gs2.load_save({"push": push})
		t._check(gs2.push == {}, "a push of %s in a save is none" % [push])
	for thanks in ["lots", {}, {"day": -1, "for": []}, {"day": "one"}, {"day": INF}]:
		gs2.load_save({"thanked": thanks})
		t._check(gs2.thanked == {}, "thanks of %s in a save are none" % [thanks])
	gs2.load_save({"thanked": {"day": 2, "for": "all"}})
	t._check(gs2.thanked == {"day": 2, "for": []}, "with a day and no list there is just the day")
	gs2.load_save({"cash": 5})
	t._check(gs2.hp == 100.0 and gs2.push == {} and gs2.thanked == {} and gs2.cash == 5, "a save from before has none of it, and loads")
	gs2.free()
