extends RefCounted
## Without usable baked zones (data/zones.json) the turf zones are cut from the map, and
## the ids in a save could mean other ground. Such a run must not be saved, the save there
## must stay byte for byte as it is, whatever the player does, and they are told why.
## Also: the ground past the zones (off the map, in the river) belongs to no zone, and turf
## takes that in its stride.

const GROUP := "zones_guard"
const DIR := "user://_test_zones_guard"
const SaveGame := preload("res://scripts/save_game.gd")
const WorldData := preload("res://scripts/world/world_data.gd")
const Strings := preload("res://scripts/ui/strings.gd")

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var kept := [SaveGame.path, WorldData.zones_path, gs.to_save(), gs.queued_toast, gs.start_mode, gs.on_title]
	DirAccess.make_dir_recursive_absolute(DIR)
	SaveGame.path = DIR + "/save.json"
	gs.on_title = false
	_put(DIR + "/bad_zones.json", "{\"cell\": 5.0, \"zones\": [")
	for save in ["res://tests/fixtures/save_v2_m1.json", "v3"]:
		for zones in [DIR + "/bad_zones.json", DIR + "/no_such_file.json"]:
			_guarded(t, gs, save, zones)
	_title(t)
	SaveGame.locked = false
	WorldData.zones_path = kept[1]
	WorldData.forget()
	_past_the_zones(t, gs)
	for f in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + f)
	DirAccess.remove_absolute(DIR)
	SaveGame.path = kept[0]
	gs.load_save(kept[2])
	gs.queued_toast = kept[3]
	gs.start_mode = kept[4]
	gs.on_title = kept[5]
	t._finished.append(GROUP)

static func _put(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()

static func _files() -> Dictionary:
	var out := {}
	for f in DirAccess.get_files_at(DIR):
		out[f] = FileAccess.get_file_as_bytes(DIR + "/" + f)
	return out

static func _guarded(t: SceneTree, gs: Node, save: String, zones: String) -> void:
	var what := "%s with %s" % ["an M1 save" if save != "v3" else "a save", zones.get_file()]
	SaveGame.locked = false
	for f in ["save.json", "save.json.new", "save_backup.json", "save_v2_backup.json"]:
		if FileAccess.file_exists(DIR + "/" + f):
			DirAccess.remove_absolute(DIR + "/" + f)
	if save == "v3":
		t._check(SaveGame.write({"cash": 77, "seed": 5, "elapsed": 10.0}), "a save to look after")
	else:
		_put(SaveGame.path, FileAccess.get_file_as_string(save))
	_put(SaveGame.path + ".new", "{\"version\": 3, \"cash\": 78, \"seed\": 5, \"elapsed\": 20.0}")
	var before := _files()
	WorldData.zones_path = zones
	WorldData.forget()
	var main: Node = load("res://scripts/main.gd").new()
	main._saving = true
	main._load_zones()
	t._check(SaveGame.locked and main._zones.zones.is_empty(), "%s: saves are locked" % what)
	t._check(SaveGame.read().is_empty() and SaveGame.status() == &"none" and _files() == before, "%s: the save isn't opened or converted" % what)
	main._placed = {"bodega": null}
	t._check(not main.save_run() and not SaveGame.write({"cash": 1}), "%s: the run isn't saved, and leaving says so" % what)
	main._start_run()
	t._check(not main._has_save, "%s: a new run starts" % what)
	gs.new_run(false)
	t._check(gs.begin_run(gs.look), "%s: and can be started over" % what)
	SaveGame.erase()
	t._check(_files() == before, "%s: every file is as it was" % what)
	# A later start with the zones back in order finds the save again.
	WorldData.zones_path = "res://data/zones.json"
	WorldData.forget()
	main._load_zones()
	t._check(not SaveGame.locked and SaveGame.status() == &"ok" and main._zones.zones.size() == WorldData.zones_data().zones.size(), "%s: with the zones back, so is the save" % what)
	# A run that never saves (the autotest) has nothing to lock.
	WorldData.zones_path = zones
	WorldData.forget()
	main._saving = false
	main._load_zones()
	t._check(not SaveGame.locked, "%s: a test run locks nothing" % what)
	main.free()

static func _title(t: SceneTree) -> void:
	SaveGame.locked = true
	var title: CanvasLayer = load("res://scripts/ui/title_screen.gd").new()
	title.build()
	title.set_save(false)
	title.set_notice(Strings.t("no_zones"))
	title.set_ready(true)
	t._check(title.summary_label.get_parent().visible and title.summary_label.text == Strings.t("no_zones") and "can't be saved" in title.summary_label.text,
		"the title says why the run can't be saved")
	var chosen := []
	title.new_empire_chosen.connect(func(had): chosen.append(had))
	title.choose_new_empire()
	t._check(chosen == [false] and not title.confirm.visible and not title.continue_button.visible, "New Empire starts at once; there is nothing to set aside")
	title.free()

static func _past_the_zones(t: SceneTree, gs: Node) -> void:
	var zones = load("res://scripts/world/zones.gd").new()
	zones.load_baked(WorldData.zones_data())
	var turf: Node = load("res://scripts/world/turf.gd").new()
	gs.turf = {}
	turf.setup(zones, Vector2.ZERO)
	var held: int = gs.turf.size()
	var bad := []
	for p in [Vector2(-700, -300), Vector2(900, 1100), Vector2(-1300, 950), Vector2(300, 1300)]:
		var z: String = turf.zone_at(p)
		turf.add_control(z, 60.0, &"test")
		turf.credit(z, &"job")
		if z != "" or turf.owner_of(z) != "" or turf.crew_held(z) or turf.control(z) != 0.0:
			bad.append(p)
	t._check(bad.is_empty() and gs.turf.size() == held, "ground off the map is nobody's, and work there takes nothing (%s)" % [bad])
	turf.free()
