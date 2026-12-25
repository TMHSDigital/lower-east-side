extends RefCounted
## Weapons for sale from contacts (contacts.gd `sells` and `ammo`): what a contact has
## for you right now, and buying it. Rep gates each weapon (weapons.gd `rep`); you pay
## from the cash on you only (GameState.spend_anywhere(price, false)), as on the street.
## A melee weapon is offered only if it beats the one you carry (so the bat isn't swapped
## back for knuckles), a gun only if you don't have it, and rounds only for the gun you
## hold while its rounds aren't full. Pure apart from buy(), so tests check it without a
## scene.

const WeaponCatalog := preload("res://scripts/catalog/weapons.gd")
const Inventory := preload("res://scripts/combat/inventory.gd")

const AMMO_PRICE := 60  # dollars for a magazine's worth of rounds; fewer cost their share

## What the contact would sell you next, as {kind: "weapon" or "ammo", id, name, price,
## rounds}, or {} for nothing. The first of `sells` (in order) you may buy, then rounds.
static func ware(contact: Dictionary, inv, rep_level: int) -> Dictionary:
	for id in contact.get("sells", []):
		var w := WeaponCatalog.by_id(id)
		if w.is_empty() or not WeaponCatalog.buyable(id) or rep_level < int(w.rep):
			continue
		if w.kind == "gun":
			if inv.gun == id:
				continue
		elif inv.melee == id or int(WeaponCatalog.by_id(inv.melee).get("price", 0)) >= int(w.price):
			continue
		return {"kind": "weapon", "id": id, "name": w.name, "price": int(w.price), "rounds": 0}
	var gun: String = contact.get("ammo", "")
	if gun != "" and inv.gun == gun and int(inv.ammo.get(gun, 0)) < Inventory.max_rounds(gun):
		var w := WeaponCatalog.by_id(gun)
		if rep_level >= int(w.rep):
			var n := mini(int(w.mag), Inventory.max_rounds(gun) - int(inv.ammo.get(gun, 0)))  # what still fits
			return {"kind": "ammo", "id": gun, "name": w.name, "price": ceili(AMMO_PRICE * float(n) / int(w.mag)), "rounds": n}
	return {}

## What a ware is called in its prompt and toast: "KNUCKLES", "12 handgun rounds".
static func label(item: Dictionary) -> String:
	if item.is_empty():
		return ""
	if item.kind == "ammo":
		return "%d %s round%s" % [item.rounds, String(WeaponCatalog.by_id(item.id).name).to_lower(), "" if item.rounds == 1 else "s"]
	return item.name

## Buys the ware into `inv` with the cash on you. Returns "" when bought, else why not.
## The inventory's `changed` signal keeps GameState.weapons and ammo in step.
static func buy(item: Dictionary, inv, state: Node) -> String:
	if item.is_empty():
		return "nothing for sale"
	if not state.spend_anywhere(int(item.price), false):
		return "That's $%d. You've got $%d on you." % [item.price, state.cash]
	if item.kind == "ammo":
		inv.add_ammo(item.id, int(item.rounds))
	else:
		inv.give(item.id)
	return ""
