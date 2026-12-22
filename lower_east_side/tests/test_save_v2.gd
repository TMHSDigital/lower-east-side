extends RefCounted
## The empire game's saved fields (new in save version 2): a version 1 file reads as a new
## run, is kept as a backup and raises the notice once; the fields round-trip; bad types in
## any of them load as defaults. test_save_v3.gd has the current version and the conversion.

const GROUP := "save_v2"

static func run(t: SceneTree) -> void:
	var SaveGame = load("res://scripts/save_game.gd")
	var gs: Node = t.root.get_node("GameState")
	var real_path: String = SaveGame.path
	var dir := "user://_test_save_v2"
	DirAccess.make_dir_recursive_absolute(dir)
	SaveGame.path = dir + "/save.json"
	var backup: String = dir + "/save_v1_backup.json"
	SaveGame.erase()
	if FileAccess.file_exists(backup):
		DirAccess.remove_absolute(backup)
	t._check(SaveGame.VERSION == 3, "the save format is version 3")

	# A version 1 file: reads as a new run, kept as a backup, noticed once.
	var f := FileAccess.open(SaveGame.path, FileAccess.WRITE)
	f.store_string('{"version": 1, "cash": 500}')
	f.close()
	var notices: Array[String] = []
	var catch := func(text: String) -> void: notices.append(text)
	gs.toast.connect(catch)
	gs.queued_toast = ""
	t._check(SaveGame.read().is_empty(), "a version 1 save reads as a new run")
	t._check(FileAccess.file_exists(backup) and not FileAccess.file_exists(SaveGame.path), "the old save is kept as save_v1_backup.json")
	t._check(FileAccess.get_file_as_string(backup).contains('"cash": 500'), "the backup holds the old run")
	t._check(notices.size() == 1 and notices[0].begins_with("Your old run was saved by an earlier version"), "the old-save notice is raised")
	t._check(gs.queued_toast == notices[0], "the notice is held for the HUD, which doesn't exist yet when the save is read")
	t._check(SaveGame.read().is_empty() and notices.size() == 1, "the notice shows only once")
	gs.toast.disconnect(catch)
	gs.queued_toast = ""

	# A round trip keeps every field.
	var a := _state()
	a.stash = 700
	a.rep = 2
	a.crews = {"rivals": {"hostile": true}}
	a.turf = {"zone_1": {"owner": "player", "control": 62.5, "biz": ["bodega"]}}
	a.weapons = ["bat", "pistol"]
	a.ammo = {"pistol": 12}
	a.jobs_done = ["first_job"]
	a.contacts_met = ["fixer"]
	a.pos = [10.0, 0.3, -20.0]
	a.business_levels = {"bodega": 2}
	t._check(SaveGame.write(a.to_save()), "a run is written")
	var back: Dictionary = SaveGame.read()
	t._check(not back.is_empty() and gs.queued_toast == "", "a current save reads back without a notice")
	var b := _state()
	b.load_save(JSON.parse_string(JSON.stringify(back)))
	t._check(b.stash == 700 and b.rep == 2, "stash and rep come back")
	t._check(b.crews == {"rivals": {"hostile": true}}, "crew standings come back")
	t._check(b.turf == {"zone_1": {"owner": "player", "control": 62.5, "biz": ["bodega"]}}, "turf comes back")
	t._check(b.weapons == ["bat", "pistol"] and b.ammo == {"pistol": 12}, "weapons and ammo come back")
	t._check(b.jobs_done == ["first_job"] and b.contacts_met == ["fixer"], "jobs and contacts come back")
	t._check(b.pos == [10.0, 0.3, -20.0] and b.business_levels == {"bodega": 2}, "position and business levels come back")

	# Bad types load as defaults.
	b.load_save({"stash": "lots", "rep": "lots", "crews": [1], "turf": [1], "weapons": "bat", "ammo": 5,
		"jobs_done": {"a": 1}, "contacts_met": 3, "pos": "here", "business_levels": [1]})
	t._check(b.stash == 0 and b.rep == 0 and b.crews == {} and b.turf == {}, "bad stash, rep, crews and turf load as defaults")
	t._check(b.weapons == [] and b.ammo == {} and b.jobs_done == [] and b.contacts_met == [], "bad weapons, ammo, jobs and contacts load as defaults")
	t._check(b.pos == [] and b.business_levels == {}, "a bad position and business levels load as defaults")
	b.load_save({"pos": [1, 2], "crews": {"x": 4, "y": {"hostile": "yes"}}, "turf": {"z": {"owner": 3, "control": 900}},
		"ammo": {"pistol": -4, "x": "many"}, "weapons": ["bat", 5, "bat"]})
	t._check(b.pos == [] and b.crews == {"y": {"hostile": false}}, "a short position and a malformed crew are dropped")
	t._check(b.turf == {"z": {"owner": "", "control": 100.0, "biz": []}} and b.ammo == {"pistol": 0} and b.weapons == ["bat"],
		"turf is clamped, ammo never goes negative and weapons are strings")
	var fresh := _state()
	fresh.load_save({})
	t._check(fresh.rep == 0 and fresh.pos.is_empty() and fresh.turf.is_empty(), "an empty save has the empire defaults")

	for n in [a, b, fresh]:
		n.free()
	SaveGame.erase()
	if FileAccess.file_exists(backup):
		DirAccess.remove_absolute(backup)
	SaveGame.path = real_path
	t._finished.append(GROUP)

static func _state() -> Node:
	return load("res://scripts/game_state.gd").new()
