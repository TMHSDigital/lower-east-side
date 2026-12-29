extends Node
## Global run state: cash, heat, owned businesses. Autoloaded as GameState.

const BusinessCatalog := preload("res://scripts/catalog/businesses.gd")
const RepCatalog := preload("res://scripts/catalog/rep.gd")
const MilestoneCatalog := preload("res://scripts/catalog/milestones.gd")
const Look := preload("res://scripts/look.gd")
const ShopCatalog := preload("res://scripts/catalog/shops.gd")
signal cash_changed(amount: int)
signal stash_changed(amount: int)
signal heat_changed(heat: float)
signal toast(text: String)
signal busted(lost: int)
## The player went down: &"knocked_out", &"killed" or &"busted". Jobs listen to fail.
signal player_downed(outcome: StringName)
## Fires once per run for each milestone reached (catalog/milestones.gd), never for one
## a loaded save already had: the HUD's banner, results.gd's panel and the autosave.
signal milestone_reached(id: String)
## Fires once for every rep level reached, so a gain that skips a level fires for each.
signal rep_level_up(level: int)
## Any rep change, for the HUD readout.
signal rep_changed(rep: int)
## A business was bought (turf.gd counts it toward its zone).
signal business_added(id: String)
## A save was just read into GameState (load_save). Nodes built before the load (the
## player is a child of main.tscn, so its _ready runs before Main reads the save) take
## their save-backed state from here, not from _ready.
signal loaded
## GameState went back to a fresh run (reset). Fires before `loaded` when it is load_save
## that resets, so what follows it clears first and then takes the save's.
signal was_reset

const SaveGame := preload("res://scripts/save_game.gd")

const GOAL_CASH := MilestoneCatalog.ESTABLISHED_CASH  # the "established" milestone, the old single goal
const HEAT_DECAY_PER_SEC := 1.2
const HEAT_DECAY_DELAY := 6.0  # seconds after a crime before heat starts dropping
const BUST_GRACE := 3.0  # seconds after a bust during which further busts are ignored
## Where Noticed, Wanted, Hunted and Manhunt start (levels 1 to 4).
const HEAT_LEVELS := [25.0, 50.0, 75.0, 100.0]
const HEAT_MAX := 150.0
## Ordinary crimes stop here, just under Manhunt: only violence against the police,
## gunfire and killing (heat events that say so) take you to the top level.
const HUNTED_CEILING := 99.5

