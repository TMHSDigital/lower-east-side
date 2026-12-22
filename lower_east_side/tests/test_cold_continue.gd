extends RefCounted
## A cold Continue: the player is built (its _ready reads GameState's launch defaults)
## before main.gd reads the save, so the inventory must follow GameState.load_save
## (final review, Critical 1). Without that, the saved weapons and rounds were lost.
## And the other way round: a run started from nothing starts with nothing, whatever the
## player held in the run before (#97).

const GROUP := "cold_continue"

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var keep: Dictionary = gs.to_save().duplicate(true)
	var keep_toast: String = gs.queued_toast
	var keep_dropped: String = gs.dropped_job
	gs.reset()  # a fresh launch: nothing owned, no weapons
	var player: Node3D = load("res://scripts/player.gd").new()
	t.root.add_child(player)
	player.set_physics_process(false)
	player.set_process(false)
	t._check(player.inventory.melee == "" and player.inventory.gun == "", "the player is built with the launch defaults: fists only")
	gs.load_save({"weapons": ["bat", "handgun"], "ammo": {"handgun": 32}, "cash": 10})
	t._check(player.inventory.melee == "bat" and player.inventory.gun == "handgun" and int(player.inventory.ammo.get("handgun", 0)) == 32,
		"after the save is read, the player holds the saved bat and handgun with 32 rounds (%s)" % [player.inventory.to_save()])
	player.inventory.next()  # the first inventory change writes the inventory back to GameState
	t._check(gs.weapons.has("bat") and gs.weapons.has("handgun") and int(gs.ammo.get("handgun", 0)) == 32,
		"a later inventory change keeps the saved weapons in GameState (%s, %s)" % [gs.weapons, gs.ammo])
	_fresh_run(t, gs, player)
	player.free()
	gs.load_save(keep)
	gs.queued_toast = keep_toast
	gs.dropped_job = keep_dropped
	t._finished.append(GROUP)

## GameState.reset() leaves the player with only fists, however the run is started.
static func _fresh_run(t: SceneTree, gs: Node, player: Node3D) -> void:
	player.inventory.give("bat")
	player.inventory.give("handgun")
	gs.reset()
	t._check(player.inventory.available() == ["fists"] and player.inventory.ammo.is_empty(), "after a reset the player holds only fists (%s)" % [player.inventory.to_save()])
	player.inventory.next()
	t._check(gs.weapons.is_empty() and gs.ammo.is_empty(), "and nothing comes back with the next inventory change (%s, %s)" % [gs.weapons, gs.ammo])
	# Quit to the title, then a new run with no save to read: the next scene's player is
	# built from what the last run left in GameState, and only then does main.gd reset it.
	gs.weapons = ["bat", "handgun"]
	gs.ammo = {"handgun": 20}
	var next: Node3D = load("res://scripts/player.gd").new()
	t.root.add_child(next)
	next.set_physics_process(false)
	next.set_process(false)
	t._check(next.inventory.gun == "handgun", "a player built before the reset takes what GameState still has")
	gs.reset()
	t._check(next.inventory.available() == ["fists"] and gs.weapons.is_empty(), "the reset that starts the new run clears it (%s)" % [next.inventory.to_save()])
	# Continue: load_save() resets first, so the saved weapons must come after that, and
	# be the save's, not what was held.
	next.inventory.give("handgun")
	gs.load_save({"weapons": ["bat"], "ammo": {}})
	t._check(next.inventory.melee == "bat" and next.inventory.gun == "" and gs.weapons == ["bat"], "a loaded run holds what its save has, no more (%s)" % [next.inventory.to_save()])
	next.free()
