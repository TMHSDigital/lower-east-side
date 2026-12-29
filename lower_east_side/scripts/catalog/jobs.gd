extends RefCounted
## The jobs, as data: what a contact (contacts.gd) asks for, where, how fast, and what
## it pays. jobs/job_runner.gd runs any of them; nothing here is code per job.
##   id        the job's id; GameState.jobs_done keeps it once finished
##   contact   the contacts.gd id that offers it
##   type      &"delivery", &"getaway", &"collect", &"beat_down", &"steal_to_order" or &"defend"
##   title     the name the offer and the HUD use
##   brief     what the contact says the job is
##   rep_req   the rep level (rep.gd) needed before it is offered
##   pay       dollars to the cash on you when it is done
##   rep_gain  rep points when it is done (GameState.add_rep(points, "job"))
##   heat      heat added when it is done
##   zone      a turf zone id to credit (turf.gd, "job") when it is done, or ""
##   seconds   the whole job's time limit; 0 for none
##   steps     in order, each {kind, place, seconds, count} (see STEP_KINDS), with an
##             optional "text" (the HUD objective; a "%d" in it shows the downs or
##             seconds still to go) and "radius" (hold, metres)
## Optional:
##   repeat    true: offered again after it is done (still listed once in jobs_done)
##   cooldown  seconds before the contact offers it again after it ends either way
##   by_walk   true: pay and seconds come from the walk to the first step's place,
##             by courier.gd's pay_for() and time_for(), not from pay and seconds
##   start_heat  heat added when the job is taken (carrying for a stranger is a risk)
##   paid      the reason shown with the pay ("+$150  package delivered")
##   lines     the toasts for a failure, by why: "timeout", "busted", "downed", "wrecked", "lost";
##             and "trouble" (the roll came out trouble), "killed" (paid kill_pay), "needs"
##   spawn     what the job puts in the world, each {what, place, step, ...}:
##               what   &"car" (one parked car, the one the job wants) or &"crew" (`count`
##                      of the crew's members, hostile, tagged for the job's down steps)
##               place  where (a place, as a step's), resolved when the job starts
##               step   the step that brings them: they appear when it begins, or
##                      `delay` seconds into it
##               off    crew only: metres from the place they come from (0: right there)
##               name   crew only: a named member, with his name over his head
##             The runner removes them all when the job ends either way; a stolen car
##             stays wherever it was left.
##   against   a crew id: the job is against that crew, which turns hostile for good
##             (crews.gd) as soon as the job is taken
##   roll      a name for World.rng_for(): drawn when the job starts, with the jobs done
##             so far mixed in; under `chance` it sets the "trouble" flag
##   chance    the share of rolls that come out "trouble" (0..1)
##   kill_pay  the share of the pay left when a fighter tagged for the job was killed
##             rather than knocked out (a gun, not fists)
##   needs     "zone": only offered while the player holds a zone; until then the contact
##             says lines.needs instead of offering it
##   also_rep  rep.gd GAINS keys added on top of rep_gain when it is done
## A step may also have:
##   only_if   a flag ("trouble"): the step is skipped unless the job's roll set it
##
## A step's place is a places.gd id of one of PLACE_KINDS, or one of the PLACE_TOKENS,
## resolved to a spot when the job starts (main.gd's resolver):
##   "@drop"       a sidewalk drop-off 120 to 300 m from the contact, as the courier's runs
##   "@contact"    back to the contact who gave the job
##   "@crew_shop"  the sidewalk in front of a shop in a zone a crew holds, picked by the
##                 fixed world's "crew_shop" generator
##   "@crew_mark"  open ground in a zone a crew holds, picked by the "crew_mark" generator
##   "@my_zone"    open ground in the player's zone nearest the contact (none: no spot)
## A job's zone may be "@here": the zone of its first step's place, found at the start.

const PlaceCatalog := preload("res://scripts/catalog/places.gd")
const ContactCatalog := preload("res://scripts/catalog/contacts.gd")
const CrewCatalog := preload("res://scripts/catalog/crews.gd")
const RepCatalog := preload("res://scripts/catalog/rep.gd")

