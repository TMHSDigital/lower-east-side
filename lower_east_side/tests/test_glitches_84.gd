extends RefCounted
## Two small robustness fixes (#84): falling out of the world puts the player back
## where they last stood, not at the map origin (which can be inside a building), and
## a burst of toasts never stacks more than a few lines.

const GROUP := "glitches_84"

static func run(t: SceneTree) -> void:
	var p: CharacterBody3D = load("res://scripts/player.gd").new()
	t.root.add_child(p)
	p.last_ground = Vector3(40, 0.2, -25)
	p.global_position = Vector3(40, -30, -25)
	p._physics_process(1.0 / 60.0)
	t._check(p.global_position.distance_to(Vector3(40, 0.7, -25)) < 0.01,
		"a fall puts the player back where they last stood (%s)" % p.global_position)
	p.free()
	var was := t.root.size
	t.root.size = Vector2i(1600, 900)  # a lower screen has room for fewer
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	t.root.add_child(hud)
	for i in 9:
		hud.show_toast("Toast number %d" % i)
	var live: Array = hud.toast_box.get_children().filter(func(c): return not c.is_queued_for_deletion())
	t._check(live.size() == hud.MAX_TOASTS, "a burst of 9 toasts shows only the newest %d (%d)" % [hud.MAX_TOASTS, live.size()])
	t._check(live[-1].text == "Toast number 8", "the newest toast is kept")
	# A notice that stays up to be read isn't pushed out by the burst after it.
	hud.show_toast("Read this", 9.0)
	for i in 9:
		hud.show_toast("Later toast %d" % i)
	live = hud.toast_box.get_children().filter(func(c): return not c.is_queued_for_deletion())
	t._check(live.size() == hud.MAX_TOASTS and live[0].text == "Read this" and live[-1].text == "Later toast 8",
		"a longer notice outlasts a burst (%s)" % [live.map(func(c): return c.text)])
	hud.free()
	t.root.size = was
	t._finished.append(GROUP)
