extends RefCounted
## Task 27: the empire milestones (catalog/milestones.gd) and the title screen
## (ui/title_screen.gd). Each condition on its own; banners fire once; a loaded save
## records what it already earned without a banner; milestones survive a save; New
## Empire over a saved run asks first, in a panel, and confirming keeps a backup and
## starts fresh. Which launches open on the title.

const GROUP := "milestones"
const SAVE_SCRATCH := "user://_test_milestones_save.json"

static func run(t: SceneTree) -> void:
	_conditions(t)
	_hud_line(t)
	_fires_once(t)
	_load_and_save(t)
	await _hud_banner(t)
	_title(t)
	_backup_failure(t)
	_pause_new_run(t)
	_launch(t)
	t._finished.append(GROUP)

static func _conditions(t: SceneTree) -> void:
	var M = load("res://scripts/catalog/milestones.gd")
	var ids: Array = M.ALL.map(func(m): return m.id)
	t._check(ids == ["first_business", "established", "first_block", "crew_beaten", "run_the_neighbourhood"],
		"the catalog holds the five milestones in order (%s)" % [ids])
	t._check(M.ALL.all(func(m): return m.title != "" and m.desc != "" and not m.desc.contains("\n")),
		"each has a title and a one-line description")
	var act: Array = M.active().map(func(m): return m.id)
	t._check(act == ["first_business", "established", "first_block"], "M1 checks only the first three (%s)" % [act])
	t._check(not M.is_active(M.by_id("crew_beaten")) and not M.is_active(M.by_id("run_the_neighbourhood")),
		"crew_beaten and run_the_neighbourhood are defined but inactive")
	var s := {"owned": 0, "cash_total": 5000, "blocks": 0, "crew_blocks": 4, "zones": 30}
	t._check(not M.first_business(s) and not M.established(s), "no business: neither first_business nor established, whatever the cash")
	s.owned = 1
	s.cash_total = 1999
	t._check(M.first_business(s) and not M.established(s), "a business and $1,999: first_business only")
	s.cash_total = 2000
	t._check(M.established(s), "a business and $2,000 (stash counted): established")
	t._check(not M.first_block(s), "no zone held: no first_block")
	s.blocks = 1
	t._check(M.first_block(s), "one zone held: first_block")
	t._check(not M.crew_beaten(s), "a crew still holding zones isn't beaten")
	s.crew_blocks = 0
	t._check(M.crew_beaten(s) and not M.crew_beaten({"zones": 0, "crew_blocks": 0, "blocks": 0}), "no crew zones left while you hold some: crew_beaten")
	t._check(not M.run_the_neighbourhood(s), "one zone of thirty isn't the neighbourhood")
	s.blocks = 30
	t._check(M.run_the_neighbourhood(s), "every zone: run_the_neighbourhood")
	t._check(not M.met("no_such", s), "an unknown milestone is never met")
	t._check(M.newly_met([], s) == ["first_business", "established", "first_block"],
		"newly_met never reports an inactive milestone, even when met")
	t._check(M.newly_met(["established"], s) == ["first_business", "first_block"], "newly_met skips what was reached")
	# The snapshot reads GameState's fields: businesses, cash plus stash, the turf.
	var gs: Node = load("res://scripts/game_state.gd").new()
	gs.owned = {"bodega": true, "pizzeria": true}
	gs.cash = 700
	gs.stash = 900
	gs.turf = {"z1": {"owner": "player"}, "z2": {"owner": "vesper"}, "z3": {"owner": ""}, "z4": {"owner": "player"}}
	var snap: Dictionary = M.snapshot(gs)
	t._check(snap == {"owned": 2, "cash_total": 1600, "blocks": 2, "crew_blocks": 1, "zones": 4},
		"the snapshot counts businesses, cash plus stash, zones held and the crew's (%s)" % [snap])
	gs.free()

