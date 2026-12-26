extends RefCounted
## Daily upkeep (scripts/world/upkeep.gd): what a business's day costs, that it comes out
## of the register and never out of the cash on you or the stash, that a short register
## owes at most one day, which the next income pays off first, and that a day is billed
## once however the clock got there and never on the title or while paused. Also what a
## save with no usable bill gets, and protection's rate, which every zone shares.

const GROUP := "upkeep"
const Upkeep := preload("res://scripts/world/upkeep.gd")
const Protection := preload("res://scripts/world/protection_point.gd")
const BusinessCatalog := preload("res://scripts/catalog/businesses.gd")
const DayNight := preload("res://scripts/day_night.gd")
const Ledger := preload("res://scripts/ui/ledger.gd")
const DAY := DayNight.CYCLE
const KEPT := ["cash", "stash", "owned", "bills", "business_levels", "elapsed", "on_title", "rep", "heat",
	"milestones", "turf", "protection", "quiet_milestones"]

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := {}
	for k in KEPT:
		saved[k] = gs.get(k).duplicate(true) if gs.get(k) is Dictionary or gs.get(k) is Array else gs.get(k)
	gs.quiet_milestones = true
	_rules(t)
	_protection(t, gs)
	_business(t, gs)
	_saves(t, gs)
	await _days(t, gs)
	await _notice(t)
	for k in saved:
		gs.set(k, saved[k])
	t._finished.append(GROUP)

static func _rules(t: SceneTree) -> void:
	t._check(Upkeep.bill(14, 15.0) == 112, "a quarter of the bodega's $448 day")
	t._check(Upkeep.bill(25, 15.0) == 200 and Upkeep.bill(42, 15.0) == 336, "$200 for the laundromat, $336 for the pizzeria")
	t._check(Upkeep.bill(18, 15.0) == 144, "and it goes up with the level")
	t._check(Upkeep.bill(14, 0.0) == 0, "no tick, no bill")
	t._check(Upkeep.settle(300, 0, 112) == {"register": 188, "owed": 0}, "paid from the register")
	t._check(Upkeep.settle(40, 0, 112) == {"register": 0, "owed": 72}, "short: the rest is owed")
	t._check(Upkeep.settle(0, 72, 112) == {"register": 0, "owed": 112}, "never more than one day owed")
	t._check(Upkeep.settle(300, 72, 112) == {"register": 116, "owed": 0}, "what was owed is paid with the day's bill")
	t._check(Upkeep.pay_from_income(10, 14) == {"owed": 0, "kept": 4}, "income pays the debt first")
	t._check(Upkeep.pay_from_income(72, 14) == {"owed": 58, "kept": 0}, "all of it, while the debt is bigger")
	t._check(Upkeep.pay_from_income(0, 14) == {"owed": 0, "kept": 14}, "with nothing owed it is all kept")
	t._check(Upkeep.net_per_minute(14, 15.0) == 42.0, "the bodega nets $42 a minute")
	t._check(Upkeep.net_per_minute(25, 15.0) == 75.0 and Upkeep.net_per_minute(42, 15.0) == 126.0, "the laundromat $75 and the pizzeria $126")
	t._check(Upkeep.day(0.0) == 0 and Upkeep.day(DAY - 0.1) == 0 and Upkeep.day(DAY) == 1, "a day is one turn of the clock")
	t._check(Upkeep.toast_text(300, 0) == "Upkeep: $300 paid" and Upkeep.toast_text(40, 72) == "Upkeep: $40 paid, $72 owed", "the daily line")

static func _protection(t: SceneTree, gs: Node) -> void:
	t._check(Protection.rate_for(4) * 4 == 24.0 and Protection.rate_for(50) * 50 <= 70.01, "protection tops out at $70")
	t._check(Protection.rate_for(1) == 6.0 and Protection.rate_for(0) == 6.0 and Protection.rate_for(-1) == 6.0, "no zones is safe")
	t._check(Protection.CAP == 60, "a point holds $60")
	gs.protection = {}
	var pp := Protection.new()
	pp.zone_id = "zt"
	t.root.add_child(pp)
	# An hour in frames, collected as it fills: every dollar arrives, whatever the rate.
	for held in [1, 13, 50]:
		pp.zones_held = held
		pp.register = 0
		pp._part = 0.0
		var got := 0
		for i in 60 * 60 * 60:
			pp.fill(1.0 / 60.0)
			if pp.register >= 50:
				got += pp.register
				pp.register = 0
		got += pp.register
		var want: float = Protection.rate_for(held) * 60.0
		t._check(got == floori(want + 0.001), "an hour in small steps with %d zones pays $%d ($%.2f)" % [held, got, want])
	# A change in how many zones are held counts from the next step.
	pp.register = 0
	pp._part = 0.0
	pp.zones_held = 1
	pp.fill(60.0)
	pp.zones_held = 35
	pp.fill(60.0)
	t._check(pp.register == 8, "$6 a minute alone, then $2 as one of 35 (%d)" % pp.register)
	pp.fill(100000.0)
	t._check(pp.register == 60, "it stops at the cap (%d)" % pp.register)
	# An old save can hold more than the cap: it is kept, and doesn't grow.
	gs.protection = {"zt": 120}
	pp.fill(600.0)
	t._check(pp.register == 120 and gs.protection.zt == 120, "what an old save holds over the cap stays (%d)" % pp.register)
	var cash0: int = gs.cash
	pp.use(null)
	t._check(gs.cash == cash0 + 120 and pp.register == 0, "and is collected in full")
	pp.fill(9.0)
	t._check(pp.register == 0, "a full point hasn't been saving up more")
	pp.free()

