extends RefCounted
## Weapons you can get (Task 28, commit E): Lenny sells knuckles and the bat, Dot the
## handgun and its rounds (jobs/arms.gd, contacts.gd `sells`/`ammo`), gated by rep and paid
## from the cash on you; an armed rival who goes down drops a gun pickup
## (combat/gun_pickup.gd) that gives the gun once and rounds up to the cap; cops don't.

const GROUP := "arms"
const Arms := preload("res://scripts/jobs/arms.gd")
const Inventory := preload("res://scripts/combat/inventory.gd")
const ContactCatalog := preload("res://scripts/catalog/contacts.gd")
const WeaponCatalog := preload("res://scripts/catalog/weapons.gd")
const Pickup := preload("res://scripts/combat/gun_pickup.gd")
const Fighter := preload("res://scripts/npc/fighter.gd")
const Damage := preload("res://scripts/combat/damage.gd")

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.cash, gs.stash, gs.rep, gs.crews.duplicate(true), gs.weapons.duplicate(), gs.ammo.duplicate()]
	_shop(t, gs)
	_pickup(t)
	_drops(t)
	_downed_player(t)
	_hold_doesnt_take(t, gs)
	_hold_guards(t, gs)
	gs.cash = saved[0]
	gs.stash = saved[1]
	gs.rep = saved[2]
	gs.crews = saved[3]
	gs.weapons = saved[4]
	gs.ammo = saved[5]
	gs.cash_changed.emit(gs.cash)
	gs.rep_changed.emit(gs.rep)
	t._finished.append(GROUP)

static func _shop(t: SceneTree, gs: Node) -> void:
	var lenny := ContactCatalog.by_id("lenny")
	var dot := ContactCatalog.by_id("dot")
	var inv := Inventory.new()
	var w: Dictionary = Arms.ware(lenny, inv, 0)
	t._check(w.get("id") == "knuckles" and w.price == WeaponCatalog.by_id("knuckles").price,
		"at rep 0 Lenny offers knuckles at the catalog's $%d" % w.get("price", 0))
	t._check(Arms.ware(dot, inv, 1).is_empty(), "below rep 2 Dot sells nothing")
	gs.cash = 50
	gs.stash = 500
	var why := Arms.buy(w, inv, gs)
	t._check(why != "" and inv.melee == "" and gs.cash == 50 and gs.stash == 500,
		"short of the price on you, nothing is bought and the stash isn't touched: " + why)
	gs.cash = 100
	t._check(Arms.buy(w, inv, gs) == "" and inv.melee == "knuckles" and inv.current == "knuckles" and gs.cash == 20,
		"$80 on you buys the knuckles, into your hand")
	t._check(Arms.ware(lenny, inv, 0).is_empty(), "knuckles held: at rep 0 Lenny has nothing more")
	t._check(Arms.ware(lenny, inv, 1).get("id") == "bat", "at rep 1 he offers the bat")
	inv.give("bat")
	t._check(Arms.ware(lenny, inv, 3).is_empty(), "with the bat, the knuckles aren't offered back")
	var g: Dictionary = Arms.ware(dot, inv, 2)
	t._check(g.get("id") == "handgun" and g.price == WeaponCatalog.by_id("handgun").price, "at rep 2 Dot offers the handgun")
	gs.cash = 600
	t._check(Arms.buy(g, inv, gs) == "" and inv.gun == "handgun" and inv.in_mag() == 12 and gs.cash == 0,
		"the handgun comes with a full magazine")
	var a: Dictionary = Arms.ware(dot, inv, 2)
	t._check(a.get("kind") == "ammo" and a.rounds == 12 and a.price == Arms.AMMO_PRICE, "then she sells rounds, a magazine at a time")
	gs.cash = 10000
	var buys := 0
	while not Arms.ware(dot, inv, 2).is_empty() and buys < 10:
		Arms.buy(Arms.ware(dot, inv, 2), inv, gs)
		buys += 1
	t._check(int(inv.ammo.handgun) == Inventory.max_rounds("handgun") and buys == 4,
		"rounds are offered until you carry the most you can (%d after %d buys)" % [inv.ammo.handgun, buys])
	inv.strip_all()
	t._check(Arms.ware(dot, inv, 2).get("id") == "handgun", "stripped by a bust, the gun is offered again")

