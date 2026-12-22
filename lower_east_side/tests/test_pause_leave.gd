extends RefCounted
## The pause menu's three ways out of a run (New run, Save and quit to title, Save and
## quit): each saves first, once, and when the save fails it stays and asks again.

const GROUP := "pause_leave"
const Strings := preload("res://scripts/ui/strings.gd")

static func run(t: SceneTree) -> void:
	var scene_before := t.current_scene
	var main := _script("extends Node\nvar works := true\nvar saves := 0\nfunc save_run() -> bool:\n\tsaves += 1\n\treturn works\n").new() as Node
	t.root.add_child(main)
	t.current_scene = main
	# The real menu, noting where it would have gone instead of going there.
	var menu := _script("extends \"res://scripts/pause_menu.gd\"\nvar gone := []\nvar kept := true\nfunc _quit_now() -> void:\n\tgone.append(\"quit\")\nfunc _to_title() -> void:\n\tgone.append(\"title\")\nfunc _start_over() -> bool:\n\tgone.append(\"new\" if kept else \"no backup\")\n\treturn kept\n").new() as CanvasLayer
	t.root.add_child(menu)
	await t.process_frame
	for way in [["quit", menu._quit, "pause_quit", 1, "pause_save_failed"], ["title", menu._quit_title, "pause_quit_to_title", 1, "pause_save_failed"],
			["new", menu._new_run, "pause_new_run", 2, "pause_new_run_save_failed"]]:
		_way_out(t, main, menu, way[0], way[1], Strings.t(way[2]), way[3], Strings.t(way[4]))
	# New run with neither a save nor a backup: it says which one failed, and starts nothing.
	menu.open()
	main.works = false
	menu.kept = false
	menu.gone.clear()
	for i in 3:
		menu._new_run.pressed.emit()
	t._check(menu.gone == ["no backup"] and menu.visible and menu._new_run.text == Strings.t("pause_new_run_failed"), "New run without a backup stays too (%s)" % menu._new_run.text)
	_shut(t, menu)
	menu.free()
	t.current_scene = scene_before
	main.free()
	# Nothing to save is not a failed save: a test run, the title, a scene still loading.
	var real: Node = load("res://scripts/main.gd").new()
	for saving in [false, true]:
		real._saving = saving
		t._check(real.save_run(), "with nothing to save, leaving isn't held up (saving %s)" % saving)
	real.free()
	t._finished.append(GROUP)

## One button: `presses` leave the run when the save works. When it doesn't, the last of
## them only says so, and one more leaves.
static func _way_out(t: SceneTree, main: Node, menu: CanvasLayer, where: String, button: Button, label: String, presses: int, failed: String) -> void:
	for works in [true, false]:
		main.works = works
		main.saves = 0
		menu.gone.clear()
		menu.open()
		t._check(menu.visible and button.text == label, "%s: the button starts as \"%s\" (%s)" % [where, label, button.text])
		for i in presses:
			button.pressed.emit()
		t._check(main.saves == 1, "%s: the run is saved once (%d)" % [where, main.saves])
		if works:
			t._check(menu.gone == [where], "%s: a run that saved is left (%s)" % [where, menu.gone])
			_shut(t, menu)
			continue
		t._check(menu.gone.is_empty() and menu.visible and t.paused and button.text == failed, "%s: a failed save stays in the menu and asks (%s, \"%s\")" % [where, menu.gone, button.text])
		_shut(t, menu)
		menu.open()
		t._check(button.text == label, "%s: opening the menu again starts over (%s)" % [where, button.text])
		for i in presses:
			button.pressed.emit()
		t._check(menu.gone.is_empty(), "%s: so it asks again" % where)
		button.pressed.emit()
		t._check(menu.gone == [where], "%s: pressing again leaves without a save (%s)" % [where, menu.gone])
		_shut(t, menu)

## Puts the game back in play, also after a way out, which a scene reload would end.
static func _shut(t: SceneTree, menu: CanvasLayer) -> void:
	menu.visible = false
	t.paused = false

static func _script(source: String) -> GDScript:
	var s := GDScript.new()
	s.source_code = source
	s.reload()
	return s