## What finishes each kind of step (job_runner.gd):
##   go        reach the place (within REACH metres)
##   carry     reach it with the job's package
##   drive_to  reach it at the wheel of a car (the job's own, when it spawned one)
##   steal_car get into a car: the job's own car when it spawned one
##   down      `count` more fighters tagged for the job downed (downs count from the
##             moment the job is on, so one put down early still counts)
##   hold      stay within the place's radius for `seconds`
const STEP_KINDS: Array[StringName] = [&"go", &"carry", &"drive_to", &"steal_car", &"down", &"hold"]
const TYPES: Array[StringName] = [&"delivery", &"getaway", &"collect", &"beat_down", &"steal_to_order", &"defend"]
const PLACE_TOKENS: Array[String] = ["@drop", "@contact", "@crew_shop", "@crew_mark", "@my_zone"]
## The places.gd kinds a step can name: each is a node on the map main.gd can find.
## Not "start" (only the player's first spot, never placed) or "cars" (a row, not a spot).
const PLACE_KINDS: Array[String] = ["business", "hustle", "contact", "safe", "garage", "parking"]
const SPAWN_KINDS: Array[StringName] = [&"car", &"crew"]
const FLAGS: Array[String] = ["trouble"]
const REACH := 3.0  # metres: close enough to a step's place to count as there
const HOLD_RADIUS := 8.0  # metres, for a hold step with no radius of its own

