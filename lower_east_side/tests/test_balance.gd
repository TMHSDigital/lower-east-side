extends RefCounted
## The economy by numbers (Task 28, scripts/debug/balance.gd, on the walks measured from the
## fixed world): the hustles sit in the spec's $60 to $300 a minute, every slice job pays 2
## to 4 times the hustle rate at the same heat, rep level 3 comes between 15 minutes and 2
## hours of greedy play, and the first block can't come before the work it takes. Every shop
## and its level 2 pay for themselves in a fair time, and all you can own, protection included,
## earns at most a fifth more than the jobs do.

const GROUP := "balance"
const Balance := preload("res://scripts/debug/balance.gd")

static func run(t: SceneTree) -> void:
	var legs: Dictionary = Balance.LEGS_MEASURED
	var base := Balance.hustle_rate(legs)
	for h in Balance.hustles(legs):
		t._check(h.per_min >= Balance.HUSTLE_MIN and h.per_min <= Balance.HUSTLE_MAX,
			"%s earns $%d a minute, heat-neutral: inside the spec's hustle band" % [h.id, roundi(h.per_min)])
	var jobs := Balance.jobs(legs)
	t._check(jobs.size() == 4, "the four slice jobs have a time model (%d)" % jobs.size())
	for j in jobs:
		var ratio: float = j.per_min / base
		t._check(ratio >= Balance.JOB_RATIO_MIN and ratio <= Balance.JOB_RATIO_MAX,
			"%s pays %.1fx the hustle rate ($%d against $%d a minute)" % [j.id, ratio, roundi(j.per_min), roundi(base)])
	# Income is after upkeep.
	var level3 := Balance.businesses_per_min(3)
	t._check(level3 >= 290.0 and level3 <= 320.0, "the three businesses at level 3 net $%d a minute" % roundi(level3))
	var bodega: Dictionary = Balance.businesses().filter(func(b): return b.id == "bodega" and b.level == 1)[0]
	t._check(bodega.payback_min >= 10.0 and bodega.payback_min <= 15.0, "the bodega pays for itself in %.1f minutes" % bodega.payback_min)
	for b in Balance.businesses():
		if b.id in ["laundromat", "pizzeria"] and b.level == 1:
			t._check(b.payback_min >= 18.0 and b.payback_min <= 22.0, "the %s pays for itself in %.1f minutes" % [b.id, b.payback_min])
		if b.level == 2:
			t._check(b.payback_min >= 18.0 and b.payback_min <= 27.0, "what level 2 of the %s adds pays for it in %.1f minutes" % [b.id, b.payback_min])
		if b.id != "protection":
			var mins: float = b.cap / b.gross
			t._check(mins >= 7.0 and mins <= 15.0, "the %s's register at level %d fills in %.1f minutes" % [b.id, b.level, mins])
			t._check(b.cap >= 2 * b.bill, "and holds two days' upkeep and more")
	var protection := Balance.most_protection()
	t._check(protection > 0.0 and protection <= 70.01, "protection pays at most $%d a minute" % roundi(protection))
	var job_rate := Balance.job_rate(legs)
	t._check(level3 + protection <= job_rate * Balance.OWNED_MOST, "everything you own earns $%d a minute, the jobs $%d" % [roundi(level3 + protection), roundi(job_rate)])
	t._check(Balance.dice_ev(25) < 0.0 and Balance.dice_ev(25) > -1.0, "street dice is about even money, a little under")
	var h := Balance.hour(legs, 2.0 * Balance.HOUR)
	var l3: float = h.firsts.get("rep level 3", INF)
	t._check(l3 >= 15.0 * 60.0 and l3 <= 120.0 * 60.0, "rep level 3 comes after %.0f minutes of greedy play" % (l3 / 60.0))
	var block: float = h.firsts.get("first_block", INF)
	t._check(block < INF and block > h.firsts.get("job beat_down", INF) and block >= 15.0 * 60.0,
		"the first block takes the jobs and fights first (minute %.0f)" % (block / 60.0))
	var lines := Balance.report(legs)
	t._check(lines.size() > 20 and Array(lines).all(func(l): return l.begins_with("BALANCE ")), "the report is BALANCE lines")
	t._finished.append(GROUP)
