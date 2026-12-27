extends RefCounted
## Closing the game (scripts/leave.gd): nothing sounds any more when the engine shuts down, and every
## way out goes through it.

const GROUP := "leave"
const Leave := preload("res://scripts/leave.gd")

static func run(t: SceneTree) -> void:
	var n := Node3D.new()
	t.root.add_child(n)
	var on := []
	for p in [AudioStreamPlayer.new(), AudioStreamPlayer2D.new(), AudioStreamPlayer3D.new()]:
		p.stream = load("res://assets/sfx/engine.ogg")
		n.add_child(p)
		p.play()
		on.append(p)
	t._check(on.any(func(p): return p.playing), "something sounds")
	Leave.hush(t)
	t._check(on.all(func(p): return not p.playing) and Leave.hush(t) == 0, "nothing sounds after it")
	n.free()
	for f in ["main.gd", "pause_menu.gd", "debug/debug_tools.gd"]:
		var code := FileAccess.get_file_as_string("res://scripts/" + f)
		t._check(code.contains("Leave.quit(get_tree()") and not code.contains("get_tree().quit("), "%s closes the game through it" % f)
	t._finished.append(GROUP)
