extends RefCounted
## Every business the player can buy, as data. Ownership, saves, the waypoint and
## the results screen all key on `id`, so adding a business is one entry here.
## `order` is the buying order the waypoint follows (each unlocks the next).
## `income` is dollars every `tick` seconds, before upkeep (world/upkeep.gd): low enough
## that everything you can own earns no more than doing jobs (test_balance.gd).

const ALL: Array[Dictionary] = [
	{"id": "bodega", "name": "BODEGA", "price": 600, "income": 14, "tick": 15.0, "cap": 400,
		"front_title": "DELI  GROCERY", "awning": Color(0.85, 0.65, 0.1), "board": Color(0.45, 0.06, 0.06),
		"stand": true, "sidewalk_sign": "", "order": 0},
	{"id": "laundromat", "name": "LAUNDROMAT", "price": 1500, "income": 15, "tick": 15.0, "cap": 600,
		"front_title": "LAUNDROMAT", "awning": Color(0.2, 0.45, 0.75), "board": Color(0.08, 0.18, 0.38),
		"stand": false, "sidewalk_sign": "", "order": 1},
	{"id": "pizzeria", "name": "PIZZERIA", "price": 2500, "income": 19, "tick": 15.0, "cap": 900,
		"front_title": "PIZZA", "awning": Color(0.75, 0.1, 0.1), "board": Color(0.12, 0.3, 0.14),
		"stand": false, "sidewalk_sign": "SLICE $1", "order": 2},
]

## Upgrades (Task 25). Every business starts at level 1 and can be raised, one level at
## a time, to MAX_LEVEL, at the business itself. Levels add up: level 3 keeps level 2's
## bigger register and faster income and adds the faster lay-low.
const MAX_LEVEL := 3
## Share of the business's purchase price each level costs, by the level bought.
const UPGRADE_SHARE := {2: 0.5, 3: 1.0}
## Level 2 on: the register holds this much more, and each tick pays this much more.
const CAP_MULT := 1.5
const INCOME_MULT := 1.25
## How many times the normal heat cooling laying low in the business gives, by level.
const LAY_LOW_FACTOR := {1: 4.0, 2: 4.0, 3: 6.0}

## What raising a business bought for `purchase_price` to `to_level` costs, or -1
## when there is no such level to buy.
static func upgrade_price(purchase_price: int, to_level: int) -> int:
	if not UPGRADE_SHARE.has(to_level):
		return -1
	return int(round(purchase_price * float(UPGRADE_SHARE[to_level])))

## The register cap at a level, from the catalog's level-1 cap.
static func cap_at(base_cap: int, level: int) -> int:
	return int(round(base_cap * CAP_MULT)) if level >= 2 else base_cap

## The income per tick at a level, from the catalog's level-1 income.
static func income_at(base_income: int, level: int) -> int:
	return int(round(base_income * INCOME_MULT)) if level >= 2 else base_income

## The lay-low speed at a level, as a multiple of the normal heat cooling.
static func lay_low_factor(level: int) -> float:
	return float(LAY_LOW_FACTOR.get(clampi(level, 1, MAX_LEVEL), 4.0))

## What the next level does, in a few words for the prompt ("" past the top).
static func upgrade_blurb(to_level: int) -> String:
	match to_level:
		2:
			return "register x%s, income x%s" % [str(CAP_MULT), str(INCOME_MULT)]
		3:
			return "laying low here cools heat x%d" % int(LAY_LOW_FACTOR[3])
	return ""

## Dollars a minute a business takes in, before upkeep, from its income per tick and tick length.
static func per_minute(income: int, tick: float) -> int:
	return int(round(income * 60.0 / tick)) if tick > 0.0 else 0

## The entry for an id, or {} if there is none.
static func by_id(id: String) -> Dictionary:
	for b in ALL:
		if b.id == id:
			return b
	return {}

## All ids in buying order.
static func ids() -> Array[String]:
	var out: Array[String] = []
	for b in ALL:
		out.append(b.id)
	return out

## The id for a display name ("BODEGA"), or "" if none. Old saves stored names.
static func id_for_name(display: String) -> String:
	for b in ALL:
		if b.name == display.to_upper():
			return b.id
	return ""
