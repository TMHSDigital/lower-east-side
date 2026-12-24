extends RefCounted
## Save format version 3: an M1 save (version 2) is converted when it is opened with
## nothing lost, the old file is kept beside it, and whatever goes wrong halfway the run
## can still be opened. A save that can't be read is reported and never written over.
## Works on scratch copies of tests/fixtures/save_v2_m1.json.

const GROUP := "save_v3"
const FIXTURE := "res://tests/fixtures/save_v2_m1.json"
const DIR := "user://_test_save_v3"
const SaveGame := preload("res://scripts/save_game.gd")
const SaveMigrate := preload("res://scripts/save_migrate.gd")
const MapData := preload("res://scripts/map_data.gd")

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var real := [SaveGame.path, SaveGame.rename_fn, SaveGame.copy_fn, gs.queued_toast]
	DirAccess.make_dir_recursive_absolute(DIR)
	SaveGame.path = DIR + "/save.json"
	# A script error ends only the function it is in, and the checks after it are skipped
	# without a word: catch any.
	var catcher = load("res://scripts/debug/debug_tools.gd").ErrorCatcher.new()
	OS.add_logger(catcher)
	catcher.capture(true)
	_migrate(t)
	_opens(t, gs)
	_failing_steps(t, gs)
	_cut_off(t)
	_backups(t)
	_unreadable(t)
	_newest_wins(t)
	_write_fails(t, gs)
	_leftover(t)
	_newest_stays(t)
	_every_moment(t)
	_failed_move(t)
	_backup_keeps_all(t)
	_state(t)
	_wrong_types(t)
	_turf(t, gs)
	_position(t)
	_title(t)
	await _title_focus(t)
	catcher.capture(false)
	OS.remove_logger(catcher)
	t._check(catcher.caught().is_empty(), "no script errors on the way (%s)" % [catcher.caught().slice(0, 3)])
	_clean()
	DirAccess.remove_absolute(DIR)
	SaveGame.path = real[0]
	SaveGame.rename_fn = real[1]
	SaveGame.copy_fn = real[2]
	gs.queued_toast = real[3]
	t._finished.append(GROUP)

# ---------------------------------------------------------------- scratch files

static func _clean() -> void:
	SaveGame.erase()
	for f in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + f)

static func _v2_bytes() -> PackedByteArray:
	return FileAccess.get_file_as_bytes(FIXTURE)

static func _v2() -> Dictionary:
	return JSON.parse_string(_v2_bytes().get_string_from_utf8())

