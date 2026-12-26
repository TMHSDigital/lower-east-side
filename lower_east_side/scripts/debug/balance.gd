extends RefCounted
## The economy by numbers (Task 28; `--balance`, or `tools/test.ps1 -Balance`): cash a
## minute from the hustles, the jobs and the businesses, and how fast rep comes, worked
## out from the game's own catalogs, constants and formulas rather than a live hour of
## play, which would hang on fights and chases and be flaky.
##
## Every rate is heat-neutral: an activity's time includes the seconds its heat takes to
## cool off again (GameState.HEAT_DECAY_PER_SEC, after HEAT_DECAY_DELAY), so hustles and
## jobs compare at the same heat. Day heat (heat_scale 1); a zone you hold cuts hustle heat
## further, which is left out. The distances are walks along the streets of the fixed
## world (courier.gd's walk_length): measured from the map in a --balance run, otherwise
## LEGS_MEASURED, the same numbers measured once. The few things no catalog holds (how
## often a player hits the card zone, how long a fight takes, how fast you really cover
## ground) are the assumptions below, in one place.
##
## The yardsticks: the spec's hustles at about $60 to $300 a minute, and jobs paying 2 to
## 4 times the hustle rate (JOB_RATIO_MIN, JOB_RATIO_MAX), which test_balance.gd holds.
## Everything you own together, after upkeep, is held to OWNED_MOST times the jobs' own mean
## rate: it only comes in full to someone who has bought every upgrade and keeps collecting.