var cash := 0
var heat := 0.0
var owned := {}  # business id -> true
var milestones: Array = []  # ids of the milestones reached (catalog/milestones.gd), saved
## True while the title screen (ui/title_screen.gd) or the character creator is up: the run isn't being played,
## so the clock, heat and milestones stand still. main.gd sets it.
var on_title := false
## Milestones reached are recorded without banners (screenshot poses other than the
## milestone one, so a pose's frame shows only what it is for). main.gd sets it.
var quiet_milestones := false
## How the next load of the main scene starts: &"create" opens the character creator for a
## new run and leaves the saved one alone (a new empire from the title, a new run),
## &"title" shows the title (quit to title). main.gd reads and clears it; &"" leaves it to
## the launch switches.
var start_mode := &""
const MILESTONE_POLL := 0.5  # seconds between milestone checks (turf and the stash change elsewhere)
var _milestone_poll := 0.0
var elapsed := 0.0  # seconds of play in this run (pauses with the game)
var busts := 0
# How the run was played, for the results screen.
var cars_hit := 0
var goods_sold := 0
var hands_won := 0
var hands_lost := 0
## The job on (jobs/job_runner.gd), or {} for none: {"id", "step", "left" (seconds,
## -1 untimed), "places" ([x, z] per step), "pay", "held", "downs", "package"}. It is
## saved, but a job is never resumed: loading drops it and says so (JOB_DROPPED_NOTICE).
var job := {}
var job_wait := {}  # job id -> seconds before its contact offers it again
var dropped_job := ""  # the id of the job a loaded save was on, which loading dropped
const JOB_DROPPED_NOTICE := "The job you were on when the game was saved is off. The contact will offer it again."
var deliveries := 0  # package runs delivered (the job "delivery"), for the results screen
var wallets := 0  # wallets lifted (pickpocket.gd)
var tags: Array[Vector2] = []  # where the crew's tags are up (graffiti.gd's spots), saved with the run
var heat_scale := 1.0  # share of a crime's heat that counts; day_night.gd lowers it at night
# The empire (since save version 2). Empty until the M1 systems fill them in.
var stash := 0  # cash kept safe at home; a bust or a death takes only what is on you
var rep := 0  # how well known the player is on the street
var crews := {}  # crew id -> {"hostile": bool}
var turf := {}  # zone id -> {"owner": String, "control": float 0..100, "biz": business ids counted there}
var protection := {}  # zone id -> dollars waiting at the zone's protection point (world/protection_point.gd)
const CALM_DEFAULT := 9999.0
var since_defense := CALM_DEFAULT  # seconds since the player last beat a push (world/pushes.gd)
var weapons: Array = []  # ids of the weapons owned
var ammo := {}  # weapon id -> rounds
var jobs_done: Array = []  # ids of the jobs finished
var job_runs := {}  # job id -> how often it was done
var contacts_met: Array = []  # ids of the contacts met
var hp := FULL_HP  # the player's health when the run was saved (player.gd's save_health())
const FULL_HP := 100.0
## The push that was on when the run was saved: {"zone", "crew", "left" (seconds), "standing"}, or {}.
## world/pushes.gd fills it in for a save and takes it up again after loading.
var push := {}
var thanked := {}  # what the block has thanked the player for (world/hydrants.gd): {"day": int, "for": [names]}
var pos: Array = []  # [x, y, z] where the player stood when the run was saved, or [] for the start
var business_levels := {}  # business id -> upgrade level
var bills := {}  # business id -> {"owed": dollars, "day": the last day settled}
var turf_rev := 0  # the newest crew revision (crews.gd TURF_REV) this run's turf has been set up with
var look: Dictionary = Look.DEFAULT.duplicate(true)  # how the player looks (look.gd)
var last_look := {}  # how the player looked in the run before this one, or {}; not saved
var closet: Dictionary = Look.clean_closet({}, Look.DEFAULT)  # the clothes owned: part -> its colors
## Whether this run has had its one free visit to the whole creator: at its start, or, in a run
## from before the creator, later on.
var look_offered := false
var coffee := false  # has a cup of coffee on them, bought by the bodega (coffee_box.gd)
var wrench := false  # Curtis Boone's spare: opens hydrants (world/hydrants.gd)
var spray_cap := false  # has one on them
var flat_told := false  # has been told once what to do about a flat tire
var tip_until := -1.0  # until this moment of play the minimap shows where the patrol cars are, however far
var queued_toast := ""  # a notice raised before the HUD exists (the old-save one); main.gd shows it once the HUD is up
var run_seed := 0  # weather, car alarms and the fence's wanted item; places come from world.gd
var _since_crime := 999.0
var _bust_grace := 0.0

func add_cash(amount: int, reason := "") -> void:
	cash = max(cash + amount, 0)
	cash_changed.emit(cash)
	if reason != "":
		toast.emit(("+$%d  %s" if amount >= 0 else "-$%d  %s") % [abs(amount), reason])
	check_milestones()

## Records a business as owned. Buying one can reach a milestone (and "established"
## when the cash left over is already enough), so check here as well as on income.
func add_business(id: String) -> void:
	if id == "":
		return  # a business that was never configured owns nothing
	owned[id] = true
	add_rep_for(&"business")
	business_added.emit(id)
	check_milestones()

## True for a moment after a bust, so things the bust cut short can skip their penalties.
func just_busted() -> bool:
	return _bust_grace > 0.0

## Records every active milestone met now and not reached before, in catalog order,
## and fires milestone_reached for each (quietly, without the signal, while
## quiet_milestones is on). Nothing happens on the title. Returns the ids recorded.
func check_milestones() -> Array:
	if on_title:
		return []
	var found := MilestoneCatalog.newly_met(milestones, MilestoneCatalog.snapshot(self))
	for id in found:
		milestones.append(id)
		print("MILESTONE %s" % id)
		if not quiet_milestones:
			milestone_reached.emit(id)
	return found

## Records, without any signal, every active milestone already met: a loaded save
## never replays a banner, and a save from before milestones gets the ones it earned.
func catch_up_milestones() -> void:
	for id in MilestoneCatalog.newly_met(milestones, MilestoneCatalog.snapshot(self)):
		milestones.append(id)

## Whether the milestone with this id has been reached in this run.
func reached(id: String) -> bool:
	return milestones.has(id)