static func _pickup(t: SceneTree) -> void:
	var inv := Inventory.new()
	var p: Node3D = Pickup.new()
	t._check(p.take(inv) != "" and inv.gun == "handgun" and int(inv.ammo.handgun) == 24 and inv.in_mag() == 12,
		"a pickup with no gun held gives the handgun and a magazine of spare rounds (%d)" % inv.ammo.handgun)
	var p2: Node3D = Pickup.new()
	t._check(p2.take(inv) != "" and inv.gun == "handgun" and int(inv.ammo.handgun) == 36, "a second one only adds rounds")
	inv.add_ammo("handgun", 100)
	var p3: Node3D = Pickup.new()
	t._check(p3.take(inv) == "" and int(inv.ammo.handgun) == Inventory.max_rounds("handgun"),
		"with rounds full it gives nothing and stays on the ground")
	# It lies there LIFETIME seconds at most.
	t.root.add_child(p3)
	p3.step(Pickup.LIFETIME + 1.0, null)
	t._check(p3.is_queued_for_deletion(), "an untaken pickup is gone after %d s" % Pickup.LIFETIME)
	for n in [p, p2]:
		n.free()

static func _drops(t: SceneTree) -> void:
	var holder := Node3D.new()
	t.root.add_child(holder)
	var armed: Node3D = Fighter.new()
	armed.loadout = {"melee": "", "gun": "handgun"}
	holder.add_child(armed)
	armed.set_physics_process(false)
	var fists: Node3D = Fighter.new()
	holder.add_child(fists)
	fists.set_physics_process(false)
	var cop: Node3D = Fighter.new()
	cop.loadout = {"melee": "baton", "gun": "handgun"}
	cop.add_to_group("cops")
	holder.add_child(cop)
	cop.set_physics_process(false)
	t._check(armed.drops_gun() and not fists.drops_gun() and not cop.drops_gun(), "an armed rival drops a gun; an unarmed one and a cop don't")
	armed.health.take(1000.0, Damage.MELEE, null)
	var picks := holder.get_children().filter(func(n): return n.is_in_group("gun_pickups"))
	t._check(picks.size() == 1 and picks[0].gun == "handgun" and armed.loadout.gun == "", "downed, it leaves one handgun on the ground and gets up without it")
	cop.health.take(1000.0, Damage.MELEE, null)
	picks = holder.get_children().filter(func(n): return n.is_in_group("gun_pickups"))
	t._check(picks.size() == 1, "a downed cop leaves nothing")
	holder.free()

## Fix round 1: a player lying down (knocked out or killed, weapons just stripped) standing
## on a pickup gets nothing; up again, they do. A pickup keeps the weapon in hand.
static func _downed_player(t: SceneTree) -> void:
	var player: Node3D = load("res://scripts/player.gd").new()
	t.root.add_child(player)
	player.set_physics_process(false)
	player.set_process(false)
	player.inventory.strip_all()
	var pick: Node3D = Pickup.new()
	t.root.add_child(pick)
	pick.set_physics_process(false)
	player.global_position = pick.global_position
	player.health.down_kind = Damage.GUN
	player.health.hp = 0.0
	t._check(player.health.is_down(), "the player is down")
	pick.step(0.1, player)
	t._check(player.inventory.gun == "" and not pick.is_queued_for_deletion(), "a downed player on a pickup gets nothing; it stays")
	player.health.revive(1.0)
	player.frozen = true
	pick.step(0.1, player)
	t._check(player.inventory.gun == "", "nor a frozen one")
	player.frozen = false
	player.inventory.give("bat")
	pick.step(0.1, player)
	t._check(player.inventory.gun == "handgun" and player.inventory.current == "bat" and pick.is_queued_for_deletion(),
		"up and on foot they pick it up, and keep the bat in hand")
	player.free()
	if is_instance_valid(pick):
		pick.free()

## A stand-in job runner that only records what is started.
class StubRunner extends Node:
	var jobs: Array = load("res://scripts/catalog/jobs.gd").ALL
	var started: Array = []
	func active() -> bool: return false
	func wait_for(_id: String) -> float: return 0.0
	func blocked_line(_def: Dictionary) -> String: return ""
	func has_place(_def: Dictionary) -> bool: return true
	func start(id: String) -> bool:
		started.append(id)
		return true

