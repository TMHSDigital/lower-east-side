extends RefCounted
## Task 25: business upgrades, the ledger and the turf heat perk. Level 2 costs half the
## purchase price (0.3 of it at the laundromat and the pizzeria) and gives a register x1.5 and income x1.25; level 3 costs the full
## price and makes laying low cool heat x6 instead of x4, keeping level 2's numbers.
## Upgrades are paid from cash on you, then the stash; one level at a time, never past
## 3; the level saves. The ledger's rows come from a snapshot with no UI. A hustle in a
## zone you hold draws 0.75 of its heat (break-ins, pickpocketing and a mark's shout,
## tags, the card game, street dice); gunfire and car theft don't get the cut.

const GROUP := "upgrades"
const BusinessCatalog := preload("res://scripts/catalog/businesses.gd")
const Ledger := preload("res://scripts/ui/ledger.gd")
const StreetRules := preload("res://scripts/street_rules.gd")
const RoadGrid := preload("res://scripts/road_grid.gd")
const Zones := preload("res://scripts/world/zones.gd")
const Turf := preload("res://scripts/world/turf.gd")

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := {"cash": gs.cash, "stash": gs.stash, "owned": gs.owned.duplicate(), "levels": gs.business_levels.duplicate(),
		"bills": gs.bills.duplicate(true), "rep": gs.rep, "heat": gs.heat, "goal": gs.milestones.duplicate(), "turf": gs.turf.duplicate(true),
		"protection": gs.protection.duplicate(), "scale": gs.heat_scale,
		"won": gs.hands_won, "lost": gs.hands_lost}

	# Prices and numbers, from the catalog.
	t._check(BusinessCatalog.MAX_LEVEL == 3, "businesses go up to level 3")
	t._check(BusinessCatalog.upgrade_price(600, 2) == 300 and BusinessCatalog.upgrade_price(600, 3) == 600,
		"the bodega's level 2 costs $300 (half of $600) and level 3 $600")
	for want in [["bodega", 300, 600], ["laundromat", 450, 1500], ["pizzeria", 750, 2500]]:
		var shop: Node3D = load("res://scripts/business.gd").new()
		shop.configure(want[0])
		var costs := [shop.upgrade_cost()]
		shop.level = 2
		costs.append(shop.upgrade_cost())
		t._check(costs == [want[1], want[2]], "the %s's levels cost $%d and $%d (%s)" % (want + [costs]))
		shop.free()
	t._check(BusinessCatalog.upgrade_price(600, 4) == -1 and BusinessCatalog.upgrade_price(600, 1) == -1, "no level 4 (or 1) to buy")
	t._check(BusinessCatalog.cap_at(400, 1) == 400 and BusinessCatalog.cap_at(400, 2) == 600 and BusinessCatalog.cap_at(400, 3) == 600,
		"the register cap is x1.5 from level 2, and level 3 keeps it")
	t._check(BusinessCatalog.income_at(40, 1) == 40 and BusinessCatalog.income_at(40, 2) == 50 and BusinessCatalog.income_at(40, 3) == 50,
		"income is x1.25 from level 2, and level 3 keeps it")
	t._check(BusinessCatalog.lay_low_factor(1) == 4.0 and BusinessCatalog.lay_low_factor(2) == 4.0 and BusinessCatalog.lay_low_factor(3) == 6.0,
		"laying low cools x4 at levels 1 and 2, x6 at level 3")

	# A bodega, bought, then upgraded step by step.
	var biz: Node3D = load("res://scripts/business.gd").new()
	biz.configure("bodega")
	t.root.add_child(biz)
	gs.owned = {}
	gs.business_levels = {}
	gs.cash = 1000
	gs.stash = 0
	t._check(not biz.upgrade() and gs.cash == 1000, "a business you don't own can't be upgraded")
	t._check(not biz.can_hold_use(), "holding use at a business for sale does nothing (no upgrade straight after buying)")
	biz.use(null)
	t._check(biz.owned and biz.level == 1 and gs.cash == 400, "bought at level 1")
	t._check(biz.can_hold_use() and "Level 2 for $300" in biz.upgrade_line(), "the prompt offers level 2 for $300: %s" % biz.upgrade_line())
	t._check("register x1.5, income x1.25" in biz.upgrade_line(), "and says what it does")
	var lay1: float = biz.lay_low_rate()
	t._check(is_equal_approx(lay1, gs.HEAT_DECAY_PER_SEC * 4.0) and is_equal_approx(lay1, biz.LAY_LOW_RATE), "level 1 lays low at 4x")

	# Can't afford: cash 100 and stash 150 don't make 300; nothing is taken.
	gs.cash = 100
	gs.stash = 150
	t._check(not biz.upgrade() and biz.level == 1 and gs.cash == 100 and gs.stash == 150, "an upgrade you can't afford takes nothing")
	t._check("You have $250" in biz.upgrade_line(), "the prompt says you can't afford it: %s" % biz.upgrade_line())

	# Cash first, then the stash.
	gs.stash = 250
	var rep0: int = gs.rep
	t._check(biz.upgrade() and biz.level == 2 and gs.cash == 0 and gs.stash == 50, "level 2 is paid from cash on you, then the stash (cash %d, stash %d)" % [gs.cash, gs.stash])
	t._check(gs.business_levels.get("bodega") == 2, "the level is kept in GameState.business_levels")
	t._check(gs.rep == rep0 + int(gs.RepCatalog.GAINS[&"business"]), "an upgrade is a business milestone for rep")
	t._check(biz.register_cap == 600 and biz.income == 18, "level 2: cap $400 -> $600, income $14 -> $18 a tick (%d, %d)" % [biz.register_cap, biz.income])
	t._check(biz.income_per_minute() == 54, "income per minute, after upkeep, follows the level (%d)" % biz.income_per_minute())
	t._check(is_equal_approx(biz.lay_low_rate(), lay1), "level 2 doesn't change laying low")
	t._check("LV 2" in biz.label.text, "the title shows the level: %s" % biz.label.text)
	t._check(biz._front_sign != null and biz._front_sign.modulate == biz.SIGN_TINTS[2], "the storefront sign takes the level 2 colour")
	biz.register = 0
	for i in 40:
		biz._process(biz.tick)
	t._check(biz.register == 600, "the bigger register fills to $600 (%d)" % biz.register)

	gs.cash = 599
	gs.stash = 0
	t._check(not biz.upgrade() and biz.level == 2, "level 3 at $600 is out of reach with $599")
	gs.cash = 650
	t._check(biz.upgrade() and biz.level == 3 and gs.cash == 50, "level 3 costs the full purchase price")
	t._check(biz.register_cap == 600 and biz.income == 18, "level 3 keeps level 2's cap and income")
	t._check(is_equal_approx(biz.lay_low_rate(), gs.HEAT_DECAY_PER_SEC * 6.0), "level 3 lays low at 6x (%.1f)" % biz.lay_low_rate())
	gs.heat = 60.0
	t._check(biz.lay_low(1.0, Vector3.ZERO, []) and is_equal_approx(gs.heat, 60.0 - 7.2), "a second laying low at level 3 takes 7.2 heat (%.1f)" % gs.heat)
	gs.cash = 99999
	t._check(not biz.upgrade() and biz.level == 3 and gs.cash == 99999, "no level past 3, and nothing charged")
	t._check(not biz.can_hold_use() and "fully upgraded" in biz.upgrade_line(), "the prompt says it is fully upgraded")

	# Save round trip: the level comes back from the save, and so do its numbers.
	var a: Node = load("res://scripts/game_state.gd").new()
	a.business_levels = {"bodega": 3, "laundromat": 2}
	var b: Node = load("res://scripts/game_state.gd").new()
	b.load_save(JSON.parse_string(JSON.stringify(a.to_save())))
	t._check(b.business_levels == {"bodega": 3, "laundromat": 2}, "business levels round-trip through the save (%s)" % [b.business_levels])
	a.free()
	b.free()
	gs.business_levels = {"bodega": 2}
	biz.restore(true, 9999)
	t._check(biz.level == 2 and biz.register_cap == 600 and biz.register == 600, "restoring puts the saved level back before the register (%d, %d)" % [biz.level, biz.register])
	gs.business_levels = {"bodega": 7}
	biz.restore(true, 0)
	t._check(biz.level == 3, "a saved level past the top is held at 3")
	biz.restore(false, 0)
	t._check(biz.level == 1 and biz.register_cap == 400, "a business restored as not owned is level 1")

	# The ledger: rows from a snapshot.
	var none := Ledger.rows({"businesses": [], "zones": [], "cash": 12, "stash": 0})
	t._check(none[0].kind == &"note" and none[0].cells[0] == Ledger.NOTHING_OWNED, "with nothing owned, the ledger says so")
	t._check(_cells(none, "Cash on you") == ["Cash on you", "", "", "$12"], "the totals still show the cash on you")
	var snap := {"businesses": [{"id": "bodega", "name": "Tres Lunas Grocery", "level": 2, "per_min": 54, "register": 120, "cap": 600, "owed": 0},
			{"id": "laundromat", "name": "Bluebird Laundromat", "level": 1, "per_min": 75, "register": 0, "cap": 1000, "owed": 72}],
		"zones": [{"id": "z3", "name": "Orchard St", "control": 100.0, "push_left": -1.0},
			{"id": "z7", "name": "", "control": 62.4, "push_left": 65.2}],
		"protection": 135, "protection_per_min": 12, "cash": 250, "stash": 900}
	var r := Ledger.rows(snap)
	t._check(_cells(r, "Tres Lunas Grocery") == ["Tres Lunas Grocery", "2 of 3", "$54/min", "$120 of $600"], "a business row: level, income a minute after upkeep, register (%s)" % [_cells(r, "Tres Lunas Grocery")])
	t._check(_cells(r, "Bluebird Laundromat") == ["Bluebird Laundromat", "1 of 3", "$75/min", "$0 of $1000"], "every business you own has a row")
	var owing := r.filter(func(x): return x.cells[0] == Ledger.OWED)
	t._check(owing.size() == 1 and owing[0].cells[3] == "$72" and r.find(owing[0]) == r.find_custom(func(x): return x.cells[0] == "Bluebird Laundromat") + 1,
		"upkeep owed has its own line under the business that owes it, and no other (%s)" % [owing])
	t._check(_cells(r, "Orchard St") == ["Orchard St", "100", "none", ""], "a zone you hold: its street, no code, its control, no push (%s)" % [_cells(r, "Orchard St")])
	var twins := [{"id": "a", "name": "Hester Street", "corner": "Allen Street", "x": 1.0}, {"id": "b", "name": "Hester Street", "corner": "Allen Street", "x": 5.0},
		{"id": "c", "name": "Hester Street", "corner": "Essex Street", "x": 9.0}, {"id": "d", "name": "Pike Street", "corner": "Cherry Street", "x": 9.0}]
	t._check(twins.map(func(z): return Ledger.zone_name(z, twins)) == ["Hester Street at Allen Street, west", "Hester Street at Allen Street, east",
		"Hester Street at Essex Street", "Pike Street"], "two zones on one street are told apart by the corner")
	t._check(_cells(r, "A block") == ["A block", "62", "1:06 left", ""], "a zone under a push: its control and the time left (%s)" % [_cells(r, "A block")])
	t._check(_cells(r, "Protection waiting")[3] == "$135", "protection money waiting")
	t._check(_cells(r, "Stash")[3] == "$900" and _cells(r, "Cash on you")[3] == "$250", "totals: the cash on you and the stash")
	t._check(_cells(r, "Income after upkeep")[3] == "$141/min", "total income: businesses and protection a minute (%s)" % [_cells(r, "Income after upkeep")])
	var only_turf := Ledger.rows({"businesses": [], "zones": [{"id": "z1", "name": "", "control": 100.0, "push_left": -1.0}]})
	t._check(_has_note(only_turf, Ledger.NO_BUSINESS) and not _has_note(only_turf, Ledger.NOTHING_OWNED), "turf but no business: a plain line for the businesses")
	var only_biz := Ledger.rows({"businesses": snap.businesses, "zones": []})
	t._check(_has_note(only_biz, Ledger.NO_TURF), "a business but no turf: a plain line for the turf")
	t._check(Ledger.clock(65.2) == "1:06" and Ledger.clock(0.0) == "0:00", "push time reads m:ss")

	# The snapshot reads the game: the upgraded bodega and a zone you hold.
	gs.business_levels = {"bodega": 2}
	biz.restore(true, 75)
	gs.turf = {"zq": {"owner": "player", "control": 100.0, "biz": []}, "zr": {"owner": "vesper", "control": 20.0, "biz": []}}
	gs.protection = {"zq": 45}
	gs.cash = 10
	gs.stash = 20
	var live := Ledger.snapshot(t)
	t._check(live.businesses.size() == 1 and live.businesses[0].level == 2 and live.businesses[0].per_min == 54 and live.businesses[0].register == 75,
		"the snapshot has the owned bodega at its level (%s)" % [live.businesses])
	t._check(live.zones.size() == 1 and live.zones[0].id == "zq" and live.protection == 45 and live.protection_per_min == 6,
		"the snapshot has only the zone you hold, its protection waiting and rate")
	t._check(live.cash == 10 and live.stash == 20, "the snapshot has the cash and the stash")
	var shown: VBoxContainer = Ledger.new()
	shown.show_rows(Ledger.rows(live))
	t._check(shown.get_child_count() == Ledger.rows(live).size(), "the ledger tab puts one line on screen per row")
	shown.free()
	biz.free()

	# The pause menu has the ledger as a second tab.
	var menu: CanvasLayer = load("res://scripts/pause_menu.gd").new()
	menu._build()
	t._check(menu.ledger != null and not menu.ledger.visible and menu._box.visible, "the pause menu opens on the menu tab")
	menu.show_ledger()
	t._check(menu.ledger.visible and not menu._box.visible and menu.ledger.get_child_count() > 0, "the ledger tab shows the ledger instead")
	t._check(menu._ledger_tab.button_pressed and not menu._menu_tab.button_pressed, "only the ledger tab reads as open")
	menu.show_menu()
	t._check(menu._box.visible and not menu.ledger.visible, "and back")
	t._check(menu._menu_tab.button_pressed and not menu._ledger_tab.button_pressed, "only the menu tab reads as open")
	menu.free()

	# The turf heat perk: hustle heat in a zone you hold is x0.75; elsewhere, or for
	# gunfire and car theft, it is all there.
	t._check(StreetRules.HELD_ZONE_HUSTLE_HEAT == 0.75, "the held-zone hustle heat factor is 0.75")
	var g := RoadGrid.new()
	for k in 6:
		var c := k * 100.0
		g.segs.append([Vector2(c, -50.0), Vector2(c, 550.0), 6.0])
		g.segs.append([Vector2(-50.0, c), Vector2(550.0, c), 6.0])
	g.build()
	var z := Zones.new()
	z.build(g, Rect2(0, 0, 500, 500))
	gs.turf = {}
	var turf := Turf.new()
	t.root.add_child(turf)
	turf.setup(z, Vector2(50, 50))
	var mine := z.zone_at(Vector2(150, 150))
	var theirs := z.zone_at(Vector2(450, 450))
	gs.turf[mine].owner = "player"
	gs.turf[mine].control = 100.0
	gs.turf[theirs].owner = ""
	var in_mine := Vector3(150, 0, 150)
	var outside := Vector3(450, 0, 450)
	var has_player: bool = t.get_first_node_in_group("player") != null
	t._check(not has_player, "no player in the test tree, so the crime's own spot is where the player stands")
	t._check(StreetRules.hustle_heat_factor(t, in_mine) == 0.75 and StreetRules.hustle_heat_factor(t, outside) == 1.0,
		"the factor is 0.75 in your zone and 1 elsewhere")
	gs.heat_scale = 1.0
	gs.heat = 0.0
	StreetRules.crime(t, in_mine, 10.0, 0.0, 0.0)
	t._check(is_equal_approx(gs.heat, 7.5), "a hustle in your zone draws 7.5 of its 10 heat (%.2f)" % gs.heat)
	gs.heat = 0.0
	StreetRules.crime(t, outside, 10.0, 0.0, 0.0)
	t._check(is_equal_approx(gs.heat, 10.0), "the same hustle elsewhere draws all 10 (%.2f)" % gs.heat)
	gs.heat = 0.0
	StreetRules.gunfire(t, in_mine)
	t._check(is_equal_approx(gs.heat, StreetRules.GUNFIRE_HEAT), "gunfire in your zone is not cut (%.1f)" % gs.heat)
	gs.heat = 0.0
	gs.add_heat_event(&"car_theft")
	t._check(is_equal_approx(gs.heat, 18.0), "car theft is not cut (%.1f)" % gs.heat)
	# The hustles that add heat outside crime(): the card game, street dice and a
	# pickpocket's mark shouting. Each is cut in your zone and whole elsewhere.
	for spot in [[in_mine, 0.75, "in your zone"], [outside, 1.0, "elsewhere"]]:
		var at: Vector3 = spot[0]
		var share: float = spot[1]
		var where: String = spot[2]
		var cards: Node3D = load("res://scripts/card_table.gd").new()
		cards.position = at
		t.root.add_child(cards)
		gs.heat = 0.0
		cards.settle_hand(true, false)
		t._check(is_equal_approx(gs.heat, cards.HEAT_WIN * share), "a card game won %s draws %.2f heat (%.2f)" % [where, cards.HEAT_WIN * share, gs.heat])
		gs.heat = 0.0
		gs._bust_grace = 0.0  # a lost hand right after a bust isn't counted
		cards.settle_hand(false, false)
		t._check(is_equal_approx(gs.heat, cards.HEAT_LOSE * share), "a card game lost %s draws %.2f heat (%.2f)" % [where, cards.HEAT_LOSE * share, gs.heat])
		cards.free()
		var dice: Node3D = load("res://scripts/street_dice.gd").new()
		dice.position = at
		t.root.add_child(dice)
		gs.heat = 0.0
		gs.cash = 100
		dice._settle(null, {"win": true, "stake": 25})
		t._check(is_equal_approx(gs.heat, dice.HEAT * share), "a game of dice %s draws %.2f heat (%.2f)" % [where, dice.HEAT * share, gs.heat])
		dice.free()
		var pick: Node3D = load("res://scripts/pickpocket.gd").new()
		pick.position = at
		t.root.add_child(pick)
		gs.heat = 0.0
		pick.shout(false)
		t._check(is_equal_approx(gs.heat, pick.NOTICED_HEAT * share), "a mark's shout %s draws %.2f heat (%.2f)" % [where, pick.NOTICED_HEAT * share, gs.heat])
		gs.heat = 0.0
		pick.shout(true)
		t._check(is_equal_approx(gs.heat, (pick.NOTICED_HEAT + pick.COP_HEAT) * share),
			"a shout a cop hears %s draws %.2f heat (%.2f)" % [where, (pick.NOTICED_HEAT + pick.COP_HEAT) * share, gs.heat])
		pick.free()
	turf.free()
	t._check(StreetRules.hustle_heat_factor(t, in_mine) == 1.0, "with no turf, hustles draw all their heat")

	gs.cash = saved.cash
	gs.stash = saved.stash
	gs.owned = saved.owned
	gs.bills = saved.bills
	gs.business_levels = saved.levels
	gs.rep = saved.rep
	gs.heat = saved.heat
	gs.milestones = saved.goal
	gs.turf = saved.turf
	gs.protection = saved.protection
	gs.heat_scale = saved.scale
	gs.hands_won = saved.won
	gs.hands_lost = saved.lost
	t._finished.append(GROUP)

## The cells of the first row whose name cell is `name`, or [].
static func _cells(rows: Array, name: String) -> Array:
	for r in rows:
		if r.cells.size() > 0 and r.cells[0] == name:
			return r.cells
	return []

static func _has_note(rows: Array, text: String) -> bool:
	return rows.any(func(r): return r.kind == &"note" and r.cells[0] == text)
