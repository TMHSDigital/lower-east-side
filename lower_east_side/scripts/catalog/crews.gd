extends RefCounted
## The rival crews as data, and the rule for when one turns on you. Milestone 1 has
## one crew. Names, colours and looks are this game's own.
##   id, name     save key and the name the HUD shows
##   color        the crew's colour: jackets, caps, and later the map
##   hostile_rep  the rep level from which the crew attacks you on sight in its turf
##   home_zone    the zone (zones.gd id) its turf grows from; turf.gd falls back to
##                the zone farthest from the start if the map no longer has it
##   last_zone    the last zone, by number, its turf may start on ("" for any): the ground the
##                map gained after M1 doesn't change where the M1 crew starts
##   zones        how many zones it holds at the start of a run
##   loadout      the share of its corner guys carrying each kind of weapon
##   melee        the melee weapons its guys carry (WeaponCatalog ids, fists included)
##   tint         outfit colours by the character model's material names
##   cap          the knit cap's colour (the accessory every member wears)
##   rev          when it joined the game: 0 for the M1 crew. A save older than that
##                gives the crew its starting zones on loading (turf.gd's setup)

## The newest `rev` below: what a run's save stores once its turf is set up.
const TURF_REV := 0

const ALL: Array[Dictionary] = [
	{
		"id": "vesper", "rev": 0, "name": "Vesper Boys", "color": Color(0.12, 0.62, 0.58), "hostile_rep": 2,
		"home_zone": "z23", "last_zone": "z23", "zones": 4,
		"loadout": {"melee": 0.7, "handgun": 0.3}, "melee": ["fists", "knuckles", "bat"],
		"tint": {"Azul": Color(0.05, 0.15, 0.15), "Blanco": Color(0.1, 0.55, 0.5), "Negro": Color(0.03, 0.03, 0.04)},
		"cap": Color(0.12, 0.62, 0.58),
	},
]

## The crew with an id, or {} if there is none.
static func by_id(id: String) -> Dictionary:
	for c in ALL:
		if c.id == id:
			return c
	return {}

## Whether a crew's turf may start on a zone, by its last_zone.
static func may_start_on(crew: Dictionary, zone_id: String) -> bool:
	var last := String(crew.get("last_zone", ""))
	return last == "" or zone_id.naturalnocasecmp_to(last) <= 0

## The crew's display name, or the id itself for an unknown crew.
static func name_of(id: String) -> String:
	var c := by_id(id)
	return String(c.name) if not c.is_empty() else id

## True once the player has attacked one of the crew: saved, and for good.
static func provoked(id: String) -> bool:
	var st = GameState.crews.get(id)
	return typeof(st) == TYPE_DICTIONARY and st.get("hostile") == true

## Marks the crew as provoked for the rest of the run (and the save).
static func provoke(id: String) -> void:
	if id == "" or by_id(id).is_empty() or provoked(id):
		return
	GameState.crews[id] = {"hostile": true}
	print("CREW provoked %s" % id)

## Whether the crew is out to get you: provoked, or your rep has reached the level it
## won't stand for. Below that, its guys leave you be even in their turf.
static func is_hostile(id: String) -> bool:
	var c := by_id(id)
	if c.is_empty():
		return false
	return provoked(id) or GameState.rep_level() >= int(c.hostile_rep)

## A corner guy's weapons, picked from the crew's mix by a number 0..1 (the spawner
## passes a fixed one per guy, so a zone's guys are the same each time they appear).
static func loadout_for(id: String, roll: float, melee_roll: float) -> Dictionary:
	var c := by_id(id)
	if c.is_empty():
		return {"melee": "", "gun": ""}
	var melee: Array = c.melee
	var m := String(melee[clampi(int(melee_roll * melee.size()), 0, melee.size() - 1)])
	if m == "fists":
		m = ""
	var gun_share := float(c.loadout.get("handgun", 0.0))
	return {"melee": m, "gun": "handgun" if roll >= 1.0 - gun_share else ""}