## Fix round 1: holding use to buy goes through the player's real press, tick and release,
## with a job already on offer: the hold buys, and never also takes the job (Dot's
## beat-down would turn the crew for good). A plain tap still takes it.
static func _hold_doesnt_take(t: SceneTree, gs: Node) -> void:
	gs.rep = gs.RepCatalog.LEVELS[2]
	gs.rep_changed.emit(gs.rep)
	gs.cash = 5000
	gs.heat = 0.0
	var hostile0: bool = gs.crews.get("vesper", {}).get("hostile", false)
	var player: Node3D = load("res://scripts/player.gd").new()
	t.root.add_child(player)
	player.set_physics_process(false)
	player.set_process(false)
	player.inventory.strip_all()
	player.inventory.give("handgun")
	var dot: Area3D = load("res://scripts/jobs/contact.gd").new()
	dot.configure("dot")
	var runner := StubRunner.new()
	t.root.add_child(runner)
	dot.runner = runner
	t.root.add_child(dot)
	player.set_nearby(dot, true)  # in reach (no physics frame runs here)
	dot.use(player)  # a first tap: Dot greets and offers her job
	t._check(dot.offered == "beat_down" and dot.can_hold_use(), "Dot has the beat-down on offer, and rounds for sale")
	var rounds0: int = int(player.inventory.ammo.handgun)
	player.use_press(dot)
	t._check(runner.started.is_empty(), "pressing use with a hold on offer does nothing yet")
	player.use_tick(player.HOLD_TO_USE + 0.1)
	player.use_release()
	t._check(runner.started.is_empty() and gs.crews.get("vesper", {}).get("hostile", false) == hostile0,
		"press, hold past the hold time, release: no job taken, the crew no more hostile than before")
	t._check(int(player.inventory.ammo.handgun) == rounds0 + 12 and gs.cash == 5000 - Arms.AMMO_PRICE, "and the hold bought the rounds")
	player.use_press(dot)
	player.use_release()
	t._check(runner.started == ["beat_down"], "a quick tap still takes the job on offer (%s)" % [runner.started])
	for n in [dot, runner, player]:
		n.free()

## Final review, finding 3: a use hold that is interrupted never turns into a tap or a
## buy. Each case starts with Dot's beat-down on offer and rounds for sale, and must end
## with no job taken, the crew no more hostile than before and nothing bought.
static func _hold_guards(t: SceneTree, gs: Node) -> void:
	gs.rep = gs.RepCatalog.LEVELS[2]
	gs.rep_changed.emit(gs.rep)
	gs.cash = 5000
	gs.heat = 0.0
	var hostile0: bool = gs.crews.get("vesper", {}).get("hostile", false)
	var cases := ["walked off", "alt-tab", "paused", "frozen", "downed", "in a car"]
	for what in cases:
		var player: Node3D = load("res://scripts/player.gd").new()
		t.root.add_child(player)
		player.set_physics_process(false)
		player.set_process(false)
		player.inventory.strip_all()
		player.inventory.give("handgun")
		var dot: Area3D = load("res://scripts/jobs/contact.gd").new()
		dot.configure("dot")
		var runner := StubRunner.new()
		t.root.add_child(runner)
		dot.runner = runner
		t.root.add_child(dot)
		player.set_nearby(dot, true)
		dot.use(player)  # Dot greets and offers the beat-down
		var rounds0: int = int(player.inventory.ammo.handgun)
		var cash0: int = gs.cash
		Input.action_press("interact")
		player.use_press(dot)
		match what:
			"walked off":
				# Walk out of reach mid-hold, then let go quickly: not a tap on Dot.
				player.set_nearby(dot, false)
				Input.action_release("interact")
				player.use_release()
			"alt-tab":
				# Alt-tab mid-hold: the pause menu pauses on focus loss, the key comes up
				# while paused (so the release never reaches _unhandled_input), and the
				# player resumes. The first frame back syncs the held keys.
				var menu: CanvasLayer = load("res://scripts/pause_menu.gd").new()
				t.root.add_child(menu)
				menu.pause_on_focus_loss = true
				menu.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
				t._check(t.paused and menu.visible, "losing focus mid-hold pauses the game")
				player.sync_held_actions()  # still held: nothing yet
				Input.action_release("interact")
				menu.close()
				t._check(not t.paused, "Resume unpauses")
				player.sync_held_actions()
				player.use_tick(player.HOLD_TO_USE + 0.1)
				player.use_release()
				menu.free()
			"paused":
				# The same with a plain pause (Esc), released while the menu is up.
				t.paused = true
				Input.action_release("interact")
				t.paused = false
				player.sync_held_actions()
				player.use_tick(player.HOLD_TO_USE + 0.1)
				player.use_release()
			"frozen":
				player.frozen = true
				player.use_tick(player.HOLD_TO_USE + 0.1)
				Input.action_release("interact")
				player.use_release()
			"downed":
				player.health.hp = 0.0  # down, without running the outcome
				player.use_tick(player.HOLD_TO_USE + 0.1)
				Input.action_release("interact")
				player.use_release()
			"in a car":
				player.vehicle = Node3D.new()  # only its presence matters here
				player.use_tick(player.HOLD_TO_USE + 0.1)
				Input.action_release("interact")
				player.use_release()
				player.vehicle.free()
				player.vehicle = null
		t._check(runner.started.is_empty() and gs.crews.get("vesper", {}).get("hostile", false) == hostile0,
			"%s mid-hold: no job is started and the crew is no more hostile (%s)" % [what, runner.started])
		t._check(int(player.inventory.ammo.handgun) == rounds0 and gs.cash == cash0,
			"%s mid-hold: nothing is bought" % what)
		Input.action_release("interact")
		player.health.hp = player.health.max_hp
		for n in [dot, runner, player]:
			n.free()
