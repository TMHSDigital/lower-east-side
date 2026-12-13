extends RefCounted
## Street dice rules, kept apart from any nodes so they can be unit tested.
## The player is the shooter. Come-out roll: 7 or 11 wins, 2, 3 or 12 loses,
## anything else becomes the point. Then roll until the point (win) or a 7 (lose).

const STAKES := [25, 50, 100]
const WIN := "win"
const LOSE := "lose"
const POINT := "point"  # the come-out roll set a point
const AGAIN := "again"  # point is on, roll again

## One roll's outcome. point is 0 on the come-out roll.
## Returns {result, point}: point is the point still in play after this roll (0 once the round ends).
static func resolve(point: int, total: int) -> Dictionary:
	if point == 0:
		if total == 7 or total == 11:
			return {"result": WIN, "point": 0}
		if total == 2 or total == 3 or total == 12:
			return {"result": LOSE, "point": 0}
		return {"result": POINT, "point": total}
	if total == point:
		return {"result": WIN, "point": 0}
	if total == 7:
		return {"result": LOSE, "point": 0}
	return {"result": AGAIN, "point": point}

## Cash change for a finished round: even money either way.
static func payout(stake: int, result: String) -> int:
	if result == WIN:
		return stake
	if result == LOSE:
		return -stake
	return 0

## The stakes the player can cover with this much cash.
static func affordable(cash: int) -> Array:
	return STAKES.filter(func(s): return s <= cash)

## A short line for the HUD.
static func describe(point_before: int, total: int, r: Dictionary) -> String:
	match r.result:
		WIN:
			return "Winner, %d" % total if point_before == 0 else "%d, made the point" % total
		LOSE:
			return "Craps, %d" % total if point_before == 0 else "Seven out"
		POINT:
			return "Point is %d" % total
		_:
			return "%d. Point is still %d" % [total, point_before]


## Rolls two dice. Forced rolls (for tests and the autotest) are used first, in order.
class Roller:
	var rng := RandomNumberGenerator.new()
	var forced: Array = []  # [[a, b], ...]

	func _init() -> void:
		rng.randomize()

	func roll() -> Array:
		if not forced.is_empty():
			return forced.pop_front()
		return [rng.randi_range(1, 6), rng.randi_range(1, 6)]
