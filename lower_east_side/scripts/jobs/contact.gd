extends Interactable
## A contact (catalog/contacts.gd) standing at their place: talk with E, hear what they
## have, take it with E again or walk away to pass. One job is offered at a time: the
## first of theirs not done yet (or a repeatable one off its cooldown) whose rep level
## is met. Below the contact's own rep level they aren't on the street at all.
## The first talk adds them to GameState.contacts_met. A contact who sells weapons
## (contacts.gd `sells`/`ammo`, jobs/arms.gd) shows a second line, "Hold E: Buy ...",
## and holding the use key buys it, alongside whatever the tap does.

const Crowd := preload("res://scripts/crowd.gd")
const Controls := preload("res://scripts/controls.gd")
const StreetRules := preload("res://scripts/street_rules.gd")
const ContactCatalog := preload("res://scripts/catalog/contacts.gd")
const JobCatalog := preload("res://scripts/catalog/jobs.gd")
const Arms := preload("res://scripts/jobs/arms.gd")
const Solid := preload("res://scripts/world/solid.gd")

var contact_id := ""
var runner: Node  # jobs/job_runner.gd; main.gd sets it
var info: Dictionary = {}
var solid: Solid  # them, and what they have about them, as long as they are there
var figure: Node3D
var offered := ""  # the job id on offer after a talk, until it is taken or passed on

## Sets which contact this is, before it enters the tree.
func configure(id: String) -> void:
	contact_id = id
	info = ContactCatalog.by_id(id)

func _ready() -> void:
	if info.is_empty():
		info = ContactCatalog.by_id(contact_id)
	setup(str(info.get("title", "CONTACT")), Color(0.55, 0.4, 0.25), Vector3(0.8, 1.0, 0.6))
	marker.visible = false
	label.position.y = 3.2
	_build_look()
	body_exited.connect(func(b): if b.is_in_group("player"): decline())
	GameState.rep_changed.connect(_on_rep_changed)
	_show_for_rep()

func _on_rep_changed(_rep: int) -> void:
	_show_for_rep()

## The contact's figure; courier.gd adds a hand truck.
func _build_look() -> void:
	var guy := Crowd.person(Crowd.STREET.get(contact_id, ""))
	if guy:
		guy.position = Vector3(0, 0, -0.2)
		add_child(guy)
	figure = guy
	solid = Solid.new()
	solid.person(Vector3(0, 0, -0.2))
	add_child(solid)

## What a car does here: world/knocks.gd.
func knock_parts() -> Dictionary:
	return {"person": figure, "solid": solid, "things": []}

## Whether the player's rep is high enough for this contact to be about.
func available() -> bool:
	return GameState.rep_level() >= int(info.get("rep", 0))

func _show_for_rep() -> void:
	var on := available()
	solid.stand(on)
	if visible != on:
		visible = on
		set_deferred("monitoring", on)
		var player = get_tree().get_first_node_in_group("player") if on and is_inside_tree() else null
		if player is CharacterBody3D:
			Solid.let_out(player)
		if on and is_inside_tree() and GameState.elapsed > 1.0:
			GameState.toast.emit("Word is %s wants to meet you." % info.get("name", "someone"))

## The job this contact would offer now: the first of theirs that isn't done, doesn't
## repeat and whose rep level is met; failing that, the first repeatable one whose rep
## level is met (a package run), so a repeat job never hides a one-off behind it. One that
## has nowhere to go right now (its crew holds no ground any more) is passed over. ""
## for none. Ignores cooldowns: prompt() says "come back" for the one chosen.
func next_job() -> String:
	var repeat := ""
	for j in JobCatalog.for_contact(contact_id, _jobs()):
		if GameState.rep_level() < j.rep_req:
			continue
		if j.get("repeat", false):
			if repeat == "":
				repeat = j.id
		elif not GameState.jobs_done.has(j.id) and (runner == null or runner.has_place(j)):
			return j.id
	return repeat

func _jobs() -> Array:
	return runner.jobs if runner != null else JobCatalog.ALL

