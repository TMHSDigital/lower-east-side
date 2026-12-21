extends RefCounted
## A cold Continue: the player is built (its _ready reads GameState's launch defaults)
## before main.gd reads the save, so the inventory must follow GameState.load_save
## (final review, Critical 1). Without that, the saved weapons and rounds were lost.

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
	player.free()
	gs.load_save(keep)
	gs.queued_toast = keep_toast
	gs.dropped_job = keep_dropped
	t._finished.append(GROUP)
