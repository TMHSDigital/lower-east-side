extends RefCounted
## What the player carries to a fight: fists (always), one melee weapon, one gun, and
## the gun's rounds. Rounds are stored as one total per weapon (`ammo`, which is what
## the save keeps); `loaded` is how many of them are in the magazine, the rest are spare.

signal changed

const WeaponCatalog := preload("res://scripts/catalog/weapons.gd")

var melee := ""
var gun := ""
var ammo := {}  # weapon id -> rounds, loaded and spare together
var current := "fists"
var loaded := {}  # weapon id -> rounds in the magazine (never saved: a reload on load is fine)

## The most rounds one gun can hold: a full magazine plus the spare cap.
static func max_rounds(id: String) -> int:
	var w := WeaponCatalog.by_id(id)
	return int(w.get("mag", 0)) + int(w.get("reserve_max", 0))

## Takes a weapon into its slot (swapping out what was there) and makes it current.
## A gun arrives with a full magazine. Unknown ids and fists do nothing.
func give(id: String) -> void:
	var w := WeaponCatalog.by_id(id)
	if w.is_empty() or id == "fists":
		return
	if w.kind == "gun":
		gun = id
		loaded[id] = int(w.mag)
		ammo[id] = maxi(int(ammo.get(id, 0)), int(w.mag))
	else:
		melee = id
	current = id
	changed.emit()

## Adds spare rounds for a gun you hold, up to its cap. Returns how many were taken.
func add_ammo(id: String, rounds: int) -> int:
	if id != gun or rounds <= 0:
		return 0
	var before := int(ammo.get(id, 0))
	ammo[id] = mini(before + rounds, max_rounds(id))
	changed.emit()
	return int(ammo[id]) - before

## Everything you can hold right now, in cycling order.
func available() -> Array[String]:
	var out: Array[String] = ["fists"]
	if melee != "":
		out.append(melee)
	if gun != "":
		out.append(gun)
	return out

## Cycles to the next weapon: fists, melee, gun, then round to fists. Empty slots are skipped.
func next() -> void:
	_step(1)

## The same cycle backwards.
func prev() -> void:
	_step(-1)

func _step(dir: int) -> void:
	var list := available()
	var i := list.find(current)
	current = list[posmod(i + dir, list.size())]
	changed.emit()

## Spare rounds for the gun (total minus what's in the magazine).
func spare(id: String) -> int:
	return maxi(int(ammo.get(id, 0)) - int(loaded.get(id, 0)), 0)

## Rounds in the gun's magazine (0 with no gun).
func in_mag() -> int:
	return int(loaded.get(gun, 0)) if gun != "" else 0

## Spends one round from the gun's magazine. False (and nothing spent) with no gun or
## an empty magazine. Emits `changed` so GameState.ammo, which the save keeps, follows.
func fire_round() -> bool:
	if gun == "" or in_mag() <= 0:
		return false
	loaded[gun] = in_mag() - 1
	ammo[gun] = maxi(int(ammo.get(gun, 0)) - 1, 0)
	changed.emit()
	return true

## Fills the magazine from the spare rounds. False when there is nothing to do: no
## gun, a full magazine, or no spare rounds.
func reload() -> bool:
	if gun == "":
		return false
	var mag := int(WeaponCatalog.by_id(gun).get("mag", 0))
	var fill := mini(mag, int(ammo.get(gun, 0)))
	if fill <= in_mag():
		return false
	loaded[gun] = fill
	changed.emit()
	return true

## Death or a stripping: lose every weapon and round and fall back to fists.
func strip_all() -> void:
	melee = ""
	gun = ""
	ammo = {}
	loaded = {}
	current = "fists"
	changed.emit()

## The HUD line: "FISTS", "BAT", "HANDGUN 12 / 36".
func readout() -> String:
	var w := WeaponCatalog.by_id(current)
	if w.is_empty():
		return "FISTS"
	if w.kind == "gun":
		return "%s %d / %d" % [w.name, int(loaded.get(current, 0)), spare(current)]
	return w.name

## What the save keeps: the weapons held and the round totals.
func to_save() -> Dictionary:
	var ids: Array = []
	if melee != "":
		ids.append(melee)
	if gun != "":
		ids.append(gun)
	return {"weapons": ids, "ammo": ammo.duplicate()}

## Restores from save data (the shapes GameState holds). Unknown ids are dropped, rounds
## are capped, and the magazine comes back as full as the rounds allow.
func load_save(weapons: Array, rounds: Dictionary) -> void:
	strip_all()
	for id in weapons:
		var w := WeaponCatalog.by_id(str(id))
		if w.is_empty() or id == "fists":
			continue
		if w.kind == "gun":
			gun = id
		else:
			melee = id
	if gun != "":
		var total := clampi(int(rounds.get(gun, 0)), 0, max_rounds(gun))
		ammo[gun] = total
		loaded[gun] = mini(total, int(WeaponCatalog.by_id(gun).mag))
	current = "fists"
	changed.emit()