## Cash on you plus the stash: what the "established" milestone counts.
func cash_total() -> int:
	return cash + stash

## Moves up to `amount` of the cash on you into the stash, where a bust, a knockout
## or a death can't reach it. Never moves more than you carry.
func deposit(amount: int) -> void:
	var n := clampi(amount, 0, cash)
	if n == 0:
		return
	cash -= n
	stash += n
	cash_changed.emit(cash)
	stash_changed.emit(stash)

## Moves up to `amount` of the stash back into the cash on you.
func withdraw(amount: int) -> void:
	var n := clampi(amount, 0, stash)
	if n == 0:
		return
	stash -= n
	cash += n
	cash_changed.emit(cash)
	stash_changed.emit(stash)

## Pays from the cash on you first, then from the stash, but only at a business you
## own (or the safe spot): elsewhere the stash is out of reach. False, and nothing
## taken, when that isn't enough.
func spend_anywhere(amount: int, at_owned_business: bool) -> bool:
	var reach := cash + (stash if at_owned_business else 0)
	if amount < 0 or reach < amount:
		return false
	var from_cash := mini(amount, cash)
	var from_stash := amount - from_cash
	cash -= from_cash
	stash -= from_stash
	cash_changed.emit(cash)
	if from_stash > 0:
		stash_changed.emit(stash)
	return true

func spend(amount: int) -> bool:
	if cash < amount:
		return false
	cash -= amount
	cash_changed.emit(cash)
	return true

## Adds (or with a negative amount takes off) heat. A crime's heat counts at
## heat_scale (less at night) unless `scaled` is false: a gunshot is loud at any hour.
## Ordinary heat stops at HUNTED_CEILING, unless `to_top` (or heat is already past
## it, in a Manhunt): then it goes as high as HEAT_MAX.
func add_heat(amount: float, scaled := true, to_top := false) -> void:
	var add := amount * heat_scale if amount > 0.0 and scaled else amount
	var cap := HEAT_MAX if to_top or heat > HUNTED_CEILING else HUNTED_CEILING
	heat = clampf(heat + add, 0.0, maxf(cap, heat) if add > 0.0 else HEAT_MAX)
	_since_crime = 0.0
	heat_changed.emit(heat)

## Heat for one named act, from StreetRules.HEAT_EVENTS (assaulting a cop, a gunshot,
## a killing, a stolen car...). An event with a `level` lifts heat to at least that
## level's start first, so hitting a cop is a Manhunt at once whatever the heat was.
## Unknown events are ignored (and reported), not guessed at.
func add_heat_event(event: StringName) -> void:
	var rules: Dictionary = load("res://scripts/street_rules.gd").HEAT_EVENTS.get(event, {})
	if rules.is_empty():
		push_warning("unknown heat event %s" % event)
		return
	var level := int(rules.get("level", 0))
	if level > 0:
		heat = maxf(heat, HEAT_LEVELS[level - 1])
	add_heat(float(rules.get("heat", 0.0)), bool(rules.get("scaled", true)), bool(rules.get("top", false)))

## Adds (or with a negative amount takes off) rep, never below 0, and fires
## `rep_level_up` for each level crossed upward (falling gives no banner).
func add_rep(points: int, why := "") -> void:
	var before := RepCatalog.level_for(rep)
	rep = maxi(rep + points, 0)
	if why != "":
		print("REP %+d (%s) -> %d" % [points, why, rep])
	rep_changed.emit(rep)
	for lvl in range(before + 1, RepCatalog.level_for(rep) + 1):
		rep_level_up.emit(lvl)

## Adds the rep an event is worth (RepCatalog.GAINS), so call sites name the event.
func add_rep_for(key: StringName) -> void:
	if not RepCatalog.GAINS.has(key):
		push_warning("unknown rep event %s" % key)
		return
	add_rep(int(RepCatalog.GAINS[key]), String(key))

func rep_level() -> int:
	return RepCatalog.level_for(rep)

## Takes every weapon and round. Goes through the player's inventory when there is one
## (so the HUD and save follow), else clears the saved lists directly.
func strip_weapons() -> void:
	var player := get_tree().get_first_node_in_group("player") if is_inside_tree() else null
	if player != null and player.get("inventory") != null:
		player.inventory.strip_all()
	weapons = []
	ammo = {}

