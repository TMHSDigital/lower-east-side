extends RefCounted
## Closes the game. Whatever still sounds is stopped first and the audio thread gets a moment to let
## go of it: a sound cut off by the end of the program keeps its file, which the engine then reports
## as an error ("resources still in use at exit").

const MOMENT := 250  # milliseconds

static func quit(tree: SceneTree, code := 0) -> void:
	tree.paused = true
	var from := Time.get_ticks_msec()
	while Time.get_ticks_msec() - from < MOMENT:
		hush(tree)
		await tree.process_frame
	tree.quit(code)

## Stops every sound there is, and returns how many there were.
static func hush(tree: SceneTree) -> int:
	var n := 0
	for kind in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		for p in tree.root.find_children("*", kind, true, false):
			if p.playing:
				p.stop()
				n += 1
	return n
