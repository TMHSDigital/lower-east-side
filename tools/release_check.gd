extends Node
## Tries out the exported game as it is: tools/release.ps1 copies the build to a scratch
## folder and adds this script to it as an autoload, through an override.cfg beside the exe.
## It is never part of a build. It waits for the title, reads the version there, starts a new
## run through the character creator, walks, saves, loads every resource in the pack and
## quits with 0, or with 1 and the reason. LES_CHECK_LIST is the file it writes the pack's
## contents to; with LES_CHECK_SHOTS it keeps pictures in that folder (needs a window).

const TIMEOUT := 240.0

var _step := "start"

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().create_timer(TIMEOUT, true, false, true).timeout.connect(
		func(): _end("nothing more after %d s, at: %s" % [TIMEOUT, _step]))
	if DisplayServer.get_name() != "headless":
		load("res://scripts/quiet_run.gd").engage({"--pose": true})  # muted, no focus, off every screen
	_run()

func _run() -> void:
	if OS.is_debug_build():
		return _end("this is a debug build")
	_step = "waiting for the title"
	while _main() == null or _main().get("title") == null or not _main().title._ready_to_play:
		await get_tree().process_frame
	for menu in get_tree().get_nodes_in_group("pause_menu"):
		menu.pause_on_focus_loss = false
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	print("CHECK title shows: %s" % _main().title.version_label.text)
	if version == "" or not _main().title.version_label.text.ends_with(" " + version):
		return _end("the title doesn't show version '%s'" % version)
	print("CHECK version=%s" % version)
	await _shot("title")

	_step = "starting a new run"
	_main().title.choose_new_empire()
	while _main() == null or _main().get("creator") == null:
		await get_tree().process_frame
	await _wait(3.0)
	await _shot("creator")
	_main().creator.start()
	while get_node("/root/GameState").on_title:
		await get_tree().process_frame
	await _wait(3.0)
	await _shot("street")

	_step = "walking"
	var player: Node3D = _main()._player
	var from := player.global_position
	Input.action_press("move_forward")
	await _wait(4.0)
	Input.action_release("move_forward")
	var walked := from.distance_to(player.global_position)
	print("CHECK walked %.1f m" % walked)
	if walked < 2.0:
		return _end("the player doesn't walk")
	await _shot("walked")
	var save: String = load("res://scripts/save_game.gd").path
	if not _main().save_run() or not FileAccess.file_exists(save):
		return _end("the run wasn't saved")

	_step = "loading everything in the pack"
	var files := _files("res://")
	var list := FileAccess.open(OS.get_environment("LES_CHECK_LIST"), FileAccess.WRITE)
	if list == null:
		return _end("LES_CHECK_LIST can't be written")
	list.store_string("\n".join(files))
	list.close()
	var loaded := 0
	for f in files:
		var path := f.trim_suffix(".import").trim_suffix(".remap")
		# A script is loaded as the game does, by its .gd: a .gdc on its own is compiled a second time.
		if path.begins_with("res://.godot/") or not (path != f or path.get_extension() in ["gdshader", "gdshaderinc", "res"]):
			continue
		if ResourceLoader.load(path) == null:
			return _end("can't load %s" % path)
		loaded += 1
	print("CHECK loaded %d resources of %d files" % [loaded, files.size()])
	_end("")

func _main() -> Node:
	return get_tree().current_scene

func _wait(secs: float) -> void:
	await get_tree().create_timer(secs).timeout

func _shot(shot_name: String) -> void:
	var folder := OS.get_environment("LES_CHECK_SHOTS")
	if folder == "" or DisplayServer.get_name() == "headless":
		return
	await _wait(3.0)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(folder.path_join(shot_name + ".png"))

func _files(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(dir)
	d.include_hidden = true
	for f in d.get_files():
		out.append(dir.path_join(f))
	for sub in d.get_directories():
		out.append_array(_files(dir.path_join(sub)))
	return out

func _end(why: String) -> void:
	print("CHECK OK" if why == "" else "CHECK FAILED: " + why)
	load("res://scripts/leave.gd").quit(get_tree(), 0 if why == "" else 1)
