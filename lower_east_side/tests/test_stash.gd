extends RefCounted
## Task 10: the stash. Money banked at a business you own or the lockup is out of
## reach of busts; the goal counts cash and stash together.

const GROUP := "stash"

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var Places = load("res://scripts/catalog/places.gd")
	var saved := [gs.cash, gs.stash, gs.owned.duplicate(), gs.milestones.duplicate(), gs.heat, gs._bust_grace, gs.busts]

	gs.cash = 500
	gs.stash = 100
	gs.deposit(300)
	t._check(gs.cash == 200 and gs.stash == 400, "deposit moves the exact amount (cash %d, stash %d)" % [gs.cash, gs.stash])
	gs.deposit(9999)
	t._check(gs.cash == 0 and gs.stash == 600, "depositing more than you carry moves only what you carry")
	gs.deposit(-50)
	t._check(gs.cash == 0 and gs.stash == 600, "a negative deposit moves nothing")
	gs.withdraw(250)
	t._check(gs.cash == 250 and gs.stash == 350, "withdraw moves the exact amount back")
	gs.withdraw(9999)
	t._check(gs.cash == 600 and gs.stash == 0, "withdrawing more than is stashed takes it all")
	t._check(gs.cash_total() == 600, "cash_total adds cash and stash")

	# A bust takes half of the cash on you and none of the stash.
	gs._bust_grace = 0.0
	gs.cash = 400
	gs.stash = 1000
	gs.bust()
	t._check(gs.cash == 200 and gs.stash == 1000, "a bust takes half the cash on you and none of the stash (cash %d, stash %d)" % [gs.cash, gs.stash])

	# Paying: stash only at an owned business.
	gs.cash = 100
	gs.stash = 500
	t._check(not gs.spend_anywhere(300, false) and gs.cash == 100 and gs.stash == 500, "away from an owned business the stash can't pay")
	t._check(gs.spend_anywhere(60, false) and gs.cash == 40 and gs.stash == 500, "cash on you pays first")
	t._check(gs.spend_anywhere(300, true) and gs.cash == 0 and gs.stash == 240, "at an owned business cash goes first, then the stash (cash %d, stash %d)" % [gs.cash, gs.stash])
	t._check(not gs.spend_anywhere(241, true) and gs.stash == 240, "too little in both takes nothing")

	# The "established" milestone (the old goal) counts both.
	gs.milestones = ["first_business"]
	gs.owned = {"bodega": true}
	gs.cash = 1200
	gs.stash = 0
	gs.check_milestones()
	t._check(not gs.reached("established"), "$1,200 alone is short of established")
	gs.stash = gs.GOAL_CASH - 1200
	gs.check_milestones()
	t._check(gs.reached("established"), "cash plus stash reaching $2,000 makes you established")

	# The lockup is a place of its own, appended so no other place moves.
	var spec: Dictionary = Places.by_id("safe_spot")
	t._check(not spec.is_empty() and spec.kind == "safe" and spec.max_d <= 150.0, "the lockup is a place within 150 m of the start")
	var ids: Array = Places.ALL.map(func(p): return p.id)
	t._check(ids.has("safe_spot") and ids.find("safe_spot") > ids.find("courier"), "the lockup is a place, after the ones before it, so none of them move")

	var Player = load("res://scripts/player.gd")
	var SafeSpot = load("res://scripts/world/safe_spot.gd")
	gs.cash = 0
	gs.stash = 0
	t._check(SafeSpot.stash_lines() == "", "nothing to stash or take out: no stash lines")
	gs.cash = 70
	t._check(SafeSpot.stash_lines().contains("Stash $70"), "the prompt offers to stash the cash on you")
	gs.stash = 30
	t._check(SafeSpot.stash_lines().contains("Hold") and SafeSpot.stash_lines().contains("$30"), "the prompt says how to take the stash out")
	t._check(Player.HOLD_TO_WITHDRAW == 0.6, "withdrawing takes a 0.6 s hold")

	gs.cash = saved[0]
	gs.stash = saved[1]
	gs.owned = saved[2]
	gs.milestones = saved[3]
	gs.heat = saved[4]
	gs._bust_grace = saved[5]
	gs.busts = saved[6]
	t._finished.append(GROUP)
