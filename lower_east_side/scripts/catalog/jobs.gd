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
##             optional "text" (the HUD objective) and "radius" (hold, metres)
## Optional:
##   repeat    true: offered again after it is done (still listed once in jobs_done)
##   cooldown  seconds before the contact offers it again after it ends either way
##   by_walk   true: pay and seconds come from the walk to the first step's place,
##             by courier.gd's pay_for() and time_for(), not from pay and seconds
##   start_heat  heat added when the job is taken (carrying for a stranger is a risk)
##   paid      the reason shown with the pay ("+$150  package delivered")
##   lines     the toasts for a failure, by why: "timeout", "busted", "downed"
##   spawn     what the job puts in the world (people, cars); job_runner.gd ignores it
##             for now, jobs/ fills it in with the jobs that need it
##
## A step's place is a places.gd id, or one of the PLACE_TOKENS, resolved to a spot when
## the job starts (main.gd's resolver):
##   "@drop"     a sidewalk drop-off 120 to 300 m from the contact, as the courier's runs
##   "@contact"  back to the contact who gave the job

const PlaceCatalog := preload("res://scripts/catalog/places.gd")
const ContactCatalog := preload("res://scripts/catalog/contacts.gd")

## What finishes each kind of step (job_runner.gd):
##   go        reach the place (within REACH metres)
##   carry     reach it with the job's package
##   drive_to  reach it at the wheel of a car
##   steal_car get into a car
##   down      `count` fighters tagged for the job downed
##   hold      stay within the place's radius for `seconds`
const STEP_KINDS: Array[StringName] = [&"go", &"carry", &"drive_to", &"steal_car", &"down", &"hold"]
const TYPES: Array[StringName] = [&"delivery", &"getaway", &"collect", &"beat_down", &"steal_to_order", &"defend"]
const PLACE_TOKENS: Array[String] = ["@drop", "@contact"]
const REACH := 3.0  # metres: close enough to a step's place to count as there
const HOLD_RADIUS := 8.0  # metres, for a hold step with no radius of its own

const ALL: Array[Dictionary] = [
	# The courier's package run, now a job: Lenny's boxes to a drop-off, paid by the walk.
	{"id": "delivery", "contact": "lenny", "type": &"delivery", "title": "Package run",
		"brief": "A box for somebody across the neighbourhood. Get it there before the clock runs out.",
		"rep_req": 0, "pay": 0, "rep_gain": 2, "heat": 0.0, "zone": "", "seconds": 0.0,
		"by_walk": true, "start_heat": 6.0, "repeat": true, "cooldown": 45.0, "paid": "package delivered",
		"lines": {"timeout": "Too slow. The package is gone, and so is the pay.",
			"busted": "The cops took the package.",
			"downed": "You went down. The package is gone."},
		"steps": [{"kind": &"carry", "place": "@drop", "seconds": 0.0, "count": 0, "text": "Deliver the package"}],
		"spawn": []},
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

## True for a place a step may name: a places.gd id or one of PLACE_TOKENS.
static func place_known(place: String) -> bool:
	return PLACE_TOKENS.has(place) or not PlaceCatalog.by_id(place).is_empty()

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
	if not TYPES.has(job.get("type")):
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
		if not STEP_KINDS.has(s.get("kind")):
			out.append("%s step %d: unknown kind %s" % [id, i, s.get("kind")])
		if typeof(s.get("place")) != TYPE_STRING or not place_known(s.place):
			out.append("%s step %d: unknown place %s" % [id, i, s.get("place")])
		if not typeof(s.get("seconds")) in [TYPE_INT, TYPE_FLOAT] or typeof(s.get("count")) != TYPE_INT:
			out.append("%s step %d: seconds or count missing" % [id, i])
		elif s.kind == &"hold" and s.seconds <= 0:
			out.append("%s step %d: a hold needs seconds" % [id, i])
		elif s.kind == &"down" and s.count <= 0:
			out.append("%s step %d: a down needs a count" % [id, i])
	if job.get("by_walk", false) and not steps.any(func(s): return typeof(s) == TYPE_DICTIONARY and s.get("place") is String and s.place != "@contact"):
		out.append("%s: paid by the walk but no step goes anywhere" % id)
	return out