## A bodega bought, short at the end of its day, then earning its way out of debt.
static func _business(t: SceneTree, gs: Node) -> void:
	gs.on_title = false
	gs.bills = {}
	gs.owned = {}
	gs.business_levels = {}
	gs.heat = 0.0
	gs.elapsed = 2.5 * DAY
	gs.cash = 600
	gs.stash = 500
	var biz := _place(t, "bodega")
	t._check("$42 a minute after upkeep" in biz.prompt(null), "the door says what it makes before you buy: %s" % biz.prompt(null))
	biz.use(null)
	t._check(gs.bills == {"bodega": {"owed": 0, "day": 3}}, "bought on day 2, the first bill is settled through day 3 (%s)" % [gs.bills])
	var up := _collector(t)
	biz.register = 300
	gs.elapsed = 3.9 * DAY
	up.charge()
	t._check(biz.register == 300, "no bill before a full day")
	gs.elapsed = 4.0 * DAY
	up.charge()
	t._check(biz.register == 188 and gs.bills.bodega == {"owed": 0, "day": 4}, "then the first one (%d)" % biz.register)
	biz.register = 40
	gs.elapsed = 5.0 * DAY
	up.charge()
	t._check(biz.register == 0 and biz.upkeep_owed() == 72, "a short register is emptied and the rest owed")
	t._check("$72 upkeep owed" in biz.prompt(null), "the prompt says so: %s" % biz.prompt(null))
	var snap := Ledger.snapshot(t)
	t._check(snap.businesses.size() == 1 and snap.businesses[0].per_min == 42 and snap.businesses[0].owed == 72, "so does the ledger's snapshot (%s)" % [snap.businesses])
	for i in 5:
		biz._process(biz.tick)
	t._check(biz.register == 0 and biz.upkeep_owed() == 2, "five ticks of $14 go to the debt (%d)" % biz.upkeep_owed())
	biz._process(biz.tick)
	t._check(biz.register == 12 and biz.upkeep_owed() == 0, "the sixth clears it and keeps the rest (%d)" % biz.register)
	t._check(not "owed" in biz.prompt(null) and "$42 a minute after upkeep" in biz.prompt(null), "and the prompt drops it")
	t._check(gs.cash == 0 and gs.stash == 500, "none of it touched the cash on you or the stash")
	# Frames don't add up to a tick exactly: what is over carries on.
	biz.register = 0
	biz._t = 0.0
	for i in 1000:
		biz._process(0.7)
	t._check(biz.register == 400 and biz._t < biz.tick, "a long wait fills the register to its cap")
	biz.register = 0
	biz._t = 0.0
	for i in 400:
		biz._process(0.7)  # 280 s, 18 ticks and a bit
	t._check(biz.register == 18 * 14, "uneven frames lose no income (%d)" % biz.register)
	up.free()
	biz.free()

## What a save's bills come back as.
static func _saves(t: SceneTree, gs: Node) -> void:
	gs.elapsed = 6.5 * DAY
	gs.business_levels = {}
	var up := _collector(t)
	var biz := _place(t, "bodega")
	for bills in [{}, {"bodega": 5}, {"bodega": {}}, {"bodega": {"owed": 50}}, {"bodega": {"owed": 50, "day": "today"}},
			{"bodega": {"owed": 50, "day": 1e300}}, {"bodega": {"owed": 50, "day": 400}}, {"bodega": {"owed": 50, "day": -3}}]:
		gs.bills = gs.saved_bills(bills)
		biz.restore(true, 300)
		up.charge()
		t._check(biz.register == 300 and gs.bills == {"bodega": {"owed": 0, "day": 6}},
			"a save with bills %s is settled up to today, nothing owed (%d, %s)" % [bills, biz.register, gs.bills])
	gs.bills = gs.saved_bills({"bodega": {"owed": 72.0, "day": 6.0}})
	biz.restore(true, 0)
	up.charge()
	t._check(biz.upkeep_owed() == 72 and biz.register == 0, "a debt comes back as it was, with no new bill")
	gs.bills = gs.saved_bills({"bodega": {"owed": 9999, "day": 7}})
	biz.restore(true, 0)
	t._check(biz.upkeep_owed() == 112 and gs.bills.bodega.day == 7, "but never more than a day's (%s)" % [gs.bills])
	# A run from when the shops earned less: owned, upgraded, with a full register and a debt.
	var pizza := _place(t, "pizzeria")
	gs.business_levels = {"pizzeria": 2}
	gs.bills = gs.saved_bills({"pizzeria": {"owed": 192.0, "day": 6.0}})
	var cash0: int = gs.cash
	pizza.restore(true, 1350)
	up.charge()
	t._check(pizza.register == 1350 and pizza.register_cap == 3000 and pizza.level == 2 and pizza.upkeep_owed() == 192 and gs.cash == cash0,
		"an old run keeps its register, level and debt, and charges nothing (%d of %d, owes %d)" % [pizza.register, pizza.register_cap, pizza.upkeep_owed()])
	t._check(pizza.income_per_minute() == 159, "and earns the new $159 a minute from there (%d)" % pizza.income_per_minute())
	pizza.free()
	gs.business_levels = {}
	biz.restore(false, 0)
	t._check(not gs.bills.has("bodega"), "a business you don't own has no bill")
	up.free()
	biz.free()

