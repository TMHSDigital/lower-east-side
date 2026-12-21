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
	var saved := [gs.cash, gs.stash]
	_shop(t, gs)
	_pickup(t)
	_drops(t)
	gs.cash = saved[0]
	gs.stash = saved[1]
	gs.cash_changed.emit(gs.cash)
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