const ALL: Array[Dictionary] = [
	# The courier's package run, now a job: Lenny's boxes to a drop-off, paid by the walk.
	{"id": "delivery", "contact": "lenny", "type": &"delivery", "title": "Package run",
		"brief": "A box for somebody across the neighborhood. Get it there before the clock runs out.",
		"rep_req": 0, "pay": 0, "rep_gain": 2, "heat": 0.0, "zone": "", "seconds": 0.0,
		"by_walk": true, "start_heat": 6.0, "repeat": true, "cooldown": 45.0, "paid": "package delivered",
		"lines": {"timeout": "Too slow. The package is gone, and so is the pay.",
			"busted": "The cops took the package.",
			"downed": "You went down. The package is gone."},
		"steps": [{"kind": &"carry", "place": "@drop", "seconds": 0.0, "count": 0, "text": "Deliver the package"}],
		"spawn": []},
	# Lenny, rep 1: one particular truck off the curb and into a body shop.
	{"id": "steal_order", "contact": "lenny", "type": &"steal_to_order", "title": "Special order",
		"brief": "Fella wants one truck, not any truck. Orange, white stripes, parked where I'm pointing. Get it to Brisk Auto Body without a scratch.",
		"rep_req": 1, "pay": 650, "rep_gain": 40, "heat": 0.0, "zone": "", "seconds": 240.0, "paid": "special order delivered",
		"lines": {"timeout": "Buyer got tired of waiting. So did I.",
			"busted": "The cops have the truck now. Forget it.",
			"downed": "You went down. Somebody else is driving that truck now.",
			"wrecked": "The car's wrecked."},
		"steps": [
			{"kind": &"steal_car", "place": "order_car", "seconds": 0.0, "count": 0, "text": "Steal the orange truck"},
			{"kind": &"drive_to", "place": "garage", "seconds": 0.0, "count": 0, "text": "Drive it to Brisk Auto Body"}],
		"spawn": [{"what": &"car", "place": "order_car", "step": 0}]},
	# Lenny, rep 2: back rent from a shop on the crew's side. The owner pays, or calls
	# two of the crew and pays once they are down. A job against the crew.
	{"id": "collect", "contact": "lenny", "type": &"collect", "title": "Back rent",
		"brief": "Shop on the Vesper side owes my cousin. Stand in the doorway till the owner pays. If he picks up the phone, don't wait for his friends to get comfy.",
		"rep_req": 2, "pay": 1250, "rep_gain": 40, "heat": 6.0, "zone": "@here", "seconds": 180.0, "paid": "back rent collected",
		"against": "vesper", "roll": "collect", "chance": 0.5,
		"lines": {"timeout": "Took your time and came back with nothing. Great.",
			"busted": "Cops grabbed you outside the shop. Rent stays unpaid.",
			"downed": "They put you on the floor. The owner keeps his money.",
			"trouble": "The owner made a call. Two Vesper Boys just walked up."},
		"steps": [
			{"kind": &"hold", "place": "@crew_shop", "seconds": 4.0, "count": 0, "radius": 2.5, "text": "Lean on the shop owner (%d s)"},
			{"kind": &"down", "place": "@crew_shop", "seconds": 0.0, "count": 2, "only_if": "trouble", "text": "Put his friends down (%d left)"},
			{"kind": &"go", "place": "@crew_shop", "seconds": 0.0, "count": 0, "only_if": "trouble", "text": "Collect the rent"}],
		"spawn": [{"what": &"crew", "place": "@crew_shop", "step": 1, "count": 2, "off": 7.0}]},
	# Dot, rep 2: a named crew member, put down with fists. A killing pays half.
	{"id": "beat_down", "contact": "dot", "type": &"beat_down", "title": "Manners",
		"brief": "Wick Danner put his hands on one of my girls. He drinks on the Vesper side. Put him on the pavement, fists only. Sore, not buried.",
		"rep_req": 2, "pay": 900, "rep_gain": 40, "heat": 8.0, "zone": "@here", "seconds": 240.0, "paid": "Wick learned his manners",
		"against": "vesper", "kill_pay": 0.5,
		"lines": {"timeout": "Wick's gone home. So is your money.",
			"busted": "Cops got you before you got Wick.",
			"downed": "Wick put YOU on the pavement. Embarrassing.",
			"killed": "I said sore, not buried. Half, and be glad of it."},
		"steps": [{"kind": &"down", "place": "@crew_mark", "seconds": 0.0, "count": 1, "text": "Put Wick Danner down"}],
		"spawn": [{"what": &"crew", "place": "@crew_mark", "step": 0, "count": 1, "name": "Wick Danner"}]},
	# Dot, rep 3: hold a spot in a zone you hold while the crew comes at it in waves.
	{"id": "defend", "contact": "dot", "type": &"defend", "title": "Stand your ground",
		"brief": "The Vesper boys think your corner is soft. Stand on it a minute and show them it isn't.",
		"rep_req": 3, "pay": 550, "rep_gain": 40, "heat": 0.0, "zone": "", "seconds": 300.0, "paid": "corner held",
		"needs": "zone", "also_rep": [&"push_defended"],
		"lines": {"timeout": "You never showed. They'll remember that.",
			"busted": "Cops took you off your own corner. Think about that.",
			"downed": "They put you down on your own corner. Bad look.",
			"lost": "The corner's theirs now. Nothing left to stand on.",
			"needs": "Hold a corner? You don't have a corner. Get one, then we talk."},
		"steps": [
			{"kind": &"go", "place": "@my_zone", "seconds": 0.0, "count": 0, "text": "Get to your corner"},
			{"kind": &"hold", "place": "@my_zone", "seconds": 60.0, "count": 0, "radius": 8.0, "text": "Hold your corner (%d s)"}],
		"spawn": [
			{"what": &"crew", "place": "@my_zone", "step": 1, "count": 2, "delay": 3.0, "off": 24.0},
			{"what": &"crew", "place": "@my_zone", "step": 1, "count": 2, "delay": 30.0, "off": 24.0}]},
]

## The entry for a job id, or {} if there is none.
static func by_id(id: String, jobs: Array = ALL) -> Dictionary:
	for j in jobs:
		if j.id == id:
			return j
	return {}

## The jobs a contact offers, in order.
static func for_contact(contact_id: String, jobs: Array = ALL) -> Array:
	return jobs.filter(func(j): return j.contact == contact_id)

## True for a place a step may name: one of PLACE_TOKENS, or a places.gd id of one of
## PLACE_KINDS (a single spot main.gd puts on the map, so it can be found).
static func place_known(place: String) -> bool:
	return PLACE_TOKENS.has(place) or str(PlaceCatalog.by_id(place).get("kind", "")) in PLACE_KINDS