static func _hud_line(t: SceneTree) -> void:
	var M = load("res://scripts/catalog/milestones.gd")
	t._check(M.hud_line([], {"owned": 0, "cash_total": 0}) == "NEXT  First business: buy a business", "the first line points at a business")
	t._check(M.hud_line(["first_business"], {"owned": 1, "cash_total": 1540}) == "NEXT  Established: $1,540 / $2,000",
		"established shows the money: %s" % M.hud_line(["first_business"], {"owned": 1, "cash_total": 1540}))
	t._check(M.hud_line(["first_business", "established"], {"owned": 1, "cash_total": 2500, "blocks": 0}) == "NEXT  First block: take a zone",
		"then the block")
	t._check(M.hud_line(["first_block"], {"owned": 0, "cash_total": 0}).begins_with("NEXT  First business"),
		"milestones reached out of order: the first one not reached is next")
	t._check(M.hud_line(["first_business", "established", "first_block"], {}) == "You run this neighborhood. Keep it that way", "all three done")

## A fresh GameState: each milestone fires once, in order, and never again.
static func _fires_once(t: SceneTree) -> void:
	var gs: Node = load("res://scripts/game_state.gd").new()
	var fired := []
	gs.milestone_reached.connect(func(id): fired.append(id))
	gs.add_cash(500)
	t._check(fired.is_empty() and gs.milestones.is_empty(), "cash alone reaches nothing")
	gs.add_business("bodega")
	t._check(fired == ["first_business"], "buying a business fires first_business (%s)" % [fired])
	gs.add_cash(1500)
	t._check(fired == ["first_business", "established"], "$2,000 with a business fires established (%s)" % [fired])
	gs.add_cash(100)
	gs.add_business("laundromat")
	gs.check_milestones()
	t._check(fired.size() == 2 and gs.milestones == ["first_business", "established"], "met again, neither fires twice")
	gs.turf = {"z7": {"owner": "player", "control": 100.0, "biz": []}}
	gs._process(gs.MILESTONE_POLL)  # the turf changes elsewhere: GameState's own check finds it
	t._check(fired == ["first_business", "established", "first_block"], "holding a zone fires first_block on the next check (%s)" % [fired])
	gs._process(gs.MILESTONE_POLL)
	t._check(fired.size() == 3, "and only once")
	# On the title nothing is checked; with quiet_milestones they are recorded, not announced.
	var gs2: Node = load("res://scripts/game_state.gd").new()
	var fired2 := []
	gs2.milestone_reached.connect(func(id): fired2.append(id))
	gs2.on_title = true
	gs2.add_business("bodega")
	gs2._process(1.0)
	t._check(gs2.milestones.is_empty() and fired2.is_empty() and gs2.elapsed == 0.0, "on the title: no milestones and no clock")
	gs2.on_title = false
	gs2.quiet_milestones = true
	gs2.check_milestones()
	t._check(gs2.milestones == ["first_business"] and fired2.is_empty(), "a quiet run records first_business without the signal")
	gs.free()
	gs2.free()

