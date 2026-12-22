extends Node
## Daily upkeep: once a day (day_night.gd's 8 minutes of play) every business you own is
## billed SHARE of what it earns in a day at its level. The bill comes out of its
## register, never out of the cash on you or the stash. What a short register can't pay
## is owed, at most one day's bill, and the business's next income pays that off before
## the register fills again (business.gd).
##
## The rules are static functions. The node main.gd adds watches the clock: days pass
## with GameState.elapsed, which stands still on the title and while paused. However far
## the clock jumped, a business is billed once and is then settled up to today.
## GameState.bills keeps each one's {"owed", "day": the last day settled} and saves it.

const DayNight := preload("res://scripts/day_night.gd")

const SHARE := 0.25  # of a day's income

## Which day of the run a moment of play is in, from 0.
static func day(elapsed: float) -> int:
	return floori(elapsed / DayNight.CYCLE)

## One day's bill for a business that earns `income` every `tick` seconds.
static func bill(income: int, tick: float) -> int:
	return roundi(income * DayNight.CYCLE / tick * SHARE) if tick > 0.0 else 0

## A day's end: the bill and anything still owed come out of the register, and what it
## can't cover is owed, up to one day's bill.
static func settle(register: int, owed: int, day_bill: int) -> Dictionary:
	var due := owed + day_bill
	var paid := mini(maxi(register, 0), due)
	return {"register": register - paid, "owed": mini(due - paid, day_bill)}

## Income coming in: it pays what is owed first, and the rest is kept.
static func pay_from_income(owed: int, income: int) -> Dictionary:
	var paid := mini(owed, income)
	return {"owed": owed - paid, "kept": income - paid}

## Dollars a minute a business makes once its upkeep is paid.
static func net_per_minute(income: int, tick: float) -> float:
	if tick <= 0.0:
		return 0.0
	return income * 60.0 / tick - bill(income, tick) * 60.0 / DayNight.CYCLE

## The day's line for all the businesses together.
static func toast_text(paid: int, owed: int) -> String:
	return "Upkeep: $%d paid" % paid + (", $%d owed" % owed if owed > 0 else "")

func _process(_delta: float) -> void:
	charge()

## Bills every business that hasn't been settled for today, and says so in one line.
func charge() -> void:
	if GameState.on_title:
		return
	var today := day(GameState.elapsed)
	var paid := 0
	var owed := 0
	for b in get_tree().get_nodes_in_group("businesses"):
		if b.upkeep_due(today):
			paid += b.pay_upkeep(today)
			owed += b.upkeep_owed()
	if paid > 0 or owed > 0:
		GameState.toast.emit(toast_text(paid, owed))
