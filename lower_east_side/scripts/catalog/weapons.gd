extends RefCounted
## Every weapon as data. `fists` is always in hand's reach; the rest fill the one melee
## slot and the one gun slot of the Inventory. `price` and `rep` are what a seller
## asks and the street standing needed to be sold it (-1: never sold). For a gun, `mag`
## is one load and `reserve_max` the spare rounds you can carry; `rate` is seconds
## between swings or shots.

const ALL: Array[Dictionary] = [
	{"id": "fists", "name": "FISTS", "kind": "melee", "damage": 6.0, "range": 1.6, "rate": 0.45,
		"knockdown": false, "mag": 0, "reserve_max": 0, "price": 0, "rep": 0},
	{"id": "knuckles", "name": "KNUCKLES", "kind": "melee", "damage": 11.0, "range": 1.6, "rate": 0.4,
		"knockdown": false, "mag": 0, "reserve_max": 0, "price": 80, "rep": 0},
	{"id": "bat", "name": "BAT", "kind": "melee", "damage": 20.0, "range": 2.1, "rate": 0.8,
		"knockdown": true, "mag": 0, "reserve_max": 0, "price": 120, "rep": 1},
	# The police baton: cops carry it; no one sells it (price -1).
	{"id": "baton", "name": "BATON", "kind": "melee", "damage": 14.0, "range": 1.9, "rate": 0.6,
		"knockdown": false, "mag": 0, "reserve_max": 0, "price": -1, "rep": 0},
	{"id": "handgun", "name": "HANDGUN", "kind": "gun", "damage": 24.0, "range": 40.0, "rate": 0.3,
		"knockdown": false, "mag": 12, "reserve_max": 48, "price": 600, "rep": 2},
]

## The entry for an id, or {} if there is none.
static func by_id(id: String) -> Dictionary:
	for w in ALL:
		if w.id == id:
			return w
	return {}

## True if a seller may offer this weapon (the police baton is not for sale).
static func buyable(id: String) -> bool:
	var w := by_id(id)
	return not w.is_empty() and int(w.price) > 0
