extends RefCounted
## tests/fixtures/save_v2_m1.json is a run saved by the M1 build (its continue check's
## save, with some values edited). Players have saves like it, so every later build must
## still load it. Loaded from a scratch copy: reading a save may move or rewrite the file.

const GROUP := "save_fixture_m1"
const FIXTURE := "res://tests/fixtures/save_v2_m1.json"
const SaveGame := preload("res://scripts/save_game.gd")

static func run(t: SceneTree) -> void:
	var real_path: String = SaveGame.path
	var dir := "user://_test_save_fixture_m1"
	DirAccess.make_dir_recursive_absolute(dir)
	SaveGame.path = dir + "/save.json"
	SaveGame.erase()
	t._check(DirAccess.copy_absolute(FIXTURE, SaveGame.path) == OK, "the M1 save is copied to a scratch file")
	var state: Node = t.root.get_node("GameState")
	var toast: String = state.queued_toast
	var data := SaveGame.read()
	state.queued_toast = toast  # the conversion's notice (test_save_v3.gd checks it)
	t._check(not data.is_empty(), "the M1 save reads")
	var gs: Node = load("res://scripts/game_state.gd").new()
	gs.load_save(data)
	t._check(gs.cash == 1234 and gs.stash == 5678 and gs.rep == 740, "its cash, stash and rep load ($%d, $%d, %d)" % [gs.cash, gs.stash, gs.rep])
	t._check(gs.owned.size() == 3 and gs.owned.has_all(["bodega", "laundromat", "pizzeria"]), "its three businesses are owned")
	# The M1 build saves no level for a business still at level 1.
	t._check(gs.business_levels == {"bodega": 3, "laundromat": 2}, "at levels 3, 2 and 1 (%s)" % [gs.business_levels])
	var registers: Array = ["bodega", "laundromat", "pizzeria"].map(func(id): return int(data.get("businesses", {}).get(id, {}).get("register", -1)))
	t._check(registers == [75, 210, 480], "with their registers (%s)" % [registers])
	t._check(gs.weapons == ["bat", "handgun"] and gs.ammo == {"handgun": 32}, "the bat and the handgun with 32 rounds load")
	t._check(gs.turf.get("z23") == {"owner": "player", "control": 100.0, "biz": []} and gs.protection == {"z23": 120}, "z23 is held, with $120 of protection waiting")
	t._check(gs.turf.get("z15") == {"owner": "vesper", "control": 30.0, "biz": []}, "z15 is still Vesper's, part taken")
	var held: Array = gs.turf.keys().filter(func(z): return gs.turf[z].owner == "player")
	held.sort()
	t._check(held == ["z01", "z07", "z23"], "two zones nobody held are the player's too (%s)" % [held])
	t._check(gs.crews == {"vesper": {"hostile": true}}, "Vesper is provoked")
	t._check(gs.tags.size() == 1, "one tag is up")
	t._check(gs.jobs_done == ["delivery", "steal_order"], "two jobs are done")
	t._check(gs.milestones == ["first_business", "established", "first_block"], "the three M1 milestones are reached (%s)" % [gs.milestones])
	t._check(gs.look == gs.Look.DEFAULT and not gs.look_offered, "the player has the default look, and the free visit still to come")
	gs.free()
	SaveGame.erase()
	DirAccess.remove_absolute(SaveGame.v2_backup_path())
	SaveGame.path = real_path
	t._finished.append(GROUP)
