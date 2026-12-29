extends RefCounted
## Things done at an odd moment or in an odd order: knocked out over a card game or a tag, a job
## with nowhere left to go, a mark who runs for good, robbing somebody out cold, one pull of a
## controller's trigger, jumping out of a car at speed, down with the police about, a package for
## blocks nobody holds, a banner behind a pause.

const GROUP := "odd_moments"
const Ped := preload("res://scripts/pedestrian.gd")
const Contact := preload("res://scripts/jobs/contact.gd")
const JobRunner := preload("res://scripts/jobs/job_runner.gd")
const Health := preload("res://scripts/combat/health.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const CarTarget := preload("res://scripts/car_target.gd")
const Arms := preload("res://scripts/jobs/arms.gd")
const Inventory := preload("res://scripts/combat/inventory.gd")
const ContactCatalog := preload("res://scripts/catalog/contacts.gd")
const Controls := preload("res://scripts/controls.gd")
const KeyBindings := preload("res://scripts/key_bindings.gd")
const Damage := preload("res://scripts/combat/damage.gd")
const X := 7300.0  # far from everything else

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var fresh: Dictionary = gs.to_save()
	var saved := [gs.cash, gs.heat, gs.rep, gs.heat_scale, gs.job, gs.jobs_done.duplicate(), gs.hands_lost, gs.hands_won, gs.stash, gs.job_wait.duplicate(), gs.contacts_met.duplicate(), gs.weapons.duplicate(), gs.ammo.duplicate(), gs.tags.duplicate(), gs.crews.duplicate(true)]
	gs.heat = 0.0
	gs.heat_scale = 1.0
	gs.job = {}
	gs.job_wait = {}
	gs.jobs_done = []
	await _games(t, gs)
	_tag(t, gs)
	_nowhere_to_go(t, gs)
	_ran_off(t, gs)
	_out_cold(t, gs)
	await _trigger(t, gs)
	await _bail_out(t, gs)
	await _tumble(t, gs)
	await _knocked_out(t)
	_let_go(t, gs)
	_packages(t, gs)
	await _back_at_the_curb(t)
	_rounds(t, gs)
	await _banners(t, gs)
	await _menus(t)
	for k in ["cash", "heat", "rep", "heat_scale", "job", "jobs_done", "hands_lost", "hands_won", "stash", "job_wait", "contacts_met", "weapons", "ammo", "tags", "crews"]:
		gs.set(k, saved.pop_front())
	t._check(gs.to_save().size() == fresh.size(), "the run is as it was")
	t._finished.append(GROUP)

static func _player(t: SceneTree) -> Node3D:
	var p: Node3D = load("res://scripts/player.gd").new()
	t.root.add_child(p)
	p.set_physics_process(false)
	p.set_process(false)
	p.respawn_delay = 60.0
	p.global_position = Vector3(X, 0, 0)
	return p

## Dice and cards end when the player goes down, with nothing paid, and don't get them up again.
static func _games(t: SceneTree, gs: Node) -> void:
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	t.root.add_child(hud)
	for game in ["street_dice", "card_table"]:
		for kind in [Damage.MELEE, Damage.GUN]:
			var p := _player(t)
			var table: Node3D = load("res://scripts/%s.gd" % game).new()
			t.root.add_child(table)
			await t.process_frame
			gs._bust_grace = 0.0
			gs.cash = 400
			gs.heat = 0.0
			gs.hands_lost = 0
			table.use(p)
			t._check(p.frozen, "%s holds the player" % game)
			p.health.take(500.0, kind, null)
			var open: bool = hud._timing or (game == "street_dice" and table.panel != null)
			t._check(p.health.is_down() and not open and p.frozen, "%s: going down ends the game, and the player stays down" % game)
			t._check(gs.heat == 0.0 and gs.hands_lost == 0, "and it isn't a lost hand")
			p.free()
			table.free()
	hud.free()

static func _tag(t: SceneTree, gs: Node) -> void:
	var spot: Node3D = load("res://scripts/graffiti.gd").new()
	t.root.add_child(spot)
	var p := _player(t)
	p.global_position = spot.global_position
	spot._sprayer = p
	spot.progress = 0.5
	gs.cash = 0
	gs.player_downed.emit(&"knocked_out")
	spot._process(5.0)
	t._check(not spot.spraying() and not spot.tagged and gs.cash == 0, "nobody finishes a tag lying on the ground")
	p.free()
	spot.free()

## With no crew on the map, the jobs against one are passed over and the package runs go on.
static func _nowhere_to_go(t: SceneTree, gs: Node) -> void:
	var r := JobRunner.new()
	var held := [true]
	r.resolve = func(place: String, _job, _from): return null if place.begins_with("@crew") and not held[0] else Vector2(X, 0)
	t.root.add_child(r)
	var c := Contact.new()
	c.configure("lenny")
	c.runner = r
	t.root.add_child(c)
	gs.rep = 400
	gs.jobs_done = ["steal_order"]
	t._check(c.next_job() == "collect", "Lenny has the back rent to collect")
	held[0] = false
	r._has_place = {}
	t._check(c.next_job() == "delivery", "with no crew left to collect from he goes on with his packages (%s)" % c.next_job())
	c.free()
	r.free()

static func _ran_off(t: SceneTree, gs: Node) -> void:
	var r := JobRunner.new()
	r.resolve = func(_place, _job, _from): return Vector2(X, 0)
	t.root.add_child(r)
	var script := GDScript.new()
	script.source_code = "extends Node\nsignal downed(outcome: StringName)\nsignal gone\n"
	script.reload()
	var spawned := []
	r.spawner = func(_e, _at, _def):
		var n: Node = script.new()
		spawned.append(n)
		r.add_child(n)
		return [n]
	gs.cash = 0
	r.start("beat_down")
	t._check(r.active() and spawned.size() == 1, "Wick is out there")
	spawned[0].gone.emit()
	r.tick(0.1, Vector3(X, 0, 50), false)
	t._check(not r.active() and gs.cash > 0, "a mark who runs and gets away counts as beaten: the job isn't stuck")
	r.free()
	gs.job = {}
	gs.job_wait = {}
	gs.jobs_done = []

static func _out_cold(t: SceneTree, gs: Node) -> void:
	var w: Node3D = Ped.new()
	t.root.add_child(w)
	w.start(PackedVector2Array([Vector2(X - 100, 0), Vector2(X + 100, 0)]), 5.0, 0, 1.0, 1, 100.0)
	var p := Node3D.new()
	t.root.add_child(p)
	p.global_position = w.global_position - w.heading3()
	t._check(w.pickpocket.can_lift(p) and Ped.react_to_crime(t, p.global_position) == 1, "a walker has a wallet and eyes")
	w._flee = 0.0
	w.health.take(500.0, Damage.MELEE, null)
	t._check(w.is_down() and Ped.react_to_crime(t, p.global_position) == 0, "out cold they witness nothing")
	t._check(not w.pickpocket.can_lift(p) and w.pickpocket.hint(p) == "", "and nobody's wallet notices you")
	w.free()
	p.free()
	gs.heat = 0.0

## One pull of the trigger is one shot, however many times the pad reports it.
static func _trigger(t: SceneTree, gs: Node) -> void:
	var p := _player(t)
	await t.physics_frame
	p.inventory.give("handgun")
	p.inventory.current = "handgun"
	var pull := func(v: float) -> void:
		var e := InputEventJoypadMotion.new()
		e.axis = JOY_AXIS_TRIGGER_RIGHT
		e.axis_value = v
		p._unhandled_input(e)
		p._fire_cool = 0.0
	var full: int = p.inventory.in_mag()
	for v in [0.2, 0.7, 0.9, 1.0, 0.8, 0.6, 0.1, 0.0]:
		pull.call(v)
	t._check(p.inventory.in_mag() == full - 1, "one pull, one shot (%d of %d left)" % [p.inventory.in_mag(), full])
	pull.call(1.0)
	t._check(p.inventory.in_mag() == full - 2, "the next pull fires again")
	pull.call(0.0)
	var car := Node3D.new()
	p.vehicle = car
	pull.call(1.0)  # the gas
	p.vehicle = null
	pull.call(0.8)
	t._check(p.inventory.in_mag() == full - 2, "a trigger still down from driving doesn't fire on the sidewalk")
	car.free()
	pull.call(0.0)
	p.set_blocking(true)
	pull.call(1.0)
	t._check(p.inventory.in_mag() == full - 2 and p.reload() == false and p.blocking, "with the guard up nobody shoots or reloads")
	p.free()
	gs.heat = 0.0

## A car somebody jumped out of still runs people over in their name.
static func _bail_out(t: SceneTree, gs: Node) -> void:
	var p := _player(t)
	p.add_to_group("player")
	var car: Node3D = DrivableCar.new()
	t.root.add_child(car)
	car.set_physics_process(false)
	car.global_position = Vector3(X, 0, 40)
	car.occupy(p)
	car.vacate()
	var w: Node3D = Ped.new()
	t.root.add_child(w)
	w.start(PackedVector2Array([Vector2(X - 100, 0), Vector2(X + 100, 0)]), 5.0, 0, 1.0, 1, 100.0)
	gs.heat = 0.0
	car.run_down(w, 12.0)
	t._check(w.is_down() and gs.heat > 0.0, "the car you jumped out of hits a walker: that is on you (heat %.0f)" % gs.heat)
	gs.heat = 0.0
	w.free()
	car.free()
	p.free()
	await t.process_frame

## Out of a car that is still going: a roll along the street, hurt by the speed, and never out cold
## from the jump alone.
## Knocked out: away from whoever did it, on the face from behind; and nobody can hurt the player
## until they are up again, and has their own feet back.
static func _knocked_out(t: SceneTree) -> void:
	for from in [1.0, -1.0]:
		var p := _player(t)
		p.global_position = Vector3(X, 0, 60)
		var rival := Node3D.new()
		t.root.add_child(rival)
		rival.global_position = p.global_position + p._body.global_basis.z * 1.2 * from
		await t.physics_frame
		p.health.take(500.0, Health.DamageKinds.MELEE, rival)
		var ap := Art.anim_player(p._model)
		t._check(ap.current_animation == ("fall_ko" if from > 0.0 else "fall_front"), "from %s: %s" % ["the front" if from > 0.0 else "behind", ap.current_animation])
		for i in 60:
			p._physics_process(1.0 / 60.0)
		var to: Vector3 = ((rival.global_position - p.global_position) * Vector3(1, 0, 1)).normalized()
		t._check(p._body.global_basis.z.dot(to) * from > 0.95, "falling away from whoever hit them")
		p._finish_down(&"knocked_out", {"respawn": &""})
		t._check(ap.current_animation == ("get_up" if from > 0.0 else "get_up_front"), "and up again from there: %s" % ap.current_animation)
		var hp: float = p.health.hp
		p.health.take(20.0, Health.DamageKinds.MELEE, rival)
		p.health.take(20.0, Health.DamageKinds.GUN, rival)
		t._check(p.health.hp == hp and p.health.is_out() and not p.health.is_down(), "nothing hurts them on the way up")
		var secs := 0.0
		while p._rising > 0.0 and secs < 5.0:
			p._physics_process(1.0 / 60.0)
			p.health._process(1.0 / 60.0)
			secs += 1.0 / 60.0
		p.health.take(20.0, Health.DamageKinds.MELEE, rival)
		t._check(secs < 1.6 and p.health.hp == hp - 20.0, "but the moment the feet are theirs again (%.2f s)" % secs)
		p.free()
		rival.free()

static func _tumble(t: SceneTree, gs: Node) -> void:
	var Player: GDScript = load("res://scripts/player.gd")
	t._check(Player.tumble_hurt(5.0) == 0.0 and Player.tumble_hurt(12.0) > 10.0 and Player.tumble_hurt(25.0) > 60.0 and Player.tumble_hurt(28.0) < 95.0,
		"hopping out at a crawl is free, at 56 mph it hurts badly (%.0f, %.0f)" % [Player.tumble_hurt(12.0), Player.tumble_hurt(25.0)])
	for run in [[3.0, 100.0], [14.0, 100.0], [25.0, 20.0], [25.0, 100.0]]:
		var p := _player(t)
		var car: Node3D = DrivableCar.new()
		t.root.add_child(car)
		car.set_physics_process(false)
		car.global_position = Vector3(X, 0, 40)
		p.global_position = Vector3(X + 1.5, 0, 40)
		await t.physics_frame
		gs.heat = 0.0
		t._check(p.enter_car(car), "at the wheel")
		p.health.hp = run[1]
		car.speed = run[0]
		var fast: bool = run[0] > Player.TUMBLE_FROM
		t._check(p.exit_car() and p.frozen == fast, "out at %.0f m/s: %s" % [run[0], "over the shoulder" if fast else "on your feet"])
		var want: float = maxf(run[1] - Player.tumble_hurt(run[0]), minf(Player.TUMBLE_LEAVES, run[1]))
		t._check(is_equal_approx(p.health.hp, want), "with %.0f health left (%.0f)" % [want, p.health.hp])
		if fast:
			t._check(Art.anim_player(p._model).current_animation == "roll" and p.attack() == &"", "in a roll, with no hands free")
			var from: Vector3 = p.global_position
			for i in 90:
				p._physics_process(1.0 / 60.0)
			t._check(not p.frozen and (p.global_position - from).z > 3.0, "that ends up the street, and the player gets up (%.1f m)" % (p.global_position - from).z)
		car.free()
		p.free()
	# Thrown out by a bust or a knockout: no roll on top.
	var q := _player(t)
	var last: Node3D = DrivableCar.new()
	t.root.add_child(last)
	last.set_physics_process(false)
	last.global_position = Vector3(X, 0, 40)
	q.enter_car(last)
	last.speed = 25.0
	q.force_exit()
	t._check(not q.frozen and q.health.hp == 100.0, "pulled out by the police: no roll")
	last.free()
	q.free()
	await t.process_frame

## Whoever is lying on the ground is no use to the police.
static func _let_go(t: SceneTree, gs: Node) -> void:
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	t.root.add_child(hud)
	var said := []
	var hear := func(s): said.append(s)
	gs.toast.connect(hear)
	for kind in [Damage.GUN, Damage.MELEE]:
		for other in t.get_nodes_in_group("player"):
			other.remove_from_group("player")
		var p := _player(t)
		p.add_to_group("player")
		gs._bust_grace = 0.0
		gs.cash = 100
		gs.heat = 0.0
		gs.add_heat_event(&"assault_cop")
		t._check(gs.heat_level() == 4, "a Manhunt")
		p.health.take(500.0, kind, null)
		t._check(p.health.is_down() and gs.heat == 0.0 and gs.heat_level() == 0, "down (%s): they lose interest" % ["fists", "a gun"][kind])
		p.free()
	t._check(not said.any(func(s): return "lost them" in s), "and nobody says you got away")
	gs.toast.disconnect(hear)
	hud.free()

## Package runs count toward blocks nobody holds, less than a job; a crew's blocks take more.
static func _packages(t: SceneTree, gs: Node) -> void:
	var Turf: GDScript = load("res://scripts/world/turf.gd")
	var had: Dictionary = gs.turf.duplicate(true)
	var turf: Node = Turf.new()
	t.root.add_child(turf)
	var r := JobRunner.new()
	r.turf = turf
	var zone := ["empty"]
	r.zone_of = func(_xz): return zone[0]
	r.resolve = func(_place, _job, _from): return Vector2(X, 0)
	t.root.add_child(r)
	gs.turf = {"empty": {"owner": "", "control": 0.0, "biz": []}, "theirs": {"owner": "vesper", "control": 0.0, "biz": []}}
	for i in 4:
		t._check(turf.owner_of("empty") == "" and turf.control("empty") == 25.0 * i, "%d packages: %.0f of 100" % [i, turf.control("empty")])
		gs.job_wait = {}
		r.start("delivery")
		r.tick(0.1, Vector3(X, 0, 0), false)
	t._check(turf.owner_of("empty") == "player", "the fourth package takes the empty blocks")
	zone[0] = "theirs"
	gs.job_wait = {}
	r.start("delivery")
	r.tick(0.1, Vector3(X, 0, 0), false)
	t._check(not r.active() and turf.control("theirs") == 0.0, "a package doesn't move a crew's blocks")
	gs.job_wait = {}
	r.free()
	turf.free()
	gs.turf = had

## The stolen parked car isn't back while somebody could see it come, or on top of another car.
static func _back_at_the_curb(t: SceneTree) -> void:
	var p := Node3D.new()
	p.add_to_group("player")
	for other in t.get_nodes_in_group("player"):
		other.remove_from_group("player")
	t.root.add_child(p)
	p.add_to_group("player")
	var parked: Node3D = CarTarget.new()
	t.root.add_child(parked)
	parked.global_position = Vector3(X, 0, 0)
	parked.take()
	var car: Node3D = DrivableCar.new()
	t.root.add_child(car)
	car.set_physics_process(false)
	car.origin = parked
	car.global_position = Vector3(X + 230, 0, 0)
	p.global_position = Vector3(X + 20, 0, 0)
	car._recycle_check(2.0)
	t._check(parked.taken and not car.is_queued_for_deletion(), "a stolen car isn't back at its curb while you stand there")
	p.global_position = Vector3(X - 120, 0, 0)
	var second: Node3D = DrivableCar.new()
	t.root.add_child(second)
	second.set_physics_process(false)
	second.global_position = Vector3(X + 1, 0, 0)
	car._recycle_check(2.0)
	t._check(parked.taken, "nor while another car stands on the spot")
	second.free()
	car.kept = true
	car._recycle_check(2.0)
	t._check(parked.taken and not car.is_queued_for_deletion(), "nor while a job wants the stolen one (#134)")
	car.kept = false
	car._recycle_check(2.0)
	t._check(not parked.taken and car.is_queued_for_deletion(), "then it is")
	parked.free()
	p.free()
	await t.process_frame

static func _rounds(t: SceneTree, gs: Node) -> void:
	var inv := Inventory.new()
	inv.give("handgun")
	inv.ammo.handgun = Inventory.max_rounds("handgun") - 1
	var one := Arms.ware(ContactCatalog.by_id("dot"), inv, 2)
	t._check(one.rounds == 1 and one.price == 5 and Arms.label(one) == "1 handgun round", "room for one round: one is what you pay for ($%d, %s)" % [one.price, Arms.label(one)])

## Banners wait out a pause, and an arrest isn't a getaway.
static func _banners(t: SceneTree, gs: Node) -> void:
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	t.root.add_child(hud)
	hud.show_milestone("first_business", 0.2)
	hud.banner("TURF HELD", 0.2)
	t.paused = true
	for i in 30:
		await t.create_timer(0.02).timeout
	t._check(hud.milestone_panel.visible and not hud.center_label.visible, "a banner doesn't run out behind a pause, and the next one waits for it")
	t.paused = false
	await t.create_timer(0.3).timeout
	t._check(not hud.milestone_panel.visible and hud.center_label.visible, "then that has its turn")
	await t.create_timer(0.3).timeout
	t._check(not hud.milestone_panel.visible and not hud.center_label.visible, "and goes when its time is up")
	gs._bust_grace = 0.0
	gs.cash = 0
	gs.heat = 60.0
	hud._on_heat(60.0)
	var before: int = hud.toast_box.get_child_count()
	gs.bust()
	var said: Array = hud.toast_box.get_children().slice(before).map(func(l): return l.text)
	t._check(not said.any(func(s): return s.begins_with("You lost them")), "an arrest doesn't say you lost them (%s)" % [said])
	gs._bust_grace = 0.0
	gs.busts -= 1
	hud.free()

static func _menus(t: SceneTree) -> void:
	var menu: CanvasLayer = load("res://scripts/pause_menu.gd").new()
	t.root.add_child(menu)
	menu.open()
	menu.about.text = "\n".join(range(40))
	await t.process_frame
	await t.process_frame
	t._check(menu.about.focus_mode == Control.FOCUS_ALL, "the controls below the last button can be reached without a mouse")
	menu.about.grab_focus()
	await t.process_frame
	await t.process_frame
	t._check(menu._scroll.scroll_vertical > 100, "and the menu scrolls to them (%d)" % menu._scroll.scroll_vertical)
	menu._start_rebind("jump")
	menu.show_ledger()
	t._check(menu._waiting == "", "the ledger doesn't wait for a key")
	menu.ledger.custom_minimum_size.y = 3000
	await t.process_frame
	await t.process_frame
	var down := InputEventAction.new()
	down.action = "ui_down"
	down.pressed = true
	menu._input(down)
	t._check(menu._scroll.scroll_vertical > 0, "down scrolls the ledger")
	var pad_b := InputEventJoypadButton.new()
	pad_b.button_index = JOY_BUTTON_B
	pad_b.pressed = true
	menu._input(pad_b)
	t._check(not menu.visible and not menu.get_tree().paused, "B on a controller closes the pause menu, as it closes everything else")
	menu._input(pad_b)
	t._check(not menu.visible, "and doesn't open it")
	menu.open()
	menu.show_menu()
	menu._start_rebind("jump")
	var f := InputEventKey.new()
	f.physical_keycode = KeyBindings.key_for("enter_vehicle")
	f.pressed = true
	menu.take_key(f)
	t._check(KeyBindings.key_for("jump") == KEY_F and KeyBindings.key_for("enter_vehicle") == KEY_SPACE and KeyBindings.key_for("handbrake") == KEY_F and KeyBindings.conflicts(KeyBindings.current()).is_empty(),
		"jump on the car's key: the two swap, and the handbrake makes room for it on Space (%s)" % menu._key_buttons.jump.text)
	KeyBindings.reset()
	menu.close()
	menu.free()
	var title: CanvasLayer = load("res://scripts/ui/title_screen.gd").new()
	t.root.add_child(title)
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	Controls.note(pad)  # the pause menu got it first
	title._input(pad)
	t._check(title.hint_label.text == load("res://scripts/ui/strings.gd").t("title_hint_pad"), "the title's hint follows the device, whoever noted it")
	t._check(title.confirm_no.get_node(title.confirm_no.focus_neighbor_left) == title.confirm_yes, "the question keeps the focus to its two buttons")
	title.free()
	Controls.using_pad = false
	t._check("WASD" in load("res://scripts/ui/map_screen.gd").hint(), "the map names the keys you walk with")