func bust(from_downing := false) -> void:
	# Several cops can reach the player in the same moment; one arrest per chase.
	if _bust_grace > 0.0:
		return
	# A player already on the ground has had their outcome; no second one on top.
	if not from_downing:
		var who := get_tree().get_first_node_in_group("player") if is_inside_tree() else null
		if who != null and who.get("health") != null and who.health.is_down():
			return
	_bust_grace = BUST_GRACE
	busts += 1
	add_rep_for(&"bust")
	var lost := int(cash * 0.5)
	cash -= lost
	heat = 0.0
	strip_weapons()  # an arrest takes the weapons too; the stash stays
	cash_changed.emit(cash)
	heat_changed.emit(heat)
	busted.emit(lost)
	player_downed.emit(&"busted")

## Keeps heat from cooling for now, as a fresh crime would, without adding any: the
## police are on your car (cop_director.gd, while vehicles/pursuit.gd is chasing).
func hold_heat() -> void:
	var was_cooling := heat_cooling()
	_since_crime = 0.0
	if was_cooling:
		heat_changed.emit(heat)  # the HUD drops its "(cooling)"

## The police lose interest: whoever they were after is lying on the ground (combat/outcomes.gd).
func forget_heat() -> void:
	if heat > 0.0:
		heat = 0.0
		heat_changed.emit(heat)

## Takes heat off straight away (laying low), never below zero.
func cool(amount: float) -> void:
	if heat <= 0.0:
		return
	heat = maxf(heat - amount, 0.0)
	heat_changed.emit(heat)

## Whether heat is going down on its own right now: there's heat and the last crime
## was long enough ago (#69). Laying low cools it too; the business prompt says so.
func heat_cooling() -> bool:
	return heat > 0.0 and _since_crime > HEAT_DECAY_DELAY

## 0 Calm, 1 Noticed, 2 Wanted (cops on foot), 3 Hunted (more of them), 4 Manhunt
## (armed police), by HEAT_LEVELS.
func heat_level() -> int:
	for i in range(HEAT_LEVELS.size() - 1, -1, -1):
		if heat >= HEAT_LEVELS[i]:
			return i + 1
	return 0

## What GameState keeps in the save file.
func to_save() -> Dictionary:
	return {"cash": cash, "owned": owned.keys(), "milestones": milestones,
		"elapsed": elapsed, "busts": busts, "seed": run_seed, "heat": heat,
		"cars_hit": cars_hit, "goods_sold": goods_sold, "hands_won": hands_won, "hands_lost": hands_lost,
		"job": job, "job_wait": job_wait, "deliveries": deliveries, "wallets": wallets,
		"tags": tags.map(func(p: Vector2): return [p.x, p.y]),
			"stash": stash, "rep": rep, "crews": crews, "turf": turf, "weapons": weapons, "ammo": ammo,
			"jobs_done": jobs_done, "contacts_met": contacts_met, "pos": pos, "business_levels": business_levels,
			"protection": protection, "since_defense": since_defense, "hp": hp, "push": push, "thanked": thanked,
			"job_runs": job_runs, "bills": bills, "turf_rev": turf_rev,
			"look": look, "closet": closet, "look_offered": look_offered, "coffee": coffee, "wrench": wrench, "spray_cap": spray_cap, "flat_told": flat_told}

## True if a tag is up at the spot p (within a metre, so a save's rounding still matches).
func tagged_at(p: Vector2) -> bool:
	return tags.any(func(q: Vector2): return q.distance_to(p) < 1.0)

## Tag spots from a save ([[x, z], ...]); anything else in the list is skipped.
static func saved_tags(list) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if typeof(list) != TYPE_ARRAY:
		return out
	for item in list:
		if typeof(item) == TYPE_ARRAY and item.size() == 2 and typeof(item[0]) in [TYPE_INT, TYPE_FLOAT] and typeof(item[1]) in [TYPE_INT, TYPE_FLOAT]:
			out.append(Vector2(float(item[0]), float(item[1])))
	return out

