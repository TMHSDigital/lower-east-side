extends RefCounted
## Every place on the map, as data: where along the streets it may go. Where each one
## did go is baked in data/places.json (world/world_data.gd), so changing these numbers
## moves nothing that is there. A new place needs `tools/test.ps1 -BakeWorld`: main.gd
## then places them in this order, each from its own generator (world.gd), keeping
## `spacing` metres from the baked ones and everything placed before it.
##   kind      "start" (the player's first spot), "business" (businesses.gd has the
##             rest of its data), "hustle", "contact", "safe" (the stash door), "garage"
##             (a body shop door), "parking" (one curbside parking spot, on the street,
##             for a job's car) or "cars" (a row of parked cars)
##   min_d, max_d  metres from the player's start
##   spacing   metres from every place before it
##   gap       metres back from the building line (placement.gd's curb_spot)
##   min_free  of 8 directions, how many must be clear of walls within 1.2 m
##   count     cars only: how many to park, each its own place "car_<i>"

const ALL: Array[Dictionary] = [
	# The start is near the first blocks (city_builder.gd START_AT), then moved to a roomy sidewalk within 40 m.
	{"id": "start", "kind": "start", "min_d": 0.0, "max_d": 90.0, "spacing": 0.0, "gap": 2.2, "min_free": 6},
	# Storefronts sit against the building line; the card table and dice need open sidewalk.
	{"id": "bodega", "kind": "business", "min_d": 15.0, "max_d": 80.0, "spacing": 15.0, "gap": 0.5, "min_free": 3},
	{"id": "cards", "kind": "hustle", "min_d": 10.0, "max_d": 70.0, "spacing": 15.0, "gap": 2.0, "min_free": 6},
	{"id": "fence", "kind": "contact", "min_d": 70.0, "max_d": 180.0, "spacing": 20.0, "gap": 0.5, "min_free": 3},
	{"id": "cars", "kind": "cars", "min_d": 15.0, "max_d": 220.0, "spacing": 22.0, "gap": 0.0, "min_free": 0, "count": 10},
	{"id": "laundromat", "kind": "business", "min_d": 30.0, "max_d": 160.0, "spacing": 25.0, "gap": 0.5, "min_free": 3},
	{"id": "dice", "kind": "hustle", "min_d": 20.0, "max_d": 120.0, "spacing": 15.0, "gap": 2.0, "min_free": 6},
	{"id": "pizzeria", "kind": "business", "min_d": 40.0, "max_d": 170.0, "spacing": 25.0, "gap": 0.5, "min_free": 3},
	{"id": "courier", "kind": "contact", "min_d": 20.0, "max_d": 140.0, "spacing": 20.0, "gap": 0.8, "min_free": 3},
	# The one fixed place to stash cash before you own a business; after the rest, so none of them move.
	{"id": "safe_spot", "kind": "safe", "min_d": 20.0, "max_d": 150.0, "spacing": 20.0, "gap": 0.5, "min_free": 3},
	# Contact 2 (contacts.gd), who shows up at rep level 2; after the lockup, so nothing
	# placed before moves. Stands outside the crew's turf (main.gd logs the zone: CONTACTS).
	{"id": "dot", "kind": "contact", "min_d": 40.0, "max_d": 160.0, "spacing": 20.0, "gap": 0.8, "min_free": 3},
	# Lenny's special order (jobs.gd steal_order): the body shop the truck goes to, then
	# the curb the truck waits at. Last, so nothing placed before them moves.
	{"id": "garage", "kind": "garage", "min_d": 120.0, "max_d": 260.0, "spacing": 25.0, "gap": 0.5, "min_free": 3},
	{"id": "order_car", "kind": "parking", "min_d": 60.0, "max_d": 200.0, "spacing": 30.0, "gap": 0.0, "min_free": 0},
]

## The entry for an id, or {} if there is none.
static func by_id(id: String) -> Dictionary:
	for p in ALL:
		if p.id == id:
			return p
	return {}

## Every place id in placing order, with "cars" spelled out as car_0, car_1, ...
static func ids() -> Array:
	var out := []
	for p in ALL:
		if p.kind == "cars":
			for i in p.count:
				out.append(car_id(i))
		else:
			out.append(p.id)
	return out

## Whether a place (an id from ids()) is turned along a direction, `dir` in world_data.gd:
## the start and the parked cars. The rest face the street, `to_street`.
static func has_dir(id: String) -> bool:
	return by_id(id).get("kind", "cars") in ["start", "parking", "cars"]

## The place id of parked car i ("car_0", "car_1", ...), each with its own generator.
static func car_id(i: int) -> String:
	return "car_%d" % i
