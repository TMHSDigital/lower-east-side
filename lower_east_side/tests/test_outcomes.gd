extends RefCounted
## Task 12: what a knockout, a death and a bust cost. Cash 400 on you, 1000 stashed.

const GROUP := "outcomes"
const Outcomes := preload("res://scripts/combat/outcomes.gd")

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.cash, gs.stash, gs.heat, gs.weapons.duplicate(), gs.ammo.duplicate(), gs._bust_grace, gs.busts]
	var downs: Array = []
	var on_down := func(o: StringName): downs.append(o)
	gs.player_downed.connect(on_down)

	_setup(gs, 0.0)
	var r: Dictionary = Outcomes.apply(&"knocked_out", &"rival")
	t._check(gs.cash == 300 and gs.stash == 1000, "a rival's knockout takes 25%% of the cash and not the stash (cash %d, stash %d)" % [gs.cash, gs.stash])
	t._check(r.cash_lost == 100 and not r.weapons_lost and r.respawn == &"here", "knockout: lost 100, keeps weapons, gets up here")
	t._check(gs.weapons == ["bat", "handgun"] and gs.ammo.get("handgun", 0) == 20, "a knockout keeps weapons and ammo")

	_setup(gs, 0.0)
	gs.cash = 403
	Outcomes.apply(&"knocked_out", &"rival")
	t._check(gs.cash == 303, "the knockout share rounds down (403 -> 303, got %d)" % gs.cash)

	_setup(gs, 30.0)  # Noticed: a cop's knockout is only a knockout
	Outcomes.apply(&"knocked_out", &"cop")
	t._check(gs.cash == 300, "a cop's knockout below Wanted is an ordinary knockout")

	_setup(gs, 60.0)  # Wanted
	r = Outcomes.apply(&"knocked_out", &"cop")
	t._check(gs.cash == 200 and gs.stash == 1000 and r.weapons_lost and gs.weapons.is_empty(), "a cop's knockout while Wanted is a bust: half the cash, the weapons, no stash (cash %d)" % gs.cash)
	t._check(downs.back() == &"busted", "that bust reports player_downed(busted)")

	_setup(gs, 0.0)
	r = Outcomes.apply(&"killed", &"rival")
	t._check(gs.cash == 0 and gs.stash == 1000, "a death takes all the cash on you and not the stash")
	t._check(r.cash_lost == 400 and r.weapons_lost and r.respawn == &"nearest_owned_or_safe", "death: all 400, weapons, wake at the nearest owned business or the lockup")
	t._check(gs.weapons.is_empty() and gs.ammo.is_empty(), "death takes every weapon and round")

	_setup(gs, 0.0)
	r = Outcomes.apply(&"busted", &"cop")
	t._check(gs.cash == 200 and gs.stash == 1000 and r.cash_lost == 200 and r.weapons_lost, "a bust takes half the cash, the weapons, and not the stash")
	t._check(gs.weapons.is_empty(), "a bust strips the weapons")

	t._check(downs == [&"knocked_out", &"knocked_out", &"knocked_out", &"busted", &"killed", &"busted"], "every outcome emits player_downed once (%s)" % [downs])

	# A real player: two downings in one frame cost the cash once, and they get back up.
	var player: Node = load("res://scripts/player.gd").new()
	player.respawn_delay = 0.05
	t.root.add_child(player)
	_setup(gs, 0.0)
	downs.clear()
	var rival := Node.new()
	player.health.take(500.0, 0, rival)  # a melee blow: knocked out
	player.health.downed.emit(0, rival)  # a second source in the same frame
	t._check(player.frozen, "a downed player is frozen while on the ground")
	t._check(player.save_spot() == player.global_position, "a knocked-out player wakes where they fell, so a save holds that spot")
	t._check(gs.cash == 300 and gs.to_save().cash == 300, "the cost lands at once, so saving during the fall already has it (cash %d)" % gs.cash)
	var busts0: int = gs.busts
	gs.heat = 80.0
	gs.bust()  # a cop's catch while they lie there
	t._check(gs.busts == busts0 and gs.cash == 300 and downs == [&"knocked_out"], "a cop's catch on a downed player does nothing (busts %d, cash %d, %s)" % [gs.busts, gs.cash, downs])
	gs.heat = 0.0
	await t.create_timer(0.3).timeout
	t._check(gs.cash == 300 and downs == [&"knocked_out"], "two downings in one frame apply once (cash %d, %s)" % [gs.cash, downs])
	t._check(not player.frozen and player.health.hp == 50.0, "after a knockout they get up at half health (hp %s)" % player.health.hp)
	var cop := Node.new()
	cop.add_to_group("cops")
	_setup(gs, 80.0)
	downs.clear()
	player.health.rising = 0.0  # up again
	player.health.take(500.0, 0, cop)
	t._check(downs == [&"busted"] and gs.cash == 200 and not player.frozen, "a Hunted cop knockout is an immediate bust, no fall")
	var again: Dictionary = Outcomes.apply(&"busted", &"cop")  # still in the bust grace
	t._check(not again.applied and again.cash_lost == 0 and not again.weapons_lost and downs == [&"busted"] and gs.cash == 200, "a bust inside the grace takes nothing and reports nothing lost")
	_setup(gs, 0.0)
	downs.clear()
	# Final review, finding 4: a save in the fall keeps the spot they'll wake at.
	var lockup := Node3D.new()
	lockup.add_to_group("safe_spots")
	t.root.add_child(lockup)
	lockup.global_position = Vector3(40.0, 0.0, -30.0)
	var died_at: Vector3 = player.global_position
	player.respawn_delay = 0.2
	var tiles := FakeTiles.new()
	tiles.add_to_group("tiles")
	t.root.add_child(tiles)
	player.health.rising = 0.0  # up again
	player.health.take(500.0, 1, rival)  # a gun: killed
	var woke_at: Vector3 = player.respawn_point()
	t._check(player.save_spot().is_equal_approx(woke_at) and player.save_spot().distance_to(died_at) > 10.0,
		"a save while lying dead holds the respawn spot (%s), not where they died (%s)" % [player.save_spot(), died_at])
	await t.create_timer(0.4).timeout
	t._check(tiles.asked == [Vector2(woke_at.x, woke_at.z)], "the ground where they wake is asked for as they get there (%s)" % [tiles.asked])
	tiles.free()
	t._check(player.save_spot() == player.global_position, "back up, a save holds where they stand")
	lockup.free()
	t._check(gs.cash == 0 and gs.stash == 1000 and downs == [&"killed"] and player.health.hp == 100.0, "a gunshot death leaves nothing on you, full health after")
	player.queue_free()
	rival.free()
	cop.free()

	# The game's own words for a death (final review, finding 7: no lines from other games).
	t._check(Outcomes.banner(&"killed", {}).begins_with("FLATLINED\n"), "a death's banner is the game's own (%s)" % Outcomes.banner(&"killed", {}))
	gs.player_downed.disconnect(on_down)
	gs.cash = saved[0]
	gs.stash = saved[1]
	gs.heat = saved[2]
	gs.weapons = saved[3]
	gs.ammo = saved[4]
	gs._bust_grace = saved[5]
	gs.busts = saved[6]
	t._finished.append(GROUP)

## Stands in for world/tiles.gd: remembers what focus() was asked for.
class FakeTiles extends Node:
	var asked := []

	func focus(xz: Vector2) -> void:
		asked.append(xz)

static func _setup(gs: Node, heat: float) -> void:
	gs.cash = 400
	gs.stash = 1000
	gs.heat = heat
	gs._bust_grace = 0.0
	gs.weapons = ["bat", "handgun"]
	gs.ammo = {"handgun": 20}