## Restores a run from SaveGame.read(). Bad or missing fields keep their defaults.
func load_save(d: Dictionary) -> void:
	reset()
	cash = maxi(SaveGame.num(d, "cash"), 0)
	if typeof(d.get("owned")) == TYPE_ARRAY:
		for id in d.owned:
			if typeof(id) == TYPE_STRING:
				# Saves from before the catalog stored display names ("BODEGA").
				var named := BusinessCatalog.id_for_name(id)
				owned[named if named != "" else id] = true
	milestones = saved_milestones(d.get("milestones"))
	# A save from before milestones that had reached the old goal is established.
	if typeof(d.get("goal_done")) == TYPE_BOOL and d.goal_done and not milestones.has("established"):
		milestones.append("established")
	var secs = d.get("elapsed")
	elapsed = maxf(float(secs), 0.0) if typeof(secs) in [TYPE_INT, TYPE_FLOAT] else 0.0
	run_seed = SaveGame.num(d, "seed")
	busts = maxi(SaveGame.num(d, "busts"), 0)
	cars_hit = maxi(SaveGame.num(d, "cars_hit"), 0)
	goods_sold = maxi(SaveGame.num(d, "goods_sold"), 0)
	hands_won = maxi(SaveGame.num(d, "hands_won"), 0)
	hands_lost = maxi(SaveGame.num(d, "hands_lost"), 0)
	deliveries = maxi(SaveGame.num(d, "deliveries"), 0)
	wallets = maxi(SaveGame.num(d, "wallets"), 0)
	tags = saved_tags(d.get("tags"))
	stash = maxi(SaveGame.num(d, "stash"), 0)
	rep = maxi(SaveGame.num(d, "rep"), 0)
	crews = saved_crews(d.get("crews"))
	turf = saved_turf(d.get("turf"))
	weapons = saved_strings(d.get("weapons"))
	ammo = saved_counts(d.get("ammo"))
	jobs_done = saved_strings(d.get("jobs_done"))
	job_runs = saved_counts(d.get("job_runs"))
	bills = saved_bills(d.get("bills"))
	turf_rev = maxi(SaveGame.num(d, "turf_rev"), 0)
	contacts_met = saved_strings(d.get("contacts_met"))
	pos = saved_pos(d.get("pos"))
	look = Look.clean(d.get("look"))
	closet = Look.clean_closet(d.get("closet"), look)
	look_offered = typeof(d.get("look_offered")) == TYPE_BOOL and d.look_offered
	coffee = typeof(d.get("coffee")) == TYPE_BOOL and d.coffee
	wrench = typeof(d.get("wrench")) == TYPE_BOOL and d.wrench
	spray_cap = typeof(d.get("spray_cap")) == TYPE_BOOL and d.spray_cap
	flat_told = typeof(d.get("flat_told")) == TYPE_BOOL and d.flat_told
	business_levels = saved_counts(d.get("business_levels"))
	protection = saved_counts(d.get("protection"))
	var calm = d.get("since_defense")
	since_defense = maxf(float(calm), 0.0) if typeof(calm) in [TYPE_INT, TYPE_FLOAT] else CALM_DEFAULT
	hp = saved_hp(d.get("hp"))
	push = saved_push(d.get("push"))
	thanked = saved_thanks(d.get("thanked"))
	job_wait = saved_waits(d.get("job_wait"))
	# A job on when the run was saved is not resumed (its people and cars are gone);
	# a package run from a save before jobs counts as one.
	dropped_job = saved_job_id(d.get("job"))
	if dropped_job == "" and typeof(d.get("package")) == TYPE_DICTIONARY and not d.package.is_empty():
		dropped_job = "delivery"
	if dropped_job != "":
		queued_toast = JOB_DROPPED_NOTICE if queued_toast == "" else queued_toast + "\n" + JOB_DROPPED_NOTICE
	# Heat comes back too, so quitting isn't a way to shake the cops. It waits the
	# usual delay before cooling, as if the last crime had just happened.
	var h = d.get("heat")
	heat = clampf(float(h), 0.0, HEAT_MAX) if typeof(h) in [TYPE_INT, TYPE_FLOAT] else 0.0
	if heat > 0.0:
		_since_crime = 0.0
	catch_up_milestones()  # after turf and the stash, which the conditions read
	cash_changed.emit(cash)
	stash_changed.emit(stash)
	rep_changed.emit(rep)
	heat_changed.emit(heat)
	loaded.emit()

## Milestone ids from a save: known ids only (catalog/milestones.gd), each once.
static func saved_milestones(list) -> Array:
	return saved_strings(list).filter(func(id): return not MilestoneCatalog.by_id(id).is_empty())