static func _put(path: String, bytes: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()

static func _put_text(path: String, text: String) -> void:
	_put(path, text.to_utf8_buffer())

static func _bytes(path: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()

static func _v2_backup() -> String:
	return DIR + "/save_v2_backup.json"

## A folder with only the M1 save in it.
static func _fresh_v2() -> void:
	_clean()
	_put(SaveGame.path, _v2_bytes())

## Every file in the scratch folder and what it holds, to see that nothing was written.
static func _folder() -> Dictionary:
	var out := {}
	for f in DirAccess.get_files_at(DIR):
		out[f] = _bytes(DIR + "/" + f)
	return out

static func _is_the_run(d: Dictionary) -> bool:
	return d.get("version") == 3 and SaveGame.num(d, "cash") == 1234 and SaveGame.num(d, "stash") == 5678 \
		and d.turf.z23.owner == "player" and SaveGame.num(d.protection, "z23") == 120

# ---------------------------------------------------------------- the conversion

static func _migrate(t: SceneTree) -> void:
	var fixture := _v2()
	var untouched := fixture.duplicate(true)
	var ids: Array = fixture.turf.keys()
	var v3 := SaveMigrate.v2_to_v3(fixture, ids)
	t._check(v3.cash == 1234 and v3.stash == 5678 and v3.rep == 740, "money and rep")
	t._check(v3.owned.size() == 3 and v3.business_levels == fixture.business_levels, "businesses and levels")
	t._check(v3.weapons == fixture.weapons and v3.ammo == fixture.ammo and v3.milestones == fixture.milestones, "weapons and milestones")
	t._check(v3.turf.z23.owner == "player" and v3.protection.z23 == 120, "a held zone and its money")
	t._check(v3.turf.z15.owner == "vesper" and v3.turf.z15.control == 30.0, "part-taken control")
	t._check(v3.job_runs == {"delivery": 1, "steal_order": 1}, "jobs done come back as repeats")
	t._check(v3.version == 3 and v3.turf_rev == 0 and v3.bills == {}, "version 3, with nothing owed and no later crew placed")
	# Everything else, field by field: only the version differs.
	for key in fixture:
		if key != "version":
			t._check(v3.get(key) == fixture[key], "%s is carried over as it was" % key)
	t._check(fixture == untouched, "the version 2 data itself isn't changed")
	# A held zone the map no longer has: its money goes to the stash.
	var gone := SaveMigrate.v2_to_v3(fixture, ids.filter(func(i): return i != "z23"))
	t._check(not gone.turf.has("z23") and gone.stash == 5678 + 120, "an unmatched zone's money goes to the stash")
	t._check(not gone.protection.has("z23") and gone.turf.size() == ids.size() - 1, "and is not counted twice; the other zones stay")
	t._check(SaveMigrate.v2_to_v3({}, ids).is_empty() and SaveMigrate.v2_to_v3({"version": 3.0}, ids).is_empty()
		and SaveMigrate.v2_to_v3({"version": "2"}, ids).is_empty(), "anything but version 2 can't be converted")
	t._check(SaveMigrate.v2_to_v3(fixture, []).is_empty(), "nor can a save when the map's zones are unknown: it would lose all its turf")
	var odd := SaveMigrate.v2_to_v3({"version": 2.0, "jobs_done": {"a": 1}, "turf": [1], "protection": {"x": "lots", "y": 5.0}, "stash": "many"}, ids)
	t._check(odd.job_runs == {} and odd.stash == 5, "wrong types don't stop it (%s)" % [odd])

static func _opens(t: SceneTree, gs: Node) -> void:
	_fresh_v2()
	gs.queued_toast = ""
	var before := _folder()
	t._check(SaveGame.status() == &"ok" and SaveGame.exists(), "an M1 save is there to continue")
	t._check(_folder() == before and gs.queued_toast == "", "asking doesn't convert or write anything")
	var d := SaveGame.read()
	t._check(_is_the_run(d), "it opens as version 3 with its money and turf")
	t._check(_bytes(_v2_backup()) == _v2_bytes(), "save_v2_backup.json is the old file byte for byte")
	t._check(_is_the_run(JSON.parse_string(FileAccess.get_file_as_string(SaveGame.path))), "the save itself is version 3 now")
	t._check(gs.queued_toast == SaveGame.GROWN_NOTICE and SaveGame.GROWN_NOTICE == "The neighbourhood got bigger while you were out. Your businesses pay less now, and they have bills.",
		"the notice waits for the HUD")
	t._check(_folder().size() == 2, "no working files are left (%s)" % [_folder().keys()])
	gs.queued_toast = ""
	t._check(_is_the_run(SaveGame.read()) and gs.queued_toast == SaveGame.GROWN_NOTICE, "opened again before a save, the notice is still waiting")
	gs.queued_toast = ""
	var run: Node = load("res://scripts/game_state.gd").new()
	run.load_save(SaveGame.read())
	gs.queued_toast = ""
	t._check(not run.to_save().has("notice"), "the run itself doesn't carry the notice")
	# main.gd adds it to every save until the notice has been up for its time.
	var main: Node = load("res://scripts/main.gd").new()
	main._notice_unseen = SaveGame.has_notice(SaveGame.read())
	gs.queued_toast = ""
	var early: Dictionary = run.to_save()
	main._mark_notice(early)
	SaveGame.write(early)
	SaveGame.read()
	t._check(gs.queued_toast == SaveGame.GROWN_NOTICE, "saved before it was seen, it comes again")
	gs.queued_toast = ""
	main._on_notice_seen()
	var late: Dictionary = run.to_save()
	main._mark_notice(late)
	SaveGame.write(late)
	t._check(_is_the_run(SaveGame.read()) and gs.queued_toast == "", "saved after, it doesn't")
	main.free()
	run.free()
	for odd in [5, null, ["grown"], "other"]:
		SaveGame.write({"cash": 1, "notice": odd})
		SaveGame.read()
		t._check(gs.queued_toast == "", "a notice of %s is nobody's" % [odd])

## Review Focus 1, by failing calls: each file step fails in turn.
static func _failing_steps(t: SceneTree, gs: Node) -> void:
	var real_rename: Callable = SaveGame.rename_fn
	var real_copy: Callable = SaveGame.copy_fn
	var fail := func(_a: String, _b: String) -> int: return ERR_CANT_OPEN
	var fails_onto := func(real: Callable, target: String) -> Callable:
		return func(a: String, b: String) -> int: return ERR_CANT_CREATE if b == target else real.call(a, b)
	# Says it worked, but only half the bytes arrive (a full disk).
	var half := func(a: String, b: String) -> int:
		var bytes := _bytes(a)
		_put(b, bytes.slice(0, bytes.size() / 2))
		return OK
	var cases := {
		"staging the backup": [real_rename, fail],
		"staging only half the backup": [real_rename, half],
		"moving and copying the backup into place": [fails_onto.call(real_rename, _v2_backup()), fails_onto.call(real_copy, _v2_backup())],
		"moving the new save into place": [fails_onto.call(real_rename, SaveGame.path), real_copy],
		"every step": [fail, fail],
	}
	for what in cases:
		_fresh_v2()
		gs.queued_toast = ""
		SaveGame.rename_fn = cases[what][0]
		SaveGame.copy_fn = cases[what][1]
		t._check(SaveGame.read().is_empty() and SaveGame.status() == &"unreadable" and not SaveGame.exists(), "%s fails: the save is reported" % what)
		t._check(_bytes(SaveGame.path) == _v2_bytes(), "%s fails: the save is still the old file" % what)
		t._check(not SaveGame.write({"cash": 1}) and _bytes(SaveGame.path) == _v2_bytes(), "%s fails: a new run isn't saved over it" % what)
		t._check(gs.queued_toast == "", "%s fails: no notice yet" % what)
		SaveGame.rename_fn = real_rename
		SaveGame.copy_fn = real_copy
		t._check(_is_the_run(SaveGame.read()) and SaveGame.status() == &"ok" and _bytes(_v2_backup()) == _v2_bytes(), "after %s failed, opening it again works" % what)
	# The backup's move fails but a copy works: carry on.
	_fresh_v2()
	SaveGame.rename_fn = fails_onto.call(real_rename, _v2_backup())
	t._check(_is_the_run(SaveGame.read()) and _bytes(_v2_backup()) == _v2_bytes(), "a backup that can't be moved into place is copied there")
	# Windows takes the old file away before the move, so the move can fail with it gone:
	# the finished new save, still in the temp file, is the run.
	_fresh_v2()
	SaveGame.rename_fn = func(a: String, b: String) -> int:
		if b != SaveGame.path:
			return real_rename.call(a, b)
		DirAccess.remove_absolute(b)
		return ERR_CANT_CREATE
	t._check(_is_the_run(SaveGame.read()), "a move that only removed the old file still opens the run")
	SaveGame.rename_fn = real_rename
	t._check(_is_the_run(SaveGame.read()) and SaveGame.status() == &"ok", "and so does the next launch")
	gs.queued_toast = ""

## Review Focus 1, by the files a game closed at each point leaves behind.
static func _cut_off(t: SceneTree) -> void:
	_fresh_v2()
	SaveGame.read()
	var v3 := _bytes(SaveGame.path)
	var v2 := _v2_bytes()
	var half2 := v2.slice(0, v2.size() / 2)
	var half3 := v3.slice(0, v3.size() / 2)
	var save := "save.json"
	var tmp := "save.json.tmp"
	var old := "save_v2_backup.json"
	var points := {
		"staging the backup": {save: v2, old + ".new": half2},
		"copying the backup into place": {save: v2, old: half2, old + ".new": v2},
		"after the backup": {save: v2, old: v2},
		"writing the new save": {save: v2, old: v2, tmp: half3},
		"before the new save is in place": {save: v2, old: v2, tmp: v3},
		"with the old save gone and the new one not yet in place": {old: v2, tmp: v3},
		"after the conversion": {save: v3, old: v2},
		"while M1 was saving": {tmp: v2},
		"while M1 was saving, then again after the backup": {tmp: v2, old: v2},
	}
	for what in points:
		_clean()
		for f in points[what]:
			_put(DIR + "/" + f, points[what][f])
		var before := _folder()
		t._check(SaveGame.status() == &"ok" and _folder() == before, "closed %s: there is a run to continue" % what)
		t._check(_is_the_run(SaveGame.read()), "closed %s: the run opens" % what)
		t._check(_bytes(SaveGame.path) == v3 and _bytes(_v2_backup()) == v2, "closed %s: it ends as the new save and the old file" % what)

static func _backups(t: SceneTree) -> void:
	# An M1 save the conversion can't take leaves a good backup alone.
	_clean()
	_put(_v2_backup(), _v2_bytes())
	for text in ['{"version": 2, "cash":', '{"version": 4, "cash": 5}', '{"version": 3, "cash": 5}', "[2]"]:
		_put_text(SaveGame.path, text)
		SaveGame.read()
		t._check(_bytes(_v2_backup()) == _v2_bytes(), "a good M1 backup isn't replaced by %s" % text)
	# Another M1 save gets a name of its own: the first backup is somebody's run too.
	var other := _v2()
	other.cash = 4321
	_put_text(SaveGame.path, JSON.stringify(other))
	var bytes := _bytes(SaveGame.path)
	t._check(SaveGame.num(SaveGame.read(), "cash") == 4321 and _bytes(_v2_backup()) == _v2_bytes()
		and _bytes(DIR + "/save_v2_backup_2.json") == bytes, "a second M1 save is backed up as save_v2_backup_2.json, beside the first")
	var before := _folder()
	for again in [bytes, _v2_bytes()]:
		_put(SaveGame.path, again)
		SaveGame.read()
	t._check(_folder().keys() == before.keys(), "opening either again keeps no further copy (%s)" % [_folder().keys()])
	other.cash = 99
	_put_text(SaveGame.path, JSON.stringify(other))
	SaveGame.read()
	t._check(FileAccess.file_exists(DIR + "/save_v2_backup_3.json") and _bytes(_v2_backup()) == _v2_bytes(), "a third one is number 3")

static func _unreadable(t: SceneTree) -> void:
	_clean()
	t._check(SaveGame.status() == &"none" and not SaveGame.exists() and SaveGame.read().is_empty() and SaveGame.status() == &"none", "no file is no save")
	for text in ["{\"version\": 2, \"cash\":", "", "[1, 2, 3]", "{}", '{"cash": 5}', '{"version": "3"}', '{"version": true}', '{"version": 4, "cash": 5}', '{"version": 2.5}']:
		_clean()
		_put_text(SaveGame.path, text)
		var before := _folder()
		t._check(SaveGame.status() == &"unreadable" and SaveGame.read().is_empty() and SaveGame.status() == &"unreadable" and not SaveGame.exists(), "a save holding '%s' is reported" % text)
		t._check(not SaveGame.write({"cash": 1}) and _folder() == before, "and left where it is: '%s'" % text)
	# New Empire: only then, and with the file kept.
	t._check(SaveGame.back_up() and SaveGame.status() == &"none" and FileAccess.get_file_as_string(SaveGame.backup_path()) == '{"version": 2.5}', "a new empire keeps the file as the backup first")
	t._check(SaveGame.write({"cash": 1}) and SaveGame.status() == &"ok", "and then the new run saves")
	# Version 1 is no run to continue, as before; asking about it changes nothing.
	_clean()
	_put_text(SaveGame.path, '{"version": 1, "cash": 5}')
	var v1 := _folder()
	t._check(SaveGame.status() == &"none" and not SaveGame.exists() and _folder() == v1, "asking about a version 1 save doesn't move it")
	SaveGame.read()
	t._check(FileAccess.file_exists(DIR + "/save_v1_backup.json") and SaveGame.status() == &"none", "opening it does")
	# The map's zones can't be read: an M1 save waits, a version 3 one is fine.
	var WorldData = load("res://scripts/world/world_data.gd")
	var zones: String = WorldData.zones_path
	WorldData.zones_path = DIR + "/no_zones.json"
	WorldData.forget()
	_fresh_v2()
	t._check(SaveGame.status() == &"unreadable" and SaveGame.read().is_empty() and _folder() == {"save.json": _v2_bytes()}, "an M1 save that can't be converted is reported and nothing is written")
	WorldData.zones_path = zones
	WorldData.forget()
	t._check(_is_the_run(SaveGame.read()), "and converts once it can be")

## save.json damaged, with a finished save in the temp file. A temp file only outlives a
## save that was cut off, so it is never older than save.json: it is the run.
static func _newest_wins(t: SceneTree) -> void:
	_fresh_v2()
	SaveGame.read()
	var v3 := _bytes(SaveGame.path)
	for tmp in [v3, _v2_bytes()]:
		_clean()
		_put_text(SaveGame.path, '{"version": 3, "ca')
		_put(SaveGame.path + ".tmp", tmp)
		var before := _folder()
		t._check(SaveGame.status() == &"ok" and _folder() == before, "a damaged save with a finished one in the temp file can be continued")
		t._check(_is_the_run(SaveGame.read()) and _bytes(SaveGame.path) == v3, "it opens and is moved into place")
		t._check(FileAccess.get_file_as_string(DIR + "/save_damaged.json") == '{"version": 3, "ca', "and the damaged file is kept beside it")
	# If the damaged file can't be kept, nothing is touched.
	_clean()
	_put_text(SaveGame.path, "junk")
	_put(SaveGame.path + ".tmp", v3)
	var both := _folder()
	var real_copy: Callable = SaveGame.copy_fn
	SaveGame.copy_fn = func(_a: String, _b: String) -> int: return ERR_CANT_CREATE
	t._check(SaveGame.read().is_empty() and SaveGame.status() == &"unreadable" and _folder() == both, "unless the damaged file can't be kept: then both stay as they are")
	SaveGame.copy_fn = real_copy
	t._check(_is_the_run(SaveGame.read()), "and the next launch opens the run")
	# A newer version's save isn't damaged: an older temp file never replaces it.
	_clean()
	_put_text(SaveGame.path, '{"version": 4, "cash": 5}')
	_put(SaveGame.path + ".tmp", v3)
	both = _folder()
	t._check(SaveGame.status() == &"unreadable" and SaveGame.read().is_empty() and _folder() == both, "a newer version's save isn't swapped for the temp file")
	_clean()
	_put(SaveGame.path + ".tmp", v3.slice(0, 40))
	t._check(SaveGame.status() == &"unreadable" and SaveGame.read().is_empty(), "half a temp file on its own is reported, not taken for a new run")

## The write itself goes wrong: a folder stands where the temp file goes, or only half the
## bytes arrive, as on a full disk. The file that was there stays as it was.
static func _write_fails(t: SceneTree, gs: Node) -> void:
	var tmp := SaveGame.path + ".tmp"
	var real_write: Callable = MapData.write_fn
	var half := func(file: String, bytes: PackedByteArray) -> void: real_write.call(file, bytes.slice(0, bytes.size() / 2))
	for how in ["a folder in the way", "a full disk"]:
		_clean()
		SaveGame.write({"cash": 700})
		var good := _bytes(SaveGame.path)
		_break_write(how, half)
		t._check(not SaveGame.write({"cash": 701}) and not MapData.save_atomic(SaveGame.path, "other text"), "%s: a save that isn't written in full says so" % how)
		t._check(_bytes(SaveGame.path) == good and not FileAccess.file_exists(tmp), "%s: the save before it stays as it was" % how)
		_mend_write(real_write)
		t._check(SaveGame.write({"cash": 702}) and SaveGame.num(SaveGame.read(), "cash") == 702, "%s, then gone: saving works again" % how)
		_fresh_v2()
		gs.queued_toast = ""
		_break_write(how, half)
		t._check(SaveGame.read().is_empty() and SaveGame.status() == &"unreadable" and gs.queued_toast == "", "%s: the conversion is given up" % how)
		t._check(_bytes(SaveGame.path) == _v2_bytes() and not FileAccess.file_exists(tmp), "%s: the M1 save stays as it was" % how)
		_mend_write(real_write)
		t._check(_is_the_run(SaveGame.read()), "%s, then gone: it converts" % how)
	# The whole save written, but not movable into place: nothing is lost either way.
	_clean()
	SaveGame.write({"cash": 700})
	var old := _bytes(SaveGame.path)
	var new := "new".to_utf8_buffer()
	t._check(not MapData.replace_file(SaveGame.path, new, func(a: String, b: String) -> int: return ERR_CANT_CREATE if b == SaveGame.path else DirAccess.rename_absolute(a, b))
		and _bytes(SaveGame.path) == old and _bytes(tmp) == new, "a move that fails leaves the old file, and the new one beside it")
	# The last save is in the temp file alone and still can't be moved: not written over.
	DirAccess.rename_absolute(SaveGame.path, tmp)
	var real_rename: Callable = SaveGame.rename_fn
	SaveGame.rename_fn = func(_a: String, _b: String) -> int: return ERR_CANT_CREATE
	t._check(not SaveGame.write({"cash": 701}) and _bytes(tmp) == old, "a save that exists only as the temp file isn't written over")
	SaveGame.rename_fn = real_rename
	t._check(SaveGame.write({"cash": 701}) and SaveGame.num(SaveGame.read(), "cash") == 701, "until it can be moved into place")
	# The player is told once, not at every autosave.
	var main: Node = load("res://scripts/main.gd").new()
	var told := []
	var hear := func(text: String) -> void: told.append(text)
	gs.toast.connect(hear)
	for ok in [true, false, false, false]:
		main._note_save(ok)
	t._check(told == [load("res://scripts/ui/strings.gd").t("save_failed")], "a run that can't be saved is told once (%s)" % [told])
	for ok in [true, false]:
		main._note_save(ok)
	t._check(told.size() == 2, "and again only after a save has worked in between")
	gs.toast.disconnect(hear)
	main.free()
	gs.queued_toast = ""

static func _break_write(how: String, half: Callable) -> void:
	if how == "a full disk":
		MapData.write_fn = half
	else:
		DirAccess.make_dir_absolute(SaveGame.path + ".new")

static func _mend_write(real_write: Callable) -> void:
	MapData.write_fn = real_write
	if DirAccess.dir_exists_absolute(SaveGame.path + ".new"):
		DirAccess.remove_absolute(SaveGame.path + ".new")

## Two whole saves: save.json, and a temp file that couldn't replace it. The temp file is
## the run if it is the same run played further; otherwise it is kept aside, not lost.
static func _leftover(t: SceneTree) -> void:
	var later := _v2()
	later.cash = 2000
	later.elapsed = 600.0
	var later2 := JSON.stringify(later, "\t").to_utf8_buffer()
	var later3 := JSON.stringify(SaveMigrate.v2_to_v3(later, later.turf.keys()), "\t").to_utf8_buffer()
	_fresh_v2()
	SaveGame.read()
	var now3 := _bytes(SaveGame.path)
	for both in [[_v2_bytes(), later2], [now3, later3], [_v2_bytes(), later3]]:
		_clean()
		_put(SaveGame.path, both[0])
		_put(SaveGame.path + ".tmp", both[1])
		var before := _folder()
		t._check(SaveGame.status() == &"ok" and _folder() == before, "two whole saves: asking changes nothing")
		t._check(SaveGame.num(SaveGame.read(), "cash") == 2000 and SaveGame.num(SaveGame.read(), "cash") == 2000, "the same run played further, in the temp file, is the one opened")
		t._check(_bytes(DIR + "/save_older.json") == both[0], "and the save it replaces is kept")
	var other := later.duplicate(true)
	other.seed = 77
	var earlier := later.duplicate(true)
	earlier.elapsed = -1.0
	var odd := later.duplicate(true)
	odd.elapsed = "long"
	for spare in [other, earlier, odd]:
		var bytes := JSON.stringify(spare, "\t").to_utf8_buffer()
		for main in [_v2_bytes(), now3]:
			_clean()
			_put(SaveGame.path, main)
			_put(SaveGame.path + ".tmp", bytes)
			t._check(SaveGame.num(SaveGame.read(), "cash") == 1234, "a temp file that can't be shown to be newer isn't opened")
			t._check(_bytes(DIR + "/save_leftover.json") == bytes, "but is kept aside")
			t._check(SaveGame.write({"cash": 1}) and _bytes(DIR + "/save_leftover.json") == bytes, "and outlives the next save")
	# It can't be kept: nothing is converted over it.
	_fresh_v2()
	_put(SaveGame.path + ".tmp", JSON.stringify(other, "\t").to_utf8_buffer())
	var untouched := _folder()
	var real_copy: Callable = SaveGame.copy_fn
	SaveGame.copy_fn = func(a: String, b: String) -> int: return ERR_CANT_CREATE if "leftover" in b else real_copy.call(a, b)
	t._check(SaveGame.read().is_empty() and SaveGame.status() == &"unreadable" and _folder() == untouched, "if it can't be kept, nothing is touched")
	SaveGame.copy_fn = real_copy
	# A conversion cut off just before the end leaves the same save twice: no extra copy.
	_fresh_v2()
	_put(SaveGame.path + ".tmp", now3)
	SaveGame.read()
	t._check(not FileAccess.file_exists(DIR + "/save_leftover.json") and not FileAccess.file_exists(DIR + "/save_older.json"), "the same save twice is kept once")

## A run saved `elapsed` seconds in, as its file holds it.
static func _saved_at(elapsed: float, run_seed := 5) -> PackedByteArray:
	return JSON.stringify({"version": 3, "seed": run_seed, "elapsed": elapsed}, "\t").to_utf8_buffer()

## Tests of a save.json that can't be replaced: the newest run is then in a spare file,
## and a save that goes wrong must not cost it.
static func _newest_stays(t: SceneTree) -> void:
	var tmp := SaveGame.path + ".tmp"
	var real_write: Callable = MapData.write_fn
	var ways := {
		"a short write": func(file: String, bytes: PackedByteArray) -> void: real_write.call(file, bytes.slice(0, bytes.size() / 2)),
		"a file that won't open": func(_file: String, _bytes: PackedByteArray) -> void: pass}
	for how in ways:
		_clean()
		_put(SaveGame.path, _saved_at(10.0))
		_put(tmp, _saved_at(20.0))
		var before := _folder()
		MapData.write_fn = ways[how]
		t._check(not SaveGame.write({"seed": 5, "elapsed": 30.0}), "%s: the save says it failed" % how)
		MapData.write_fn = real_write
		t._check(_bytes(tmp) == _saved_at(20.0) and _folder() == before, "%s: the newer run in the temp file is unchanged" % how)
		t._check(SaveGame.num(SaveGame.read(), "elapsed") == 20, "%s: and is the one opened next time" % how)

## Looks at the files as a crash would leave them, before and after each step of a row of
## saves: the run found there is never older than one found before. The moves to some of
## the files fail, and may have removed the file there first, as they do on Windows.
static func _every_moment(t: SceneTree) -> void:
	var real_write: Callable = MapData.write_fn
	var real_rename: Callable = SaveGame.rename_fn
	var tmp := SaveGame.path + ".tmp"
	for shut in [[], [SaveGame.path], [tmp], [SaveGame.path, tmp]]:
		for gone in [false, true]:
			_clean()
			_put(SaveGame.path, _saved_at(1.0))
			var newest := [1.0]
			var lost := []
			var round_no := [0]
			var writes := [""]
			var look := func(step: String) -> void:
				var now: Dictionary = SaveGame._find()
				var at: float = now.data.get("elapsed", 0.0) if now.kind == &"v3" else 0.0
				if at < newest[0]:
					lost.append("save %d, %s: %s after %s" % [round_no[0], step, at, newest[0]])
				newest[0] = maxf(newest[0], at)
			MapData.write_fn = func(file: String, bytes: PackedByteArray) -> void:
				if writes[0] == "none":
					return
				real_write.call(file, PackedByteArray())
				look.call("emptied")
				real_write.call(file, bytes.slice(0, bytes.size() / 2))
				look.call("half written")
				if writes[0] == "all":
					real_write.call(file, bytes)
					look.call("written")
			SaveGame.rename_fn = func(from: String, to: String) -> int:
				if FileAccess.file_exists(to) and (gone or not to in shut):
					DirAccess.remove_absolute(to)
					look.call("old file removed")
				if to in shut:
					return ERR_CANT_CREATE
				var err: int = real_rename.call(from, to)
				look.call("moved")
				return err
			var what := "moves to %s fail%s" % [shut.map(func(f): return f.get_file()), ", removing it" if gone else ""]
			for kind in ["all", "all", "half", "none", "all", "half"]:
				round_no[0] += 1
				writes[0] = kind
				var ok: bool = SaveGame.write({"seed": 5, "elapsed": 10.0 * round_no[0]})
				look.call("done")
				t._check(ok == (kind == "all" and not SaveGame.path in shut), "%s: save %d says whether it worked" % [what, round_no[0]])
			t._check(lost.is_empty(), "%s: the newest run can be found at every moment (%s)" % [what, lost.slice(0, 3)])
			t._check(newest[0] >= (10.0 if shut.size() == 2 else 50.0), "%s: and it is the last one written (%s)" % [what, newest[0]])
			MapData.write_fn = real_write
			SaveGame.rename_fn = real_rename
			t._check(SaveGame.write({"seed": 5, "elapsed": 90.0}) and DirAccess.get_files_at(DIR) == PackedStringArray(["save.json"]),
				"%s, then work: the save is one file again (%s)" % [what, DirAccess.get_files_at(DIR)])
			t._check(SaveGame.num(SaveGame.read(), "elapsed") == 90, "%s, then work: and it is the new one" % what)

## The last move of a save fails: write() says so, and the run is read back all the same.
static func _failed_move(t: SceneTree) -> void:
	var real_rename: Callable = SaveGame.rename_fn
	for gone in [false, true]:
		_clean()
		SaveGame.write({"seed": 5, "elapsed": 10.0, "cash": 800})
		SaveGame.rename_fn = func(from: String, to: String) -> int:
			if to != SaveGame.path:
				return real_rename.call(from, to)
			if gone:
				DirAccess.remove_absolute(to)
			return ERR_CANT_CREATE
		t._check(not SaveGame.write({"seed": 5, "elapsed": 20.0, "cash": 801}), "a save that can't be moved into place says so")
		SaveGame.rename_fn = real_rename
		t._check(SaveGame.status() == &"ok" and SaveGame.num(SaveGame.read(), "cash") == 801, "and is read back next time (old file gone: %s)" % gone)
	# A game closed between the two moves leaves the run in the staging file.
	var staged := SaveGame.path + ".new"
	for others in [{}, {".tmp": 20.0}, {"": 10.0}, {"": 10.0, ".tmp": 20.0}]:
		_clean()
		_put(staged, _saved_at(30.0))
		for end in others:
			_put(SaveGame.path + end, _saved_at(others[end]))
		t._check(SaveGame.status() == &"ok" and SaveGame.num(SaveGame.read(), "elapsed") == 30, "a run left in the staging file is found (beside %s)" % others)
		_put(staged, _saved_at(30.0))
		SaveGame.erase()
		t._check(SaveGame.status() == &"none" and not FileAccess.file_exists(staged), "and erased with the save")
	for torn in [_saved_at(30.0).slice(0, 20), _saved_at(15.0)]:
		_clean()
		_put(SaveGame.path, _saved_at(10.0))
		_put(SaveGame.path + ".tmp", _saved_at(20.0))
		_put(staged, torn)
		t._check(SaveGame.num(SaveGame.read(), "elapsed") == 20, "a half-written or older staging file isn't")

## A new empire clears every file a run could be in, so each one with a run in it is kept.
static func _backup_keeps_all(t: SceneTree) -> void:
	var real_copy: Callable = SaveGame.copy_fn
	var leftover := DIR + "/save_leftover.json"
	for end in [".tmp", ".new"]:
		_clean()
		_put(SaveGame.path, _saved_at(10.0))
		_put(SaveGame.path + end, _saved_at(20.0, 6))
		var before := _folder()
		SaveGame.copy_fn = func(a: String, b: String) -> int: return ERR_CANT_CREATE if "leftover" in b else real_copy.call(a, b)
		t._check(SaveGame.read().is_empty() and not SaveGame.back_up() and _folder() == before, "another run in %s that can't be kept: no new empire, and nothing changes" % end)
		SaveGame.copy_fn = real_copy
		t._check(SaveGame.back_up() and _bytes(leftover) == _saved_at(20.0, 6) and _bytes(SaveGame.backup_path()) == _saved_at(10.0)
			and SaveGame.status() == &"none", "once it can, both are kept and the save is cleared")
	_clean()
	_put(SaveGame.path, _saved_at(10.0))
	_put(SaveGame.path + ".tmp", _saved_at(20.0))
	t._check(SaveGame.back_up() and _bytes(SaveGame.backup_path()) == _saved_at(20.0) and _bytes(DIR + "/save_older.json") == _saved_at(10.0),
		"the run played further is the backup, and the save.json behind it is kept too")

# ---------------------------------------------------------------- the run

static func _state(t: SceneTree) -> void:
	_clean()
	var a: Node = load("res://scripts/game_state.gd").new()
	a.job_runs = {"delivery": 3}
	a.bills = {"bodega": {"owed": 72, "day": 4}}
	a.turf_rev = 2
	a.jobs_done = ["delivery"]
	t._check(SaveGame.write(a.to_save()), "a run is written")
	var b: Node = load("res://scripts/game_state.gd").new()
	b.load_save(SaveGame.read())
	t._check(b.job_runs == {"delivery": 3} and b.bills == {"bodega": {"owed": 72, "day": 4}} and b.turf_rev == 2 and b.jobs_done == ["delivery"],
		"job runs, bills and the turf revision come back (%s, %s, %d)" % [b.job_runs, b.bills, b.turf_rev])
	b.reset()
	t._check(b.job_runs == {} and b.bills == {} and b.turf_rev == 0, "a reset clears them")
	b.load_save({"job_runs": [1], "bills": "none", "turf_rev": "two"})
	t._check(b.job_runs == {} and b.bills == {} and b.turf_rev == 0, "wrong types load as defaults")
	b.load_save({"job_runs": {"a": "x", "b": -2}, "bills": {"bodega": 5, "x": {"owed": -5, "day": "today"}}, "turf_rev": -1})
	t._check(b.job_runs == {"b": 0} and b.bills == {} and b.turf_rev == 0, "bad entries are dropped or put right (%s, %s)" % [b.job_runs, b.bills])
	b.load_save({"pos": [INF, 0.3, 5.0]})
	t._check(b.pos == [], "a position off the end of the world is no position")
	a.free()
	b.free()

## Every field of the M1 save, given each wrong type in turn: it still converts and
## loads with no script error, which would leave the run half loaded.
static func _wrong_types(t: SceneTree) -> void:
	var catcher = load("res://scripts/debug/debug_tools.gd").ErrorCatcher.new()
	var Main = load("res://scripts/main.gd")
	var gs: Node = load("res://scripts/game_state.gd").new()
	var fixture := _v2()
	fixture["goal_done"] = true  # what older saves had
	fixture["package"] = {}
	var ids: Array = fixture.turf.keys()
	OS.add_logger(catcher)
	catcher.capture(true)
	for key in fixture:
		if key == "version":
			continue
		for wrong in [null, true, -3.5, "text", [1, "a", null, []], {"a": 1, "bodega": "x", "z01": []}, {"bodega": {"owned": "yes", "register": [], "owner": 4}}]:
			var d := fixture.duplicate(true)
			d[key] = wrong
			var v3 := SaveMigrate.v2_to_v3(d, ids)
			if v3.is_empty():
				t._check(false, "%s = %s still converts" % [key, wrong])
				continue
			gs.load_save(v3)
			Main.saved_businesses(v3)
			Main.saved_item(v3)
			Main.saved_cars(v3)
			for st in Main.saved_businesses(v3).values():
				Main.saved_owned(st)
	catcher.capture(false)
	OS.remove_logger(catcher)
	t._check(catcher.caught().is_empty(), "no wrong type in a save causes a script error (%s)" % [catcher.caught().slice(0, 3)])
	gs.free()

## Turf.setup: a crew newer than the save gets its starting zones, but never the player's.
static func _turf(t: SceneTree, gs: Node) -> void:
	var keep := [gs.turf, gs.turf_rev, gs.queued_toast]
	var Turf = load("res://scripts/world/turf.gd")
	var Zones = load("res://scripts/world/zones.gd")
	var CrewCatalog = load("res://scripts/catalog/crews.gd")
	var zones = Zones.new()
	zones.load_baked(load("res://scripts/world/world_data.gd").zones_data())
	var theirs: Array = Turf.crew_zones(zones, Vector2.ZERO).keys()
	t._check(theirs.size() == 4 and CrewCatalog.by_id("vesper").rev == 0 and CrewCatalog.TURF_REV == 0, "Vesper has four starting zones and revision 0")
	var turf: Node = Turf.new()
	var held := func() -> Dictionary: return {
		theirs[0]: {"owner": "player", "control": 100.0, "biz": []},
		theirs[1]: {"owner": "", "control": 50.0, "biz": ["bodega"]}}
	gs.turf = held.call()
	turf.setup(zones, Vector2.ZERO)
	t._check(turf.owner_of(theirs[0]) == "player" and turf.owner_of(theirs[1]) == "" and turf.owner_of(theirs[2]) == "vesper",
		"a crew the save already knows is given nothing back; a zone the save doesn't know gets its crew")
	t._check(gs.turf.size() == zones.zones.size(), "every zone has an entry")
	# Revision 0 is newer than -1, so Vesper stands in for a crew that came after the save.
	gs.turf = held.call()
	turf.setup(zones, Vector2.ZERO, -1)
	t._check(turf.owner_of(theirs[0]) == "player" and turf.control(theirs[0]) == 100.0, "a newer crew never takes a zone the player holds")
	t._check(turf.owner_of(theirs[1]) == "vesper" and turf.control(theirs[1]) == 50.0 and gs.turf[theirs[1]].biz == ["bodega"],
		"it gets its others, with what the player had done there kept")
	t._check(gs.turf_rev == CrewCatalog.TURF_REV, "and the run is up to date, so it isn't given them again")
	turf.setup(zones, Vector2.ZERO, 7)
	t._check(gs.turf_rev == 7, "a later build's revision isn't lowered")
	turf.free()
	gs.turf = keep[0]
	gs.turf_rev = keep[1]

## A saved position that is no longer open ground: the nearest open sidewalk.
static func _position(t: SceneTree) -> void:
	var fake := GDScript.new()
	fake.source_code = "extends RefCounted\nvar shut: Array[Rect2] = []\nfunc is_open(p: Vector2, _b := false) -> bool:\n\treturn not shut.any(func(r): return r.has_point(p))\nfunc on_road(p: Vector2, _m: float) -> bool:\n\treturn absf(p.y) < 5.0\n"
	fake.reload()
	var main: Node = load("res://scripts/main.gd").new()
	main._places = fake.new()
	var samples := []
	for x in range(-100, 101, 10):
		samples.append({"p": Vector2(x, 0), "dir": Vector2.RIGHT, "w": 10.0})
	main._builder = {"street_samples": samples}
	t._check(main.standing_spot(Vector2(3, 9)) == Vector2(3, 9), "a good saved position is used as it is")
	main._places.shut.append(Rect2(-25, 5, 50, 60))  # a new building over it, and over the sidewalk in front
	t._check(main.standing_spot(Vector2(21, 40)) == Vector2(30, 6.8), "one inside a building moves to the nearest open sidewalk (%s)" % main.standing_spot(Vector2(21, 40)))
	t._check(main.standing_spot(Vector2(50, 2)) == Vector2(50, 6.8), "one on a street moves to its sidewalk")
	t._check(main.standing_spot(Vector2(900, 2)) == Vector2(100, 6.8), "one off the map comes back onto it")
	main._builder = {"street_samples": []}
	t._check(main.standing_spot(Vector2(50, 2)) == null, "with no sidewalk at all there is none, and the start place is used")
	main.free()

## In the tree the menu takes the focus: Quit with a save that can't be opened, never New
## Empire, which would set it aside.
static func _title_focus(t: SceneTree) -> void:
	for bad in [true, false]:
		var title: CanvasLayer = load("res://scripts/ui/title_screen.gd").new()
		t.root.add_child(title)
		title.set_save(false)
		title.set_unreadable(bad)
		title.set_ready(true)
		await t.process_frame
		await t.process_frame
		var want: Button = title.quit_button if bad else title.new_button
		t._check(want.has_focus(), "%s has the focus %s" % [want.text, "with a save that can't be opened" if bad else "with no save"])
		title.free()

static func _title(t: SceneTree) -> void:
	_clean()
	_put_text(SaveGame.path, "junk")
	SaveGame.read()
	var Strings = load("res://scripts/ui/strings.gd")
	var gs: Node = load("res://scripts/game_state.gd").new()
	var title: CanvasLayer = load("res://scripts/ui/title_screen.gd").new()
	title.state = gs
	title.build()
	title.set_save(false)
	title.set_unreadable(true)
	title.set_ready(true)
	var chosen := []
	title.continue_chosen.connect(func(): chosen.append("continue"))
	title.new_empire_chosen.connect(func(had): chosen.append(had))
	t._check(title.continue_button.visible and title.continue_button.disabled and title.summary_label.get_parent().visible
		and title.summary_label.text == Strings.t("title_unreadable"), "the title shows Continue greyed out and says why")
	t._check("Restarting the game may help" in title.summary_label.text, "with a hint")
	title.choose_continue()
	t._check(chosen.is_empty(), "Continue does nothing")
	title.choose_new_empire()
	t._check(title.confirm.visible and chosen.is_empty() and FileAccess.get_file_as_string(SaveGame.path) == "junk", "New Empire asks first")
	title.cancel_new_empire()
	title.choose_new_empire()
	title.confirm_new_empire()
	t._check(chosen == [true] and FileAccess.get_file_as_string(SaveGame.path) == "junk", "confirmed, the creator comes next and the file still waits")
	var fresh: Node = load("res://scripts/game_state.gd").new()
	t._check(fresh.begin_run(fresh.look) and FileAccess.get_file_as_string(SaveGame.backup_path()) == "junk" and SaveGame.status() == &"none",
		"Start there keeps the file as the backup")
	fresh.free()
	title.set_unreadable(false)
	title.set_save(true, "summary")
	t._check(not title.continue_button.disabled and title.summary_label.text == "summary", "with a good save Continue works again")
	title.free()
	gs.free()