func _line(key: String) -> String:
	return "%s: \"%s\"" % [info.get("name", ""), info.get("lines", {}).get(key, "")]

func prompt(player) -> String:
	if not available():
		return ""
	var line := _job_prompt()
	var item := ware(player)
	return line if item.is_empty() else "%s\n%s" % [line, Controls.buy_prompt(Arms.label(item), item.price)]

## What this contact would sell the player now (jobs/arms.gd), or {}.
func ware(player) -> Dictionary:
	if player == null or not ("inventory" in player) or player.inventory == null:
		return {}
	return Arms.ware(info, player.inventory, GameState.rep_level())

## Holding the use key buys the ware (player.gd asks before the tap's use).
func can_hold_use() -> bool:
	var p = get_tree().get_first_node_in_group("player") if is_inside_tree() else null
	return available() and not ware(p).is_empty()

## Buys the ware with the cash on you; a toast says what came of it.
func hold_use(player) -> void:
	var item := ware(player)
	if item.is_empty():
		return
	var why := Arms.buy(item, player.inventory, GameState)
	if why != "":
		GameState.toast.emit("%s: \"%s\"" % [info.get("name", ""), why])
		return
	Art.sfx(get_tree(), "cash")
	GameState.toast.emit("Bought %s for $%d." % [Arms.label(item).to_lower(), item.price])

func _job_prompt() -> String:
	if runner != null and runner.active():
		var on: Dictionary = runner.current()
		if on.get("contact") == contact_id:
			var left: float = runner.time_left()
			return "%s%s" % [runner.objective(), (". %d s left." % ceili(left)) if left >= 0.0 else "."]
		return _line("busy")
	var job := next_job()
	if job == "":
		return _line("done")
	var held := blocked(job)
	if held != "":
		return held
	if StreetRules.too_hot():
		return "Not with the cops on you. Lose them first."
	var wait: float = runner.wait_for(job) if runner != null else 0.0
	if wait > 0.0:
		return "Nothing right now. Come back in %d s." % ceili(wait)
	if offered == job:
		var def := JobCatalog.by_id(job, _jobs())
		return Controls.take_job_prompt(def.title, pay_text(def))
	return Controls.talk_prompt(info.get("name", "them"))

## The pay as the offer shows it: a range for a job paid by the walk.
static func pay_text(def: Dictionary) -> String:
	if def.get("by_walk", false):
		var Courier = load("res://scripts/courier.gd")
		return "$%d to $%d" % [Courier.MIN_PAY, Courier.MAX_PAY]
	return "$%d" % def.pay

## The contact's line when the job can't be offered yet (a job that needs a zone the
## player doesn't hold), or "". Such a job isn't offered, so walking off isn't a pass.
func blocked(job: String) -> String:
	if runner == null or job == "":
		return ""
	var line: String = runner.blocked_line(JobCatalog.by_id(job, _jobs()))
	return "%s: \"%s\"" % [info.get("name", ""), line] if line != "" else ""

## E: the first press greets and offers the job, the second takes it. A blocked job
## gets the contact's line instead, and no offer.
func use(_player) -> void:
	if prompt(_player) == "" or runner == null or runner.active():
		return
	var job := next_job()
	if job != "" and blocked(job) != "":
		GameState.toast.emit(blocked(job))
		return
	if job == "" or StreetRules.too_hot() or runner.wait_for(job) > 0.0:
		return
	if not GameState.contacts_met.has(contact_id):
		GameState.contacts_met.append(contact_id)
	if offered != job:
		offered = job
		var def := JobCatalog.by_id(job, _jobs())
		GameState.toast.emit(_line("greet"))
		GameState.toast.emit("%s: %s" % [def.title, def.brief])
		return
	offered = ""
	runner.start(job)

## Passes on the job on offer (walking away does this).
func decline() -> void:
	if offered != "":
		offered = ""
		GameState.toast.emit("%s shrugs. \"Your loss.\"" % info.get("name", "They"))