## Review Focus 3, with the nodes in the tree and real frames.
static func _days(t: SceneTree, gs: Node) -> void:
	gs.on_title = false
	gs.bills = {}
	gs.elapsed = 10.5 * DAY
	gs.cash = 77
	gs.stash = 88
	var bodega := _place(t, "bodega")
	var laundry := _place(t, "laundromat")
	bodega.restore(true, 400)
	laundry.restore(true, 20)
	var up := _collector(t)
	var said := []
	var hear := func(s: String):
		if s.begins_with("Upkeep"):
			said.append(s)
	gs.toast.connect(hear)
	await _frames(t)
	t._check(bodega.register == 400 and said.is_empty(), "no bill within the day")
	gs.elapsed = 15.5 * DAY
	await _frames(t)
	t._check(bodega.register == 288 and laundry.register == 0 and laundry.upkeep_owed() == 180,
		"five days in one frame: each is billed once (%d, %d owed)" % [bodega.register, laundry.upkeep_owed()])
	t._check(said == ["Upkeep: $132 paid, $180 owed"], "in one line for all of them (%s)" % [said])
	gs.elapsed = 14.5 * DAY
	await _frames(t)
	gs.elapsed = 15.6 * DAY
	await _frames(t)
	t._check(bodega.register == 288 and said.size() == 1, "a clock put back and on again bills no day twice")
	gs.on_title = true
	gs.elapsed = 16.5 * DAY
	await _frames(t)
	t._check(bodega.register == 288 and laundry.upkeep_owed() == 180 and said.size() == 1, "no bill on the title")
	gs.on_title = false
	await _frames(t)
	t._check(bodega.register == 176 and laundry.upkeep_owed() == 200 and said.size() == 2, "one when play starts, and no more than a day owed")
	t.paused = true
	gs.elapsed = 17.5 * DAY
	await _frames(t)
	t._check(bodega.register == 176 and said.size() == 2, "no bill while paused")
	t.paused = false
	await _frames(t)
	t._check(bodega.register == 64 and said.size() == 3, "one when play goes on (%d, %s)" % [bodega.register, said])
	t._check(gs.cash == 77 and gs.stash == 88, "the cash and the stash never moved")
	gs.toast.disconnect(hear)
	up.free()
	bodega.free()
	laundry.free()

## The daily line joins the notice an old save opens with; it doesn't replace it.
static func _notice(t: SceneTree) -> void:
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	t.root.add_child(hud)
	hud.show_toast("The notice", 9.0)
	hud.show_toast(Upkeep.toast_text(40, 72))
	var live: Array = hud.toast_box.get_children().filter(func(c): return not c.is_queued_for_deletion()).map(func(c): return c.text)
	t._check(live == ["The notice", "Upkeep: $40 paid, $72 owed"], "both are up (%s)" % [live])
	# Should a prompt ever get long, all of it stays on screen.
	hud.set_prompt("\n".join(range(7).map(func(i): return "Line %d" % i)))
	await _frames(t)
	var box: Rect2 = hud.prompt_label.get_global_rect()
	var screen: Rect2 = hud.prompt_label.get_viewport_rect()
	t._check(box.size.y > 200.0 and box.end.y <= screen.end.y, "a long prompt grows upward (%s on %s)" % [box, screen])
	hud.set_prompt("One line")
	await _frames(t)
	t._check(is_equal_approx(hud.prompt_label.get_global_rect().position.y, screen.end.y - 120.0), "a short one is where it was")
	hud.free()

static func _place(t: SceneTree, id: String) -> Node3D:
	var biz: Node3D = load("res://scripts/business.gd").new()
	biz.configure(id)
	t.root.add_child(biz)
	return biz

static func _collector(t: SceneTree) -> Node:
	var up := Upkeep.new()
	t.root.add_child(up)
	return up

static func _frames(t: SceneTree) -> void:
	for i in 3:
		await t.process_frame