## What is wrong with a job definition, one line each; empty when it is sound. Checks
## the fields are there with the right types, the contact and every place exist, and
## every step kind is known, so a typo fails a unit test rather than a playthrough.
static func problems(job: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var id := str(job.get("id", "?"))
	for key in ["id", "contact", "title", "brief", "zone"]:
		if typeof(job.get(key)) != TYPE_STRING:
			out.append("%s: %s is not text" % [id, key])
	for key in ["rep_req", "pay", "rep_gain"]:
		if typeof(job.get(key)) != TYPE_INT or job.get(key) < 0:
			out.append("%s: %s is not a whole number >= 0" % [id, key])
	for key in ["heat", "seconds"]:
		if not typeof(job.get(key)) in [TYPE_INT, TYPE_FLOAT] or job.get(key) < 0:
			out.append("%s: %s is not a number >= 0" % [id, key])
	if not (job.get("type") is StringName and TYPES.has(job.type)):
		out.append("%s: unknown type %s" % [id, job.get("type")])
	if ContactCatalog.by_id(str(job.get("contact", ""))).is_empty():
		out.append("%s: unknown contact %s" % [id, job.get("contact")])
	var steps = job.get("steps")
	if typeof(steps) != TYPE_ARRAY or steps.is_empty():
		out.append("%s: no steps" % id)
		return out
	for i in steps.size():
		var s = steps[i]
		if typeof(s) != TYPE_DICTIONARY:
			out.append("%s step %d: not a dictionary" % [id, i])
			continue
		if not (s.get("kind") is StringName and STEP_KINDS.has(s.kind)):
			out.append("%s step %d: unknown kind %s" % [id, i, s.get("kind")])
		if typeof(s.get("place")) != TYPE_STRING or not place_known(s.place):
			out.append("%s step %d: unknown place %s" % [id, i, s.get("place")])
		if not typeof(s.get("seconds")) in [TYPE_INT, TYPE_FLOAT] or typeof(s.get("count")) != TYPE_INT:
			out.append("%s step %d: seconds or count missing" % [id, i])
		elif s.get("kind") == &"hold" and s.seconds <= 0:
			out.append("%s step %d: a hold needs seconds" % [id, i])
		elif s.get("kind") == &"down" and s.count <= 0:
			out.append("%s step %d: a down needs a count" % [id, i])
		if s.has("only_if") and (not (s.only_if is String and FLAGS.has(s.only_if)) or str(job.get("roll", "")) == ""):
			out.append("%s step %d: only_if %s needs a known flag and a roll" % [id, i, s.only_if])
	var spawn = job.get("spawn", [])
	if typeof(spawn) != TYPE_ARRAY:
		out.append("%s: spawn is not a list" % id)
		spawn = []
	for k in spawn.size():
		var e = spawn[k]
		if typeof(e) != TYPE_DICTIONARY or not (e.get("what") is StringName and SPAWN_KINDS.has(e.what)):
			out.append("%s spawn %d: unknown what %s" % [id, k, e.get("what") if e is Dictionary else e])
			continue
		if typeof(e.get("place")) != TYPE_STRING or not place_known(e.place):
			out.append("%s spawn %d: unknown place %s" % [id, k, e.get("place")])
		if typeof(e.get("step")) != TYPE_INT or e.step < 0 or e.step >= steps.size():
			out.append("%s spawn %d: no such step %s" % [id, k, e.get("step")])
		if e.what == &"crew" and (typeof(e.get("count")) != TYPE_INT or e.count < 1):
			out.append("%s spawn %d: crew needs a count" % [id, k])
	if job.has("against") and CrewCatalog.by_id(str(job.against)).is_empty():
		out.append("%s: against an unknown crew %s" % [id, job.against])
	if job.has("needs") and job.needs != "zone":
		out.append("%s: unknown need %s" % [id, job.needs])
	for key in job.get("also_rep", []):
		if not RepCatalog.GAINS.has(key):
			out.append("%s: unknown rep gain %s" % [id, key])
	if job.get("by_walk", false) and not steps.any(func(s): return typeof(s) == TYPE_DICTIONARY and s.get("place") is String and s.place != "@contact"):
		out.append("%s: paid by the walk but no step goes anywhere" % id)
	return out