## A list of strings from a save; other entries are skipped.
static func saved_strings(list) -> Array:
	var out := []
	if typeof(list) == TYPE_ARRAY:
		for item in list:
			if typeof(item) == TYPE_STRING and not out.has(item):
				out.append(item)
	return out

## A map of id -> whole number >= 0 from a save (ammo, business levels); bad entries are skipped.
static func saved_counts(d) -> Dictionary:
	var out := {}
	if typeof(d) == TYPE_DICTIONARY:
		for k in d:
			if typeof(k) == TYPE_STRING and typeof(d[k]) in [TYPE_INT, TYPE_FLOAT]:
				out[k] = maxi(int(d[k]), 0)
	return out

## Bills from a save: business id -> {"owed": whole dollars >= 0, "day": int >= 0}. One
## without a day that makes sense is dropped: business.gd's restore() then settles that
## business up to today, where a made-up day 0 would bill it at once.
static func saved_bills(d) -> Dictionary:
	var out := {}
	if typeof(d) == TYPE_DICTIONARY:
		for k in d:
			if typeof(k) == TYPE_STRING and typeof(d[k]) == TYPE_DICTIONARY:
				var day = d[k].get("day")
				if typeof(day) in [TYPE_INT, TYPE_FLOAT] and day >= 0 and day < 1e9:
					out[k] = {"owed": maxi(SaveGame.num(d[k], "owed"), 0), "day": int(day)}
	return out

## Crew standings from a save: crew id -> {"hostile": bool}.
static func saved_crews(d) -> Dictionary:
	var out := {}
	if typeof(d) == TYPE_DICTIONARY:
		for k in d:
			if typeof(k) == TYPE_STRING and typeof(d[k]) == TYPE_DICTIONARY:
				var h = d[k].get("hostile")
				out[k] = {"hostile": typeof(h) == TYPE_BOOL and h}
	return out

## Turf from a save: zone id -> {"owner": String, "control": float 0..100, "biz":
## the business ids already counted toward the zone, so none counts twice}.
static func saved_turf(d) -> Dictionary:
	var out := {}
	if typeof(d) == TYPE_DICTIONARY:
		for k in d:
			if typeof(k) == TYPE_STRING and typeof(d[k]) == TYPE_DICTIONARY:
				var z: Dictionary = d[k]
				var c = z.get("control")
				out[k] = {"owner": z.owner if typeof(z.get("owner")) == TYPE_STRING else "",
					"control": clampf(float(c), 0.0, 100.0) if typeof(c) in [TYPE_INT, TYPE_FLOAT] else 0.0,
					"biz": saved_strings(z.get("biz"))}
	return out

## A saved position [x, y, z], or [] if it isn't three finite numbers.
static func saved_pos(p) -> Array:
	if typeof(p) == TYPE_ARRAY and p.size() == 3 and p.all(func(v): return typeof(v) in [TYPE_INT, TYPE_FLOAT] and is_finite(v)):
		return [float(p[0]), float(p[1]), float(p[2])]
	return []

## The id of the job a save was on, or "" for none (or nothing that makes sense).
static func saved_job_id(j) -> String:
	if typeof(j) != TYPE_DICTIONARY or typeof(j.get("id")) != TYPE_STRING:
		return ""
	return j.id

## Health from a save: 1 to FULL_HP, and all of it when it isn't there (a save from before #133) or
## makes no sense.
static func saved_hp(v) -> float:
	return clampf(float(v), 1.0, FULL_HP) if typeof(v) in [TYPE_INT, TYPE_FLOAT] and is_finite(v) and v > 0.0 else FULL_HP

## A push from a save, or {} for none or one with something missing. Whether its zone is still there
## and still the player's is for world/pushes.gd to see.
static func saved_push(d) -> Dictionary:
	if typeof(d) != TYPE_DICTIONARY or typeof(d.get("zone")) != TYPE_STRING or typeof(d.get("crew")) != TYPE_STRING:
		return {}
	for key in ["left", "standing"]:
		if not typeof(d.get(key)) in [TYPE_INT, TYPE_FLOAT] or not is_finite(d[key]) or d[key] <= 0.0:
			return {}
	return {"zone": d.zone, "crew": d.crew, "left": float(d.left), "standing": int(d.standing)}

