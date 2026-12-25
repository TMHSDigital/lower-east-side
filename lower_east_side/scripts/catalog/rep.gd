extends RefCounted
## Street reputation as data. Rep is a running total; its level is how many of the
## LEVELS thresholds it has reached, so level 0 is anyone and level 3 is a name that
## opens doors. Gains and losses are keyed so call sites read as events, not numbers.

## Rep needed for levels 0, 1, 2 and 3.
const LEVELS: Array[int] = [0, 100, 300, 700]

## What an event is worth. Positive are gains, negative are losses (`bust`, `civilian`).
const GAINS := {
	&"job": 40, &"zone_taken": 60, &"push_defended": 30, &"business": 25, &"hustle": 2,
	&"hydrant": 5, &"spray_cap": 10,
	&"bust": -15, &"civilian": -5,
}

## The level a rep total sits at (0 .. LEVELS.size() - 1).
static func level_for(rep: int) -> int:
	var level := 0
	for i in LEVELS.size():
		if rep >= LEVELS[i]:
			level = i
	return level

static func max_level() -> int:
	return LEVELS.size() - 1

## The HUD line: level and progress to the next, or MAX at the top.
static func readout(rep: int) -> String:
	var level := level_for(rep)
	if level >= max_level():
		return "REP %d  MAX" % level
	return "REP %d  %d/%d" % [level, rep, LEVELS[level + 1]]
