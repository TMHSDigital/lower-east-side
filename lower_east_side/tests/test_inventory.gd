extends RefCounted
## Task 11: the weapons catalog and the inventory (one melee slot, one gun slot, ammo).

const GROUP := "inventory"

static func run(t: SceneTree) -> void:
	var W = load("res://scripts/catalog/weapons.gd")
	var Inv = load("res://scripts/combat/inventory.gd")
	var f: Dictionary = W.by_id("fists")
	var k: Dictionary = W.by_id("knuckles")
	var b: Dictionary = W.by_id("bat")
	var g: Dictionary = W.by_id("handgun")
	t._check(f.damage < k.damage and k.damage < b.damage, "fists < knuckles < bat in damage")
	t._check(b.knockdown and not k.knockdown and g.mag == 12 and g.kind == "gun", "the bat knocks down; the handgun has a 12 round magazine")

	var inv = Inv.new()
	t._check(inv.current == "fists" and inv.available() == ["fists"], "starts with fists only")
	inv.next()
	t._check(inv.current == "fists", "next with only fists stays on fists")
	inv.give("knuckles")
	inv.give("bat")
	t._check(inv.melee == "bat" and inv.available() == ["fists", "bat"], "one melee slot: the bat replaced the knuckles")
	inv.give("handgun")
	t._check(inv.gun == "handgun" and inv.current == "handgun", "the gun slot filled and the new weapon is in hand")
	inv.next()
	t._check(inv.current == "fists", "next wraps from the gun to fists")
	inv.next()
	t._check(inv.current == "bat", "next goes fists -> melee")
	inv.next()
	t._check(inv.current == "handgun", "next goes melee -> gun")
	inv.prev()
	t._check(inv.current == "bat", "prev goes back")
	inv.give("fists")
	t._check(inv.melee == "bat", "giving fists changes nothing")

	inv.current = "handgun"
	t._check(inv.readout() == "HANDGUN 12 / 0", "a fresh gun reads the magazine and no spares: %s" % inv.readout())
	var took: int = inv.add_ammo("handgun", 36)
	t._check(took == 36 and inv.readout() == "HANDGUN 12 / 36", "36 spare rounds: %s" % inv.readout())
	took = inv.add_ammo("handgun", 100)
	t._check(took == 12 and inv.spare("handgun") == 48, "ammo caps at the reserve max (took %d, spare %d)" % [took, inv.spare("handgun")])
	t._check(inv.add_ammo("bat", 5) == 0, "no ammo for a weapon that has none")
	inv.current = "bat"
	t._check(inv.readout() == "BAT", "a melee weapon reads its name")

	var saved: Dictionary = inv.to_save()
	var inv2 = Inv.new()
	inv2.load_save(saved.weapons, saved.ammo)
	t._check(inv2.melee == "bat" and inv2.gun == "handgun" and inv2.ammo.handgun == inv.ammo.handgun, "save round trip keeps weapons and rounds")
	t._check(inv2.readout() == "FISTS", "a loaded save starts on fists")
	inv2.current = "handgun"
	t._check(inv2.readout() == "HANDGUN 12 / 48", "a loaded gun refills its magazine from the rounds")
	var inv3 = Inv.new()
	inv3.load_save(["junk", "handgun", "fists"], {"handgun": 9999})
	t._check(inv3.gun == "handgun" and inv3.ammo.handgun == 60 and inv3.melee == "", "load drops unknown ids and caps rounds")
	inv.strip_all()
	t._check(inv.available() == ["fists"] and inv.current == "fists" and inv.ammo.is_empty(), "strip_all leaves only fists")

	# The HUD shows the weapon line and the health bar.
	var gs: Node = t.root.get_node("GameState")
	var saved_cash = gs.cash
	var HudScript = load("res://scripts/hud.gd")
	var hud: CanvasLayer = HudScript.new()
	t.root.add_child(hud)
	var HealthScript = load("res://scripts/combat/health.gd")
	var health = HealthScript.new()
	t.root.add_child(health)
	var inv4 = Inv.new()
	inv4.give("handgun")
	inv4.add_ammo("handgun", 36)
	hud.bind_player(inv4, health)
	hud._process(0.0)
	t._check(hud.weapon_label.text == "HANDGUN 12 / 36", "the HUD shows HANDGUN 12 / 36 (%s)" % hud.weapon_label.text)
	health.take(40.0, 0, null)
	hud._process(0.0)
	t._check(is_equal_approx(hud.health_bar.value, 60.0), "the health bar follows hp (%s)" % hud.health_bar.value)
	health.queue_free()
	hud.queue_free()
	gs.cash = saved_cash
	t._finished.append(GROUP)