## Loading records what a save already earned, silently; milestones go through a save.
static func _load_and_save(t: SceneTree) -> void:
	var SaveGame = load("res://scripts/save_game.gd")
	var gs: Node = load("res://scripts/game_state.gd").new()
	var fired := []
	gs.milestone_reached.connect(func(id): fired.append(id))
	# A save from before milestones that owns a business, has $2,400 and holds a zone.
	gs.load_save({"version": 2.0, "cash": 1400.0, "stash": 1000.0, "owned": ["bodega"],
		"turf": {"z1": {"owner": "player", "control": 100.0, "biz": []}}})
	t._check(gs.milestones == ["first_business", "established", "first_block"] and fired.is_empty(),
		"an older save gets the milestones it earned, with no banner (%s, fired %s)" % [gs.milestones, fired])
	gs.check_milestones()
	gs._process(gs.MILESTONE_POLL)
	t._check(fired.is_empty(), "and the next checks fire none of them")
	# The old goal reached but the money since spent: still established.
	gs.load_save({"version": 2.0, "cash": 10.0, "owned": ["bodega"], "goal_done": true})
	t._check(gs.milestones.has("established") and fired.is_empty(), "a save that reached the old goal is established (%s)" % [gs.milestones])
	gs.load_save({"version": 2.0, "milestones": ["first_block", "bogus", 7, "first_block"]})
	t._check(gs.milestones == ["first_block"], "unknown, wrong-typed and repeated ids in a save are dropped (%s)" % [gs.milestones])
	# The round trip, through the file.
	var real_path: String = SaveGame.path
	SaveGame.path = SAVE_SCRATCH
	gs.reset()
	gs.add_business("bodega")
	t._check(gs.milestones == ["first_business"], "a run with first_business")
	t._check(SaveGame.write(gs.to_save()), "the run saves")
	var back: Node = load("res://scripts/game_state.gd").new()
	var fired_back := []
	back.milestone_reached.connect(func(id): fired_back.append(id))
	back.load_save(SaveGame.read())
	t._check(back.milestones == ["first_business"] and fired_back.is_empty(),
		"the milestones come back from the save, without a banner (%s)" % [back.milestones])
	back.reset()
	t._check(back.milestones.is_empty(), "a new run starts with none")
	SaveGame.erase()
	SaveGame.path = real_path
	back.free()
	gs.free()

