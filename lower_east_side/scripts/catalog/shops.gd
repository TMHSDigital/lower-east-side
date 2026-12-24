extends RefCounted
## The shops that change how the player looks during a run, as data: which of the city's shop
## signs are open, what everything costs, and what a new look comes to. Change a price here and
## nowhere else.

const Look := preload("res://scripts/look.gd")

## The open ones, by where signs.gd's shop_fronts() puts their signs. They stay out of
## places.gd: a place this close to a sign takes the sign away.
const OPEN: Array[Dictionary] = [
	{"kind": "barber", "sign": "BARBER", "xz": Vector2(-213.78, -208.80)},
	{"kind": "thrift", "sign": "THRIFT", "xz": Vector2(-299.77, -178.91)},
	{"kind": "barber", "sign": "BARBER", "xz": Vector2(61.84, 211.00)},
	{"kind": "pharmacy", "sign": "PHARMACY", "xz": Vector2(67.42, 213.20)},
	{"kind": "thrift", "sign": "THRIFT", "xz": Vector2(73.00, 215.41)},
]

const HAIR := {"": 10, "short01": 15, "short02": 15, "short03": 20, "short04": 20, "afro01": 25,
	"bob01": 25, "bob02": 30, "ponytail01": 35, "long01": 40, "braid01": 40}  # "" is a shave
const HAIR_COLOR := 20
const BROWS := 5
const CLOTHES := {
	"top_tee": 15, "top_slimtee": 15, "top_long": 20, "top_stripe": 35, "top_blouse": 35, "top_jacket": 80, "top_suit": 140,
	"bot_shorts": 20, "bot_leggings": 20, "bot_jeans": 35, "bot_skirt": 45, "bot_slacks": 70,
	"all_overalls": 75, "all_denim": 90,
	"shoe_leather": 40, "shoe_boots": 45, "shoe_dress": 55, "shoe_sneakers": 60, "shoe_black": 65,
	"hat_fedora": 30,
}
const NEW_COLOR := 0.25  # of a garment's price, for another color of one you own; rounded up

## What a run's shops may change; everything else stays as it was made.
const CHANGES := {"barber": ["hair", "hair_color", "brow"], "thrift": ["wear"]}

## The look `was` with only what this kind of shop sells taken from `to`.
static func only(kind: String, was: Dictionary, to: Dictionary) -> Dictionary:
	var out := was.duplicate(true)
	for key in CHANGES.get(kind, []):
		out[key] = to[key].duplicate(true) if to[key] is Dictionary else to[key]
	return out

## What a garment in a color costs somebody with this closet: 0 when they own it.
static func garment(part: String, color: String, closet: Dictionary) -> int:
	var full: int = CLOTHES.get(part, 0)
	if not closet.has(part):
		return full
	return 0 if color in closet[part] else ceili(full * NEW_COLOR)

## What going from one look to another costs: a list of {what, part, price}. `what` is
## "hair", "shave", "hair_color", "brow", "wear" or "color" (a new color of an owned garment).
static func bill(was: Dictionary, to: Dictionary, closet: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if to.hair != was.hair:
		out.append({"what": "shave" if to.hair == "" else "hair", "part": "", "price": HAIR.get(to.hair, 0)})
	if to.hair_color != was.hair_color:
		out.append({"what": "hair_color", "part": "", "price": HAIR_COLOR})
	if to.brow != was.brow:
		out.append({"what": "brow", "part": "", "price": BROWS})
	for slot in to.wear:
		var part := "%s_%s" % [slot, to.wear[slot][0]]
		var price := garment(part, to.wear[slot][1], closet)
		if price > 0:
			out.append({"what": "color" if closet.has(part) else "wear", "part": part, "price": price})
	return out

static func total(lines: Array[Dictionary]) -> int:
	var sum := 0
	for line in lines:
		sum += line.price
	return sum