## What the block has thanked for, and on which day, from a save; {} if it makes no sense.
static func saved_thanks(d) -> Dictionary:
	if typeof(d) != TYPE_DICTIONARY or not typeof(d.get("day")) in [TYPE_INT, TYPE_FLOAT] or not is_finite(d.day) or d.day < 0 or d.day >= 1e9:
		return {}
	return {"day": int(d.day), "for": saved_strings(d.get("for"))}

## Job cooldowns from a save: job id -> seconds > 0; bad entries are skipped.
static func saved_waits(d) -> Dictionary:
	var out := {}
	if typeof(d) == TYPE_DICTIONARY:
		for k in d:
			if typeof(k) == TYPE_STRING and typeof(d[k]) in [TYPE_INT, TYPE_FLOAT] and d[k] > 0.0:
				out[k] = float(d[k])
	return out

## Back to a fresh run: no cash, no heat, nothing owned.
func reset() -> void:
	cash = 0
	heat = 0.0
	owned = {}
	milestones = []
	_milestone_poll = 0.0
	elapsed = 0.0
	run_seed = 0
	busts = 0
	cars_hit = 0
	goods_sold = 0
	hands_won = 0
	hands_lost = 0
	job = {}
	job_wait = {}
	dropped_job = ""
	deliveries = 0
	wallets = 0
	tags.clear()
	stash = 0
	rep = 0
	crews = {}
	turf = {}
	weapons = []
	ammo = {}
	jobs_done = []
	job_runs = {}
	bills = {}
	turf_rev = 0
	contacts_met = []
	pos = []
	hp = FULL_HP
	push = {}
	thanked = {}
	look = Look.DEFAULT.duplicate(true)
	closet = Look.clean_closet({}, look)
	look_offered = false
	coffee = false
	wrench = false
	spray_cap = false
	flat_told = false
	tip_until = -1.0
	business_levels = {}
	protection = {}
	since_defense = CALM_DEFAULT
	_since_crime = 999.0
	_bust_grace = 0.0
	cash_changed.emit(cash)
	stash_changed.emit(stash)
	rep_changed.emit(rep)
	heat_changed.emit(heat)
	was_reset.emit()

## Drops a notice the last run left for the HUD (a dropped job, the old-save one), so
## a brand-new run doesn't open with it. Not part of reset(): main.gd resets after
## SaveGame.read() may have queued the old-save notice for the run it starts.
func forget_notices() -> void:
	queued_toast = ""
	dropped_job = ""

## Clears the run and builds the city again for a new one, which starts in the character
## creator. The saved run stays where it is until Start there (begin_run()).
## `restart` false skips the scene reload (for tests).
func new_run(restart := true) -> void:
	last_look = look.duplicate(true)
	reset()
	forget_notices()
	start_mode = &"create"
	if restart:
		get_tree().paused = false
		get_tree().reload_current_scene()

## Start in the character creator: the run saved before is kept as the backup file
## (SaveGame.back_up()), and the new one takes this look. If no backup can be made nothing
## changes and this returns false.
func begin_run(chosen: Dictionary) -> bool:
	if not SaveGame.back_up():
		return false
	look = Look.clean(chosen)
	closet = Look.clean_closet({}, look)
	look_offered = true
	return true

## Pays for a new look at a shop (catalog/shops.gd) of this kind with the cash on you, and puts
## what was bought in the closet. Only what that shop sells changes. False, and nothing
## changed, when the cash isn't enough.
func buy_look(kind: String, to: Dictionary) -> bool:
	var want := ShopCatalog.only(kind, look, Look.clean(to))
	if not spend(ShopCatalog.total(ShopCatalog.bill(look, want, closet))):
		return false
	look = want
	closet = Look.clean_closet(closet, look)
	return true

## The one free visit to the whole creator of a run from before there was one.
func take_free_look(to: Dictionary) -> void:
	look = Look.clean(to)
	closet = Look.clean_closet(closet, look)
	look_offered = true

func _process(delta: float) -> void:
	if on_title:
		return  # the title isn't a run: no clock, no heat cooling, no milestones
	elapsed += delta
	_milestone_poll += delta
	if _milestone_poll >= MILESTONE_POLL:
		_milestone_poll = 0.0
		check_milestones()
	_bust_grace = max(_bust_grace - delta, 0.0)
	_since_crime += delta
	if heat > 0.0 and _since_crime > HEAT_DECAY_DELAY:
		heat = max(heat - HEAT_DECAY_PER_SEC * delta, 0.0)
		heat_changed.emit(heat)