const JobCatalog := preload("res://scripts/catalog/jobs.gd")
const RepCatalog := preload("res://scripts/catalog/rep.gd")
const BusinessCatalog := preload("res://scripts/catalog/businesses.gd")
const StreetRules := preload("res://scripts/street_rules.gd")
const CardTable := preload("res://scripts/card_table.gd")
const StreetDice := preload("res://scripts/street_dice.gd")
const Pickpocket := preload("res://scripts/pickpocket.gd")
const CarTarget := preload("res://scripts/car_target.gd")
const Fence := preload("res://scripts/fence.gd")
const Courier := preload("res://scripts/courier.gd")
const Protection := preload("res://scripts/world/protection_point.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const MilestoneCatalog := preload("res://scripts/catalog/milestones.gd")
const GameStateScript := preload("res://scripts/game_state.gd")
const Turf := preload("res://scripts/world/turf.gd")
const Pushes := preload("res://scripts/world/pushes.gd")
const Upkeep := preload("res://scripts/world/upkeep.gd")

const JOB_RATIO_MIN := 2.0
const JOB_RATIO_MAX := 4.0
const OWNED_MOST := 1.2
const HUSTLE_MIN := 60.0  # the spec's hustle band, dollars a minute
const HUSTLE_MAX := 300.0

# Assumptions: how a fair player does, not numbers the game keeps.
const SPRINT := 8.0  # player.gd's sprint_speed (an export there, so repeated here)
const FOOT_SHARE := 0.8  # of sprint speed, averaged over corners, kerbs and crowds
const CAR_SHARE := 0.5  # of DrivableCar.MAX_SPEED, averaged over city streets
const TALK := 3.0  # seconds to take a job, sell an item or start a game
const CARD_ROUND := 2.0  # seconds the card game's needle runs before the press
const CARD_HIT := 0.75  # share of hands in the zone
const CARD_PERFECT := 0.3  # share of those hits in the yellow band
const PICK_SEEK := 12.0  # seconds to get behind a walker for a lift
const FIGHT_PER_GUY := 8.0  # seconds to put one crew member down
const BATCH := 5  # hands or lifts played back to back before the heat cools (one delay)
const CARS_ROTATED := 4  # parked cars nearest the fence a player works between (75 s respawn)
const BUY_SECS := 10.0  # buying or upgrading at the door
const COLLECT_SECS := 10.0  # a detour to empty the registers between activities
const ZONE_GUYS := 4  # corner guys downed to finish taking a crew zone after its two jobs
const ZONE_HOP := 150.0  # metres on to the next crew zone
const PUSH_GUYS := 4.0  # a push brings 3 to 5 (Pushes.MIN_MEMBERS..MAX_MEMBERS)
const HOUR := 3600.0

## Walks along the streets, in metres, measured once from the fixed world (World.SEED 3)
## by a --balance run; measure() returns the same keys from the live map.
const LEGS_MEASURED := {
	"package": 308.0,  # Lenny to a package drop-off (the mean over every drop in range)
	"car_fence": 155.0,  # the CARS_ROTATED parked cars nearest the fence, to the fence
	"lenny_order_car": 238.0,  # Lenny to the orange truck
	"order_car_garage": 215.0,  # the truck to Brisk Auto Body, driven
	"garage_lenny": 220.0,  # back on foot
	"lenny_crew_shop": 632.0,  # Lenny to the shop on the crew's side (collect)
	"dot_crew_mark": 448.0,  # Dot to where Wick drinks (beat-down)
	"dot_my_zone": 92.0,  # Dot to your corner (defend): the bodega's zone
	"zone_walk": 448.0,  # Dot to the nearest crew zone's middle, to finish taking it
	"crew_zones": 4.0,  # not a walk: how many zones the crew holds at the start
}

static func foot_speed() -> float:
	return SPRINT * FOOT_SHARE

static func car_speed() -> float:
	return DrivableCar.MAX_SPEED * CAR_SHARE

## Seconds for heat to cool off again: the delay once a batch, then the decay.
static func cool_secs(heat: float, batch := 1) -> float:
	if heat <= 0.0:
		return 0.0
	return heat / GameStateScript.HEAT_DECAY_PER_SEC + GameStateScript.HEAT_DECAY_DELAY / float(batch)

## One activity as a rate: {id, kind, pay, heat, secs, cool, rep, per_min, raw_per_min, rep_per_min}.
static func _rate(id: String, kind: String, pay: float, heat: float, secs: float, rep: float, batch := 1) -> Dictionary:
	var cool := cool_secs(heat, batch)
	var total := secs + cool
	return {"id": id, "kind": kind, "pay": pay, "heat": heat, "secs": secs, "cool": cool, "rep": rep,
		"per_min": pay * 60.0 / total, "raw_per_min": pay * 60.0 / secs, "rep_per_min": rep * 60.0 / total}

## The money hustles as rates. Dice and tags are listed apart (dice_ev(), tags are a
## one-off set of ten), so they don't count toward the hustle rate.
static func hustles(legs: Dictionary) -> Array:
	var out := []
	var hand_pay := CARD_HIT * (CARD_PERFECT * 90.0 + (1.0 - CARD_PERFECT) * 55.0)
	var hand_heat := CARD_HIT * CardTable.HEAT_WIN + (1.0 - CARD_HIT) * CardTable.HEAT_LOSE
	out.append(_rate("cards", "hustle", hand_pay, hand_heat, CardTable.COOLDOWN + CARD_ROUND,
		CARD_HIT * RepCatalog.GAINS[&"hustle"], BATCH))
	out.append(_rate("pickpocket", "hustle", Pickpocket.expected_pay(), Pickpocket.expected_heat(), PICK_SEEK,
		RepCatalog.GAINS[&"hustle"], BATCH))
	var loot := 0.0
	for item in CarTarget.LOOT:
		loot += Fence.PRICES[item]
	loot /= CarTarget.LOOT.size()
	var alarm_loot := 0.0
	for item in CarTarget.ALARM_LOOT:
		alarm_loot += Fence.PRICES[item]
	alarm_loot /= CarTarget.ALARM_LOOT.size()
	var a := CarTarget.ALARM_CHANCE
	# One item in five is the fence's wanted one at any time, at twice the price.
	var item_pay := ((1.0 - a) * loot + a * alarm_loot) * (1.0 + 1.0 / Fence.PRICES.size())
	var item_heat := (1.0 - a) * CarTarget.HEAT + a * CarTarget.ALARM_HEAT
	out.append(_rate("break_in", "hustle", item_pay, item_heat, 2.0 * legs.car_fence / foot_speed() + 2.0 * TALK,
		RepCatalog.GAINS[&"hustle"]))
	var pkg := JobCatalog.by_id("delivery")
	var there: float = legs.package / foot_speed()
	var back := maxf(there, float(pkg.cooldown))  # the next run is offered after the cooldown
	out.append(_rate("package", "hustle", Courier.pay_for(legs.package), float(pkg.start_heat), TALK + there + back,
		float(pkg.rep_gain)))
	return out

## The mean of the money hustles' heat-neutral rates: the yardstick for the jobs.
static func hustle_rate(legs: Dictionary) -> float:
	var hs := hustles(legs)
	var sum := 0.0
	for h in hs:
		sum += h.per_min
	return sum / hs.size()

## Street dice: what a stake wins or loses on average (a pass-line bet: 244 wins in 495).
static func dice_ev(stake: int) -> float:
	return stake * (2.0 * 244.0 / 495.0 - 1.0)

## The slice jobs (not the package run, which is a hustle) as rates: the walk there and
## back to the contact, any drive, holds and fights, the heat they leave.
static func jobs(legs: Dictionary) -> Array:
	var out := []
	var f := foot_speed()
	for j in JobCatalog.ALL:
		if j.type == &"delivery":
			continue
		var secs := TALK
		var heat := float(j.heat)
		match String(j.id):
			"steal_order":
				secs += legs.lenny_order_car / f + legs.order_car_garage / car_speed() + legs.garage_lenny / f
				heat += StreetRules.HEAT_EVENTS[&"car_theft"].heat
			"collect":
				var trouble: float = j.get("chance", 0.0)
				secs += 2.0 * legs.lenny_crew_shop / f + 4.0 + trouble * 2.0 * FIGHT_PER_GUY
			"beat_down":
				secs += 2.0 * legs.dot_crew_mark / f + FIGHT_PER_GUY
			"defend":
				secs += 2.0 * legs.dot_my_zone / f + 60.0
			_:
				push_warning("balance.gd has no time model for job %s" % j.id)
				continue
		var rep := float(j.rep_gain)
		for key in j.get("also_rep", []):
			rep += RepCatalog.GAINS[key]
		var r := _rate(String(j.id), "job", float(j.pay), heat, secs, rep)
		r["rep_req"] = j.rep_req
		out.append(r)
	return out

## The mean of the jobs' heat-neutral rates: what everything you own is measured against.
static func job_rate(legs: Dictionary) -> float:
	var js := jobs(legs)
	var sum := 0.0
	for j in js:
		sum += j.per_min
	return sum / js.size()

## What all the businesses make a minute at a level, after upkeep.
static func businesses_per_min(level: int) -> float:
	var sum := 0.0
	for b in businesses():
		if b.id != "protection" and b.level == level:
			sum += b.per_min
	return sum

## The most protection can pay a minute, however many zones are held.
static func most_protection() -> float:
	var most := 0.0
	for held in range(1, 101):
		most = maxf(most, held * Protection.rate_for(held))
	return most

## Each business's income a minute after upkeep at each level, with its daily bill, what it
## costs to get there and the minutes until what that level adds has earned it (INF for one
## that adds no money, level 3's hideout); and
## protection a minute for a single zone.
static func businesses() -> Array:
	var out := []
	for b in BusinessCatalog.ALL:
		var before := 0.0
		for level in range(1, BusinessCatalog.MAX_LEVEL + 1):
			var income := BusinessCatalog.income_at(b.income, level)
			var per := Upkeep.net_per_minute(income, b.tick)
			var cost: int = b.price if level == 1 else BusinessCatalog.upgrade_price(b.price, level, b.level2)
			out.append({"id": b.id, "level": level, "per_min": per, "gross": BusinessCatalog.per_minute(income, b.tick),
				"bill": Upkeep.bill(income, b.tick), "cost": cost,
				"payback_min": cost / (per - before) if per > before else INF,
				"cap": BusinessCatalog.cap_at(b.cap, level)})
			before = per
	out.append({"id": "protection", "level": 1, "per_min": Protection.rate_for(1), "gross": Protection.rate_for(1), "bill": 0, "cost": 0,
		"payback_min": 0.0, "cap": Protection.CAP})
	return out

## A scripted hour: a greedy player who buys the next business as soon as they can, takes
## every one-off job they're offered, takes the crew's zones once the two jobs against it are
## done (the first then needs ZONE_GUYS corner guys, each later one Turf.FLIP_AT of corner
## downs, with a refill wait), beats every push on their turf when it comes
## (Pushes.next_push_in), upgrades when there's money left, and otherwise hustles (an even mix
## of the four), collecting the registers and protection between activities. Upkeep is
## billed as each day ends, from what is in the registers then. Returns {events: [[secs, what]],
## cash, rep, upkeep (paid in all), firsts: {what: secs}} where firsts holds the first time each rep level and milestone came.
static func hour(legs: Dictionary, length := HOUR) -> Dictionary:
	var hs := hustles(legs)
	var hustle_cash := 0.0
	var hustle_rep := 0.0
	for h in hs:
		hustle_cash += h.per_min / hs.size()
		hustle_rep += h.rep_per_min / hs.size()
	var job_rates := jobs(legs)
	var t := 0.0
	var cash := 0.0
	var rep := 0.0
	var levels := {}  # business id -> level
	var registers := {}
	var part := {}  # business id -> the part of a dollar earned so far
	var bills := {}  # business id -> {owed, day}, as GameState.bills
	var upkeep_paid := 0
	var done := []
	var zones := 0  # crew zones taken
	var next_push := INF
	var events := []
	var firsts := {}
	# (A lambda would capture t's value when it was made, so the time is passed in.)
	var note := func(at: float, what: String) -> void:
		events.append([at, what])
		if not firsts.has(what):
			firsts[what] = at
	var level_was := 0
	while t < length:
		var before := t
		# Collect what the registers made while we were away.
		if not registers.is_empty():
			for id in registers:
				cash += registers[id]
				registers[id] = 0.0
			t += COLLECT_SECS
		if t >= next_push:
			t += legs.zone_walk / foot_speed() + PUSH_GUYS * FIGHT_PER_GUY
			rep += RepCatalog.GAINS[&"push_defended"]
			next_push = t + Pushes.next_push_in(zones, false, 0.0)
			note.call(t, "push beaten")
			while level_was < RepCatalog.level_for(int(rep)):
				level_was += 1
				note.call(t, "rep level %d" % level_was)
		var level := RepCatalog.level_for(int(rep))
		var next_biz := {}
		for b in BusinessCatalog.ALL:
			if not levels.has(b.id):
				next_biz = b
				break
		var job := {}
		for r in job_rates:
			var def := JobCatalog.by_id(r.id)
			if done.has(r.id) or level < r.rep_req or (def.get("needs", "") == "zone" and zones == 0):
				continue
			job = r
			break
		var upgrade := {}
		for b in BusinessCatalog.ALL:
			var lv: int = levels.get(b.id, 0)
			if lv > 0 and lv < BusinessCatalog.MAX_LEVEL and cash >= BusinessCatalog.upgrade_price(b.price, lv + 1, b.level2):
				upgrade = b
				break
		if not next_biz.is_empty() and cash >= next_biz.price:
			cash -= next_biz.price
			levels[next_biz.id] = 1
			bills[next_biz.id] = {"owed": 0, "day": Upkeep.day(t) + 1}
			rep += RepCatalog.GAINS[&"business"]
			t += BUY_SECS
			note.call(t, "bought " + next_biz.id)
			if levels.size() == 1:
				note.call(t, "first_business")
		elif not job.is_empty():
			t += job.secs + job.cool
			cash += job.pay
			rep += job.rep
			done.append(job.id)
			note.call(t, "job " + job.id)
		elif zones < int(legs.crew_zones) and done.has("collect") and done.has("beat_down"):
			if zones == 0:
				t += 2.0 * legs.zone_walk / foot_speed() + ZONE_GUYS * FIGHT_PER_GUY
			else:
				var downs := ceili(Turf.FLIP_AT / Turf.GAINS[&"corner_down"])
				t += ZONE_HOP / foot_speed() + downs * FIGHT_PER_GUY + (Turf.REFILL_SECS if downs > Turf.MAX_GUYS_PER_ZONE else 0.0)
			zones += 1
			rep += RepCatalog.GAINS[&"zone_taken"]
			note.call(t, "took crew zone %d" % zones)
			if zones == 1:
				note.call(t, "first_block")
				next_push = t + Pushes.next_push_in(zones, false, INF)
		elif not upgrade.is_empty():
			var lv: int = levels[upgrade.id] + 1
			cash -= BusinessCatalog.upgrade_price(upgrade.price, lv, upgrade.level2)
			levels[upgrade.id] = lv
			rep += RepCatalog.GAINS[&"business"]
			t += BUY_SECS
			note.call(t, "upgraded %s to %d" % [upgrade.id, lv])
		else:
			t += 60.0
			cash += hustle_cash
			rep += hustle_rep
		# The registers fill while all that went on, up to their caps; protection too.
		var dt := t - before
		for b in BusinessCatalog.ALL:
			if levels.has(b.id):
				var lv: int = levels[b.id]
				var income := BusinessCatalog.income_at(b.income, lv)
				var earned: float = part.get(b.id, 0.0) + income * dt / b.tick
				part[b.id] = fposmod(earned, 1.0)
				var in_now := Upkeep.pay_from_income(bills[b.id].owed, floori(earned))
				upkeep_paid += bills[b.id].owed - in_now.owed
				bills[b.id].owed = in_now.owed
				registers[b.id] = mini(int(registers.get(b.id, 0)) + in_now.kept, BusinessCatalog.cap_at(b.cap, lv))
				if Upkeep.day(t) > bills[b.id].day:
					var after := Upkeep.settle(registers[b.id], bills[b.id].owed, Upkeep.bill(income, b.tick))
					upkeep_paid += registers[b.id] - after.register
					registers[b.id] = after.register
					bills[b.id] = {"owed": after.owed, "day": Upkeep.day(t)}
		if zones > 0:
			registers["protection"] = minf(registers.get("protection", 0.0) + zones * Protection.rate_for(zones) * dt / 60.0,
				zones * Protection.CAP)
		var now_level := RepCatalog.level_for(int(rep))
		while level_was < now_level:
			level_was += 1
			note.call(t, "rep level %d" % level_was)
		if not levels.is_empty() and cash >= MilestoneCatalog.ESTABLISHED_CASH and not firsts.has("established"):
			note.call(t, "established")
	return {"events": events, "cash": cash, "rep": rep, "firsts": firsts, "levels": levels, "zones": zones, "upkeep": upkeep_paid}

## The whole report as log lines, each starting "BALANCE ".
static func report(legs: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	var base := hustle_rate(legs)
	lines.append("BALANCE legs %s" % ", ".join(legs.keys().map(func(k): return "%s=%d%s" % [k, roundi(legs[k]), "" if k == "crew_zones" else " m"])))
	for h in hustles(legs):
		lines.append("BALANCE hustle %-10s $%4d/min heat-neutral ($%4d/min flat out)  pay $%d heat %.1f  %.0f s + %.0f s cooling" % [
			h.id, roundi(h.per_min), roundi(h.raw_per_min), roundi(h.pay), h.heat, h.secs, h.cool])
	lines.append("BALANCE hustle dice       $%.2f a game at a $25 stake (no money in it on average)" % dice_ev(25))
	lines.append("BALANCE hustle rate (mean of the four) $%d/min" % roundi(base))
	for j in jobs(legs):
		lines.append("BALANCE job %-12s $%4d/min = %.1fx hustles  pay $%d heat %.1f  %.0f s + %.0f s cooling  rep %d+" % [
			j.id, roundi(j.per_min), j.per_min / base, roundi(j.pay), j.heat, j.secs, j.cool, j.rep_req])
	for b in businesses():
		lines.append("BALANCE business %-11s L%d $%d/min after upkeep ($%d/min less $%d a day)  costs $%d, %s, register $%d" % [
			b.id, b.level, roundi(b.per_min), roundi(b.gross), b.bill, b.cost, "pays back in %.1f min" % b.payback_min if b.payback_min < INF else "no extra income", b.cap])
	lines.append("BALANCE own everything      $%d/min: businesses at level 3 $%d, protection at most $%d, against a mean job's $%d/min" % [
		roundi(businesses_per_min(3) + most_protection()), roundi(businesses_per_min(3)), roundi(most_protection()), roundi(job_rate(legs))])
	var h := hour(legs)
	for e in h.events:
		lines.append("BALANCE hour %s %s" % [_clock(e[0]), e[1]])
	lines.append("BALANCE hour end: $%d, rep %d (level %d), businesses %s, crew zones taken %d, upkeep paid $%d" % [roundi(h.cash),
		roundi(h.rep), RepCatalog.level_for(int(h.rep)), h.levels, h.zones, h.upkeep])
	return lines

static func _clock(secs: float) -> String:
	return "%02d:%02d" % [int(secs) / 60, int(secs) % 60]

## The legs measured on the live map (main.gd's placed nodes and job place resolver),
## falling back to LEGS_MEASURED for any it can't find.
static func measure(main: Node) -> Dictionary:
	var legs := LEGS_MEASURED.duplicate()
	var placed: Dictionary = main._placed
	var xz := func(n) -> Vector2: return Vector2(n.global_position.x, n.global_position.z)
	var walk := func(a: Vector2, b: Vector2) -> float: return Courier.walk_length(a, b, Courier.streets)
	var lenny = placed.get("courier")
	var dot = placed.get("dot")
	if lenny != null:
		var from: Vector2 = xz.call(lenny)
		var sum := 0.0
		var n := 0
		for p in lenny.drops:
			var d := from.distance_to(p)
			if d >= Courier.MIN_DIST and d <= Courier.MAX_DIST:
				sum += walk.call(from, p)
				n += 1
		if n > 0:
			legs.package = sum / n
		var car = placed.get("order_car")
		var garage = placed.get("garage")
		if car != null and garage != null:
			legs.lenny_order_car = walk.call(from, xz.call(car))
			legs.order_car_garage = walk.call(xz.call(car), xz.call(garage))
			legs.garage_lenny = walk.call(xz.call(garage), from)
		var shop = main._resolve_job_place("@crew_shop", {}, from)
		if shop != null:
			legs.lenny_crew_shop = walk.call(from, shop)
	var fence = placed.get("fence")
	if fence != null and not placed.get("cars", []).is_empty():
		var fx: Vector2 = xz.call(fence)
		var ds := []
		for c in placed.cars:
			ds.append(walk.call(xz.call(c), fx))
		ds.sort()
		var k := mini(CARS_ROTATED, ds.size())
		var sum := 0.0
		for i in k:
			sum += ds[i]
		legs.car_fence = sum / k
	if dot != null:
		var from: Vector2 = xz.call(dot)
		var mark = main._resolve_job_place("@crew_mark", {}, from)
		if mark != null:
			legs.dot_crew_mark = walk.call(from, mark)
		var bodega = placed.get("bodega")
		if bodega != null and main.turf != null and main.pushes != null:
			var z: String = main.turf.zone_at(xz.call(bodega))
			if z != "":
				legs.dot_my_zone = walk.call(from, main.pushes.gather_point(z))
		if main.turf != null:
			legs.crew_zones = float(main.turf.crew_zone_ids().size())
		if main.turf != null and main.pushes != null:
			var best := INF
			for z in main.turf.crew_zone_ids():
				best = minf(best, walk.call(from, main.pushes.gather_point(z)))
			if best < INF:
				legs.zone_walk = best
	return legs
