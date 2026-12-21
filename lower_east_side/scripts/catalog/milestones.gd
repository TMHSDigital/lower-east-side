extends RefCounted
## The empire's milestones, as data: each has an id, a title, a one-line description
## and the milestone of the build (M1, M2...) it belongs to. Whether one is reached is
## a pure function of a state snapshot (snapshot()), so the rules can be tested without
## a running game. GameState keeps the ids reached in `milestones` (saved) and fires
## `milestone_reached` once for each; the HUD's goal line shows the next active one.
##
## Only milestones whose `milestone` is at most CURRENT are active: the later ones are
## defined so saves and the HUD already know them, but nothing checks them yet.

## The build's milestone: M1, the slice. Raise it when a milestone's systems land.
const CURRENT := 1
## What "established" asks for, counting the stash: the old single goal.
const ESTABLISHED_CASH := 2000

const ALL := [
	{"id": "first_business", "title": "First business", "desc": "You own a business on the block.", "milestone": 1},
	{"id": "established", "title": "Established", "desc": "A business and $2,000 to your name, the stash counted.", "milestone": 1},
	{"id": "first_block", "title": "First block", "desc": "A zone of the neighbourhood is yours.", "milestone": 1},
	{"id": "crew_beaten", "title": "Crew beaten", "desc": "A rival crew holds no blocks.", "milestone": 2},
	{"id": "run_the_neighbourhood", "title": "Run the neighbourhood", "desc": "Every zone on the map is yours.", "milestone": 3},
]

## The milestone with this id, or {} if there is none.
static func by_id(id: String) -> Dictionary:
	for m in ALL:
		if m.id == id:
			return m
	return {}

## Whether a milestone is in play in this build (M1 checks only the first three).
static func is_active(m: Dictionary) -> bool:
	return int(m.get("milestone", 99)) <= CURRENT

## The active milestones, in catalog order.
static func active() -> Array:
	var out := []
	for m in ALL:
		if is_active(m):
			out.append(m)
	return out

## What the conditions read, from GameState (or anything with the same fields): the
## businesses owned, cash on you plus the stash, the zones you hold, the zones a crew
## holds and the zones on the map. Plain numbers, so the conditions stay pure.
static func snapshot(state) -> Dictionary:
	var blocks := 0
	var crew_blocks := 0
	for z in state.turf:
		var owner = state.turf[z].get("owner", "")
		if owner == "player":
			blocks += 1
		elif typeof(owner) == TYPE_STRING and owner != "":
			crew_blocks += 1
	return {"owned": state.owned.size(), "cash_total": state.cash_total(), "blocks": blocks,
		"crew_blocks": crew_blocks, "zones": state.turf.size()}

## Owning any business.
static func first_business(s: Dictionary) -> bool:
	return int(s.get("owned", 0)) > 0

## Owning a business and having ESTABLISHED_CASH, the stash counted: today's goal.
static func established(s: Dictionary) -> bool:
	return int(s.get("owned", 0)) > 0 and int(s.get("cash_total", 0)) >= ESTABLISHED_CASH

## Holding any zone.
static func first_block(s: Dictionary) -> bool:
	return int(s.get("blocks", 0)) > 0

## No crew holds a zone any more, and you hold some (on a map with zones). M2.
static func crew_beaten(s: Dictionary) -> bool:
	return int(s.get("zones", 0)) > 0 and int(s.get("crew_blocks", 0)) == 0 and int(s.get("blocks", 0)) > 0

## Every zone on the map is yours. M3.
static func run_the_neighbourhood(s: Dictionary) -> bool:
	return int(s.get("zones", 0)) > 0 and int(s.get("blocks", 0)) >= int(s.get("zones", 0))

## Whether the milestone with this id is met in snapshot s. Unknown ids never are.
static func met(id: String, s: Dictionary) -> bool:
	match id:
		"first_business":
			return first_business(s)
		"established":
			return established(s)
		"first_block":
			return first_block(s)
		"crew_beaten":
			return crew_beaten(s)
		"run_the_neighbourhood":
			return run_the_neighbourhood(s)
	return false

## The active milestones met in s that aren't in `reached` yet, in catalog order.
static func newly_met(reached: Array, s: Dictionary) -> Array:
	var out := []
	for m in active():
		if not reached.has(m.id) and met(m.id, s):
			out.append(m.id)
	return out

## The first active milestone not reached, or {} once they all are.
static func next_active(reached: Array) -> Dictionary:
	for m in active():
		if not reached.has(m.id):
			return m
	return {}

## The progress part of the HUD line for one milestone: "Established: $1,540 / $2,000".
static func progress_text(m: Dictionary, s: Dictionary) -> String:
	match String(m.get("id", "")):
		"first_business":
			return "%s: buy a business" % m.title
		"established":
			var money := "%s: $%s / $%s" % [m.title, commas(int(s.get("cash_total", 0))), commas(ESTABLISHED_CASH)]
			return money if first_business(s) else money + "  +  own a business"
		"first_block":
			return "%s: take a zone" % m.title
	return String(m.get("title", ""))

## The HUD's goal line: the next active milestone and its progress, or how many are done
## once all of them are.
static func hud_line(reached: Array, s: Dictionary) -> String:
	var m := next_active(reached)
	if m.is_empty():
		var n := active().size()
		return "Slice milestones done: %d/%d" % [n, n]
	return "NEXT  " + progress_text(m, s)

## A whole number with thousands separators: 12,500.
static func commas(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out