## The HUD's banner: once per milestone reached, a toast with it, and the goal line.
static func _hud_banner(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := {"cash": gs.cash, "stash": gs.stash, "owned": gs.owned.duplicate(), "milestones": gs.milestones.duplicate(),
		"turf": gs.turf.duplicate(true), "quiet": gs.quiet_milestones, "title": gs.on_title, "rep": gs.rep}
	gs.milestones = []
	gs.owned = {}
	gs.cash = 0
	gs.stash = 0
	gs.turf = {}
	gs.quiet_milestones = false
	gs.on_title = false
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	t.root.add_child(hud)
	gs.owned = {"bodega": true}
	gs.check_milestones()
	gs.check_milestones()
	t._check(hud.milestone_log == ["first_business"] and hud.milestone_panel.visible,
		"the banner shows once for first_business (%s)" % [hud.milestone_log])
	t._check(hud.toast_log.has("Milestone: First business"), "with a toast")
	t._check(hud._milestone_title.text == "FIRST BUSINESS", "the banner names it (%s)" % hud._milestone_title.text)
	hud._process(0.0)
	t._check(hud.goal_label.text == "NEXT  Established: $0 / $2,000", "the goal line moves to established (%s)" % hud.goal_label.text)
	hud.show_milestone("established", 0.05)
	t._check(hud._milestone_title.text == "FIRST BUSINESS", "a second one waits for the first")
	hud._end_milestone(hud._milestone_id)
	t._check(hud.milestone_panel.visible and hud._milestone_title.text == "ESTABLISHED", "and comes after it (%s)" % hud._milestone_title.text)
	await t.create_timer(0.15).timeout
	t._check(not hud.milestone_panel.visible, "the banner goes after its time")
	hud.free()
	gs.cash = saved.cash
	gs.stash = saved.stash
	gs.owned = saved.owned
	gs.milestones = saved.milestones
	gs.turf = saved.turf
	gs.quiet_milestones = saved.quiet
	gs.on_title = saved.title
	gs.rep = saved.rep

## The title screen: Continue only with a save, its summary, and New Empire's confirm.
static func _title(t: SceneTree) -> void:
	var SaveGame = load("res://scripts/save_game.gd")
	var Title = load("res://scripts/ui/title_screen.gd")
	var line: String = Title.summary_text({"cash": 1540, "stash": 800, "rep_level": 2, "businesses": 1, "blocks": 3, "elapsed": 7500.0})
	t._check(line == "$1,540 on you   $800 stashed\nRep level 2   1 business   3 blocks\n2 h 05 min played",
		"the Continue summary: cash, stash, rep, businesses, blocks, time (%s)" % line)
	t._check(Title.played_text(59.0) == "0 min" and Title.played_text(2052.0) == "34 min", "time played to the minute")
	var gs: Node = load("res://scripts/game_state.gd").new()
	gs.cash = 300
	gs.owned = {"bodega": true}
	gs.turf = {"a": {"owner": "player"}, "b": {"owner": "vesper"}}
	var sum: Dictionary = Title.summary_of(gs)
	t._check(sum.businesses == 1 and sum.blocks == 1 and sum.cash == 300, "the summary reads the run (%s)" % [sum])

	var real_path: String = SaveGame.path
	SaveGame.path = SAVE_SCRATCH
	SaveGame.erase()
	if FileAccess.file_exists(SaveGame.backup_path()):
		DirAccess.remove_absolute(SaveGame.backup_path())
	# No save: no Continue, and New Empire starts at once, without the panel.
	var title: CanvasLayer = Title.new()
	title.state = gs
	title.build()
	title.set_save(false)
	title.set_ready(true)
	var chosen := []
	title.new_empire_chosen.connect(func(had): chosen.append(had))
	title.continue_chosen.connect(func(): chosen.append("continue"))
	t._check(not title.continue_button.visible and title.new_button.visible, "without a save there is no Continue")
	title.choose_continue()
	title.choose_new_empire()
	t._check(chosen == [false] and not title.confirm.visible, "New Empire with no save starts a run straight away")
	title.free()

	# A save: Continue with its summary; New Empire asks first.
	SaveGame.write({"cash": 777, "owned": ["bodega"], "milestones": ["first_business"]})
	t._check(SaveGame.exists(), "the scratch save is there")
	title = Title.new()
	title.state = gs
	title.build()
	title.set_save(true, "summary line")
	title.set_ready(true)
	chosen.clear()
	title.new_empire_chosen.connect(func(had): chosen.append(had))
	title.continue_chosen.connect(func(): chosen.append("continue"))
	t._check(title.continue_button.visible and title.summary_label.text == "summary line" and title.summary_label.get_parent().visible,
		"with a save, Continue shows with the run's summary")
	title.choose_new_empire()
	t._check(title.confirm.visible and chosen.is_empty(), "New Empire with a save opens the confirm panel and starts nothing yet")
	title.choose_continue()
	t._check(chosen.is_empty(), "the menu behind the panel doesn't answer")
	title.cancel_new_empire()
	t._check(not title.confirm.visible and SaveGame.exists() and chosen.is_empty(), "Keep my run closes the panel; the save stays")
	title.choose_continue()
	t._check(chosen == ["continue"], "Continue continues")
	chosen.clear()
	title.choose_new_empire()
	title.confirm_new_empire()
	t._check(chosen == [true] and not title.confirm.visible, "Start fresh starts a new empire, saying a run was set aside")
	t._check(SaveGame.exists() and int(SaveGame.read().get("cash", 0)) == 777, "the save stays until Start in the creator")
	t._check(gs.begin_run(gs.look) and not SaveGame.exists() and FileAccess.file_exists(SaveGame.backup_path()), "then it is gone and kept as %s" % SaveGame.backup_path().get_file())
	var kept = JSON.parse_string(FileAccess.get_file_as_string(SaveGame.backup_path()))
	t._check(typeof(kept) == TYPE_DICTIONARY and int(kept.get("cash", 0)) == 777, "the backup is the old run")
	t._check(gs.cash == 0 and gs.owned.is_empty() and gs.milestones.is_empty() and gs.turf.is_empty(), "the state is fresh")
	title.free()
	gs.free()
	DirAccess.remove_absolute(SaveGame.backup_path())
	SaveGame.erase()
	SaveGame.path = real_path

## Fix round 1: a backup that can't be made never costs the run. The file steps are
## swapped for failing ones through SaveGame.rename_fn / copy_fn.
static func _backup_failure(t: SceneTree) -> void:
	var SaveGame = load("res://scripts/save_game.gd")
	var Title = load("res://scripts/ui/title_screen.gd")
	var real_path: String = SaveGame.path
	var real_rename: Callable = SaveGame.rename_fn
	var real_copy: Callable = SaveGame.copy_fn
	SaveGame.path = SAVE_SCRATCH
	var backup: String = SaveGame.backup_path()
	var write_old_backup := func():
		var f := FileAccess.open(backup, FileAccess.WRITE)
		f.store_string("old backup")
		f.close()
	var fail := func(_a: String, _b: String) -> int: return ERR_CANT_OPEN
	var copy_not_to_backup := func(a: String, b: String) -> int:
		return ERR_CANT_CREATE if b == backup else DirAccess.copy_absolute(a, b)

	# The move fails: the copy fallback still keeps the run, and only then is the save cleared.
	SaveGame.write({"cash": 555})
	write_old_backup.call()
	SaveGame.rename_fn = fail
	t._check(SaveGame.back_up(), "a failed move falls back to a copy")
	var kept = JSON.parse_string(FileAccess.get_file_as_string(backup))
	t._check(typeof(kept) == TYPE_DICTIONARY and int(kept.get("cash", 0)) == 555 and not SaveGame.exists(),
		"the copy holds the run, which replaced the old backup, and the save is cleared")
	t._check(not FileAccess.file_exists(backup + ".new"), "no staging file is left behind")

	# The move and the copy both fail: the save and the old backup stay as they were.
	SaveGame.rename_fn = real_rename  # saves are moved into place with it too
	SaveGame.write({"cash": 556})
	SaveGame.rename_fn = fail
	write_old_backup.call()
	SaveGame.copy_fn = copy_not_to_backup
	t._check(not SaveGame.back_up(), "back_up() says so when no backup could be made")
	t._check(SaveGame.exists() and int(SaveGame.read().get("cash", 0)) == 556, "the save is kept")
	t._check(FileAccess.get_file_as_string(backup) == "old backup", "the old backup is untouched")
	t._check(not FileAccess.file_exists(backup + ".new"), "no staging file is left behind")

	# Staging fails (no copy at all): nothing changes either.
	SaveGame.copy_fn = fail
	t._check(not SaveGame.back_up() and SaveGame.exists() and FileAccess.get_file_as_string(backup) == "old backup",
		"a failed staging copy changes nothing")

	# The title: Start fresh goes on to the creator and touches no file, so it needs no backup yet.
	SaveGame.copy_fn = copy_not_to_backup
	var gs: Node = load("res://scripts/game_state.gd").new()
	gs.cash = 556
	gs.owned = {"bodega": true}
	var title: CanvasLayer = Title.new()
	title.state = gs
	title.build()
	title.set_save(true, "summary line")
	title.set_ready(true)
	var chosen := []
	title.new_empire_chosen.connect(func(had): chosen.append(had))
	title.choose_new_empire()
	title.confirm_new_empire()
	t._check(chosen == [true] and not title.confirm.visible and gs.cash == 0 and int(SaveGame.read().get("cash", 0)) == 556,
		"Start fresh leads on and leaves the save where it is")
	# Start in the creator does need the backup: it changes nothing without one...
	t._check(not gs.begin_run({"hair": "bob01"}) and gs.look.hair != "bob01" and int(SaveGame.read().get("cash", 0)) == 556
		and FileAccess.get_file_as_string(backup) == "old backup", "Start with no way to back up starts nothing and erases nothing")
	# ...and goes through once the files behave again.
	SaveGame.rename_fn = real_rename
	SaveGame.copy_fn = real_copy
	t._check(gs.begin_run({"hair": "bob01"}) and gs.look.hair == "bob01" and not SaveGame.exists()
		and int(JSON.parse_string(FileAccess.get_file_as_string(backup)).get("cash", 0)) == 556,
		"trying again with working files backs the run up and starts")
	title.free()
	gs.free()
	SaveGame.rename_fn = real_rename
	SaveGame.copy_fn = real_copy
	DirAccess.remove_absolute(backup)
	SaveGame.erase()
	SaveGame.path = real_path

## Task 28: the pause menu's New run asks twice, and leaves the save for the creator's Start,
## the same way as the title.
static func _pause_new_run(t: SceneTree) -> void:
	var SaveGame = load("res://scripts/save_game.gd")
	var Strings = load("res://scripts/ui/strings.gd")
	var real_path: String = SaveGame.path
	var real_copy: Callable = SaveGame.copy_fn
	SaveGame.path = SAVE_SCRATCH
	var backup: String = SaveGame.backup_path()
	if FileAccess.file_exists(backup):
		DirAccess.remove_absolute(backup)
	# Through GameState.new_run on a scratch state (no scene reload).
	var gs: Node = load("res://scripts/game_state.gd").new()
	SaveGame.write({"cash": 777})
	gs.cash = 777
	gs.queued_toast = gs.JOB_DROPPED_NOTICE  # left by loading a save that was mid-job
	gs.dropped_job = "beat_down"
	gs.new_run(false)
	t._check(gs.queued_toast == "" and gs.dropped_job == "",
		"the new run doesn't open with the old run's job-dropped notice (%s)" % gs.queued_toast)
	t._check(gs.cash == 0 and gs.start_mode == &"create", "the run is reset, and the creator comes next")
	t._check(int(SaveGame.read().get("cash", 0)) == 777 and not FileAccess.file_exists(backup), "the old run is still the save")
	t._check(gs.begin_run(gs.look), "Start goes through when the backup can be made")
	var kept = JSON.parse_string(FileAccess.get_file_as_string(backup)) if FileAccess.file_exists(backup) else null
	t._check(typeof(kept) == TYPE_DICTIONARY and int(kept.get("cash", 0)) == 777 and not SaveGame.exists(),
		"the old run is in the backup file and the save is cleared")
	SaveGame.write({"cash": 778})
	SaveGame.copy_fn = func(_a: String, _b: String) -> int: return ERR_CANT_OPEN
	t._check(not gs.begin_run(gs.look), "Start says so when no backup can be made")
	t._check(int(SaveGame.read().get("cash", 0)) == 778 and int(JSON.parse_string(FileAccess.get_file_as_string(backup)).get("cash", 0)) == 777,
		"a failed backup doesn't erase the run, and the old backup stays")
	gs.free()
	# The pause menu's button.
	var menu: CanvasLayer = load("res://scripts/pause_menu.gd").new()
	menu._build()
	menu.visible = true
	menu._on_new_run()
	t._check(menu._new_run.text == Strings.t("pause_new_run_confirm") and SaveGame.exists(),
		"the first press only asks, and says the run is kept")
	menu.free()
	SaveGame.copy_fn = real_copy
	DirAccess.remove_absolute(backup)
	SaveGame.erase()
	SaveGame.path = real_path

## Which launches open on the title, and --play.
static func _launch(t: SceneTree) -> void:
	var Main = load("res://scripts/main.gd")
	t._check(Main.shows_title({}), "a plain launch opens on the title")
	t._check(Main.shows_title({"--seed": "4"}), "a launch with only a seed does too")
	for sw in [{"--play": true}, {"--autotest": true}, {"--continue-check": true}, {"--screenshot": "x.png"},
			{"--bench": true, "--pose": "street"}, {"--pose": "street"}, {"--time": "night"}, {"--rain": true}]:
		t._check(not Main.shows_title(sw), "%s skips the title" % [sw.keys()])
	t._check(Main.shows_title({"--pose": "title", "--screenshot": "x.png", "--time": "dusk"}), "--pose=title shows it")
	t._check(Main.shows_title({"--pose": "title_confirm"}), "--pose=title_confirm shows it too")
	t._check(not Main.shows_title({}, &"create"), "a reload for the creator (New Empire, a new run) skips it")
	t._check(Main.shows_title({"--play": true}, &"title"), "quitting to the title shows it, even in a --play run")
	t._check(not Main.shows_title({"--continue-check": true}, &"title"), "the continue check's reload never shows it")
	var PauseMenu = load("res://scripts/pause_menu.gd")
	t._check(PauseMenu.pauses_on_focus_loss(false, {"--play": true}), "a --play run pauses on focus loss like a normal launch")
