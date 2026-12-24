extends RefCounted
## What can be chosen in the character creator, and what each choice does to a look (look.gd).
## Nothing here draws or reads a key: creator.gd does that.
##
## A shop has tabs, and a tab has rows. A row is one of these:
##   {"pick": key}            one of a few: a garment, a color, a hairstyle, a skin...
##   {"slide": [low, high]}   a slider from -1 to 1, two ends of the same thing
##   {"slide": [name]}        a slider from 0 to 1
##   {"slide": ["height"]}    how tall, also from 0 to 1
##   {"pick": "spot"}         which place on the face the sliders are for

const Look := preload("res://scripts/look.gd")

const SHOPS: Array[String] = ["barber", "pharmacy", "thrift"]
## Where each tab leads: shop -> tabs. The words are in ui/strings.gd under "make_" + the name.
const TABS := {
	"barber": ["face", "build", "hair"],
	"pharmacy": ["skin"],
	"thrift": ["tops", "pants", "shoes", "hats", "outfits"],
}
## The two rails of each thrift tab: the thing itself, and what goes with it.
const RAILS := {"tops": ["top", "bot"], "pants": ["bot", "shoe"], "shoes": ["shoe", "bot"], "hats": ["hat", "top"], "outfits": ["all", "shoe"]}

const CLOTHES := {
	"top": ["tee", "long", "slimtee", "stripe", "blouse", "jacket", "suit"],
	"bot": ["jeans", "slacks", "leggings", "shorts", "skirt"],
	"all": ["overalls", "denim"],
	"shoe": ["boots", "leather", "black", "dress", "sneakers"],
	"hat": ["", "fedora"],
}
const COLORS: Array[String] = ["232327", "8a8a8a", "e8e4da", "9a7a50", "6b4a2f", "7a2f2b", "5d2230", "c08a2e", "4d5b3a", "2f5d62", "2f3d5d", "b46a78"]
## The color a garment without a picture of its own starts in.
const FIRST := {"top_tee": "e8e4da", "top_long": "2f5d62", "top_slimtee": "232327", "bot_leggings": "232327", "shoe_sneakers": "e8e4da"}
## Colors that go together, for Random: a top and pants.
const PAIRS := [["e8e4da", "2f3d5d"], ["7a2f2b", "232327"], ["2f5d62", "9a7a50"], ["c08a2e", "232327"], ["4d5b3a", "9a7a50"],
	["232327", "8a8a8a"], ["5d2230", "2f3d5d"], ["b46a78", "232327"], ["9a7a50", "6b4a2f"], ["8a8a8a", "232327"]]
const HAIR: Array[String] = ["", "short01", "short02", "short03", "short04", "afro01", "bob01", "bob02", "long01", "ponytail01", "braid01"]
const HAIR_COLORS: Array[String] = ["161212", "2a1c15", "4a2f1e", "6b4226", "8a5a30", "b98a4a", "d8bc7c", "8a3a1c", "8a8a8a", "d8d4cc", "7a2f5a", "2f5d8a"]
const BROWS: Array[String] = ["01", "02", "03", "06", "09", "12"]
const TONES: Array[String] = ["ffffff", "fff0e4", "f4e0e0", "f0dcc8", "e6c8b0", "d4b096", "bc967c", "a07c66"]

## The places on the face that have a dot in the mirror, and the whole face, with their
## sliders. Pulling at the face moves the first sideways and the second up and down.
const FACE := {
	"brows": [["brow-down", "brow-up"]],
	"eyes": [["eyes-small", "eyes-big"]],
	"nose": [["nose-narrow", "nose-wide"], ["nose-long"], ["nose-hump"]],
	"cheeks": [["cheeks-full"], ["cheekbones"]],
	"lips": [["mouth-wide"], ["lips-full"]],
	"jaw": [["jaw-narrow", "jaw-wide"], ["chin-long"]],
	"shape": [["features-1"], ["features-2"], ["features-3"], ["face-round"], ["face-square"], ["face-age"], ["ears-big"]],
}
## The body's point (look.gd) under each dot.
const DOTS := {
	"m": {"brows": 83, "eyes": 829, "nose": 718, "cheeks": 123, "lips": 717, "jaw": 113},
	"f": {"brows": 937, "eyes": 76, "nose": 795, "cheeks": 974, "lips": 834, "jaw": 962},
}
const PAIRED := [["nose-narrow", "nose-wide"], ["jaw-narrow", "jaw-wide"], ["eyes-small", "eyes-big"], ["brow-down", "brow-up"]]
const BUILD := [["body-lean", "body-heavy"], ["body-strong"], ["body-belly"], ["body-shoulders"]]
const MOST := 0.6  # how far Random moves a slider
const MOST_FACE := 5  # and how many of the face's

# ---------------------------------------------------------------- the rows

static func rows(shop: String, tab: String, _look: Dictionary, spot := "nose") -> Array:
	if shop == "thrift":
		var out := []
		for slot in RAILS[tab]:
			out.append({"pick": "wear:" + slot})
			out.append({"pick": "color:" + slot})
		return out
	match tab:
		"face":
			var out: Array = [{"pick": "spot"}] + FACE[spot].map(func(names): return {"slide": names})
			return out + [{"pick": "brow"}] if spot == "brows" else out
		"build":
			return [{"pick": "base"}] + BUILD.map(func(names): return {"slide": names}) + [{"slide": ["height"]}]
		"hair":
			return [{"pick": "hair"}, {"pick": "hair_color"}, {"pick": "brow"}]
		"skin":
			return [{"pick": "skin"}, {"pick": "tone"}, {"pick": "eyes"}]
	return []

## What a pick row offers with this look: the values themselves, in the order shown.
static func options(row: Dictionary, look: Dictionary) -> Array:
	var key: String = row.pick
	var slot := key.get_slice(":", 1)
	if key.begins_with("wear:"):
		return CLOTHES[slot]
	if key.begins_with("color:"):
		if not look.wear.has(slot):
			return []
		var part: Dictionary = Look.data()[look.base].parts["%s_%s" % [slot, look.wear[slot][0]]]
		return ([""] if part.has("own") else []) + (COLORS if part.has("tint") else [])
	match key:
		"base": return ["m", "f"]
		"skin": return range(1, Look.SKINS + 1)
		"tone": return TONES
		"eyes": return Look.EYES
		"hair": return HAIR
		"hair_color": return HAIR_COLORS
		"brow": return BROWS
	return []

## Which of options() the look has, or -1.
static func chosen(row: Dictionary, look: Dictionary) -> int:
	var key: String = row.pick
	var slot := key.get_slice(":", 1)
	var has: Variant = null
	if key.begins_with("wear:"):
		has = look.wear[slot][0] if look.wear.has(slot) else "" if slot == "hat" else null
	elif key.begins_with("color:"):
		has = look.wear[slot][1] if look.wear.has(slot) else null
	else:
		has = look[key]
	return options(row, look).find(has)

## The look with option number i of a pick row taken. With a closet, what is owned is put on in a
## color that is owned.
static func pick(row: Dictionary, look: Dictionary, i: int, closet := {}) -> Dictionary:
	var all := options(row, look)
	var out := look.duplicate(true)
	if i < 0 or i >= all.size():
		return out
	var key: String = row.pick
	var slot := key.get_slice(":", 1)
	if key.begins_with("color:"):
		out.wear[slot][1] = all[i]
	elif key.begins_with("wear:"):
		put_on(out, slot, all[i], closet)
	else:
		out[key] = all[i]
	return out

## Puts a garment on, "" for none (a hat). A whole outfit takes the place of a top and pants,
## and either of those takes it off again.
static func put_on(look: Dictionary, slot: String, part: String, closet := {}) -> void:
	var wear: Dictionary = look.wear
	if part == "":
		wear.erase(slot)
		return
	if wear.has(slot) and wear[slot][0] == part:
		return
	var name := "%s_%s" % [slot, part]
	wear[slot] = [part, closet[name][-1] if closet.has(name) else FIRST.get(name, "")]
	if slot == "all":
		wear.erase("top")
		wear.erase("bot")
	elif slot in ["top", "bot"]:
		wear.erase("all")
		for other in ["top", "bot"]:
			if not wear.has(other):
				wear[other] = Look.DEFAULT.wear[other].duplicate()
				for owned: String in closet:  # one's own, if there is one, and not something to pay for
					if owned.begins_with(other + "_"):
						wear[other] = [owned.trim_prefix(other + "_"), closet[owned][-1]]
						break

# ---------------------------------------------------------------- sliders

static func least(row: Dictionary) -> float:
	return -1.0 if row.slide.size() == 2 else 0.0

static func value(row: Dictionary, look: Dictionary) -> float:
	if row.slide[0] == "height":
		return inverse_lerp(Look.LOW, Look.HIGH, look.height)
	var high: float = look.sliders.get(row.slide[-1], 0.0)
	return high - look.sliders.get(row.slide[0], 0.0) if row.slide.size() == 2 else high

static func slide(row: Dictionary, look: Dictionary, to: float) -> Dictionary:
	var out := look.duplicate(true)
	to = Look.hundredth(clampf(to, least(row), 1.0))
	if row.slide[0] == "height":
		out.height = Look.hundredth(lerpf(Look.LOW, Look.HIGH, to))
		return out
	for i in row.slide.size():
		var v := to if i == row.slide.size() - 1 else -to
		if v > 0.0:
			out.sliders[row.slide[i]] = v
		else:
			out.sliders.erase(row.slide[i])
	return out

# ---------------------------------------------------------------- Random

## What goes together by nature, for Random: how often each tone, eye and hair color comes up on
## the three kinds of skin, which go round (1, 2, 3, 1...), and in fair or red hair's company.
const NATURE := [
	{"tones": {"ffffff": 6, "fff0e4": 1, "e6c8b0": 1, "d4b096": 1}, "eyes": {"brown": 14, "brownlight": 2},
		"hair": {"161212": 9, "2a1c15": 6, "4a2f1e": 1}},
	{"tones": {"ffffff": 5, "fff0e4": 2, "f0dcc8": 2, "e6c8b0": 2, "d4b096": 1}, "eyes": {"brown": 12, "brownlight": 3},
		"hair": {"161212": 9, "2a1c15": 6, "4a2f1e": 2}},
	{"tones": {"ffffff": 5, "fff0e4": 2, "f4e0e0": 1, "f0dcc8": 2, "e6c8b0": 1}, "eyes": {"brown": 7, "brownlight": 4, "green": 2, "blue": 2, "deepblue": 1, "grey": 1},
		"hair": {"161212": 2, "2a1c15": 5, "4a2f1e": 5, "6b4226": 5, "8a5a30": 3, "b98a4a": 2, "d8bc7c": 2, "8a3a1c": 1}},
]
const FAIR := {"b98a4a": true, "d8bc7c": true, "8a3a1c": true}
const FAIR_EYES := {"blue": 4, "lightblue": 1, "green": 3, "grey": 2, "bluegreen": 1, "brownlight": 3, "brown": 2}
const GRAY := {"8a8a8a": 3, "d8d4cc": 2}
const GRAYING: Array[float] = [0.0, 0.15, 0.65]  # how often by age: young, middle-aged, old
const UNUSUAL := 0.08  # how often anything goes

static func _weighted(from: Dictionary, rng: RandomNumberGenerator) -> String:
	var left := rng.randf() * float(from.values().reduce(func(a, b): return a + b))
	for key in from:
		left -= from[key]
		if left < 0.0:
			return key
	return from.keys()[-1]

## A look rolled at random: everything, or only what one shop changes.
static func random(look: Dictionary, shop: String, rng: RandomNumberGenerator) -> Dictionary:
	var out := look.duplicate(true)
	var any := func(list: Array) -> Variant: return list[rng.randi_range(0, list.size() - 1)]
	if shop in ["", "barber"]:
		out.base = any.call(["m", "f"])
		out.sliders = {}
		out.height = Look.hundredth(rng.randf_range(1.63, 1.87))
		for names in BUILD:
			if rng.randf() < 0.6:
				out = slide({"slide": names}, out, rng.randf_range(-MOST if names.size() == 2 else 0.0, MOST))
		var face := PAIRED.duplicate()
		for n in Look.SLIDERS:
			if not n.begins_with("body-") and not PAIRED.any(func(p): return n in p):
				face.append([n])
		for i in rng.randi_range(2, MOST_FACE):
			var names: Array = face.pop_at(rng.randi_range(0, face.size() - 1))
			out = slide({"slide": names}, out, rng.randf_range(-MOST if names.size() == 2 else 0.1, MOST))
	if shop in ["", "pharmacy"]:
		out.skin = rng.randi_range(1, Look.SKINS)
		out.tone = _weighted(NATURE[(out.skin - 1) % 3].tones, rng) if rng.randf() > UNUSUAL else any.call(TONES)
	var kind := (int(out.skin) - 1) % 3
	if shop in ["", "barber"]:
		out.hair = any.call(HAIR)
		while out.hair == "afro01" and kind != 0 and rng.randf() < 0.85:
			out.hair = any.call(HAIR)
		out.brow = any.call(BROWS)
		if rng.randf() < UNUSUAL:
			out.hair_color = any.call(HAIR_COLORS)
		else:
			out.hair_color = _weighted(GRAY if rng.randf() < GRAYING[(int(out.skin) - 1) / 3] else NATURE[kind].hair, rng)
	if shop in ["", "pharmacy"]:
		if rng.randf() < UNUSUAL:
			out.eyes = any.call(Look.EYES)
		else:
			out.eyes = _weighted(FAIR_EYES if kind == 2 and FAIR.has(out.hair_color) else NATURE[kind].eyes, rng)
	if shop in ["", "thrift"]:
		out.wear = {}
		var pair: Array = any.call(PAIRS)
		if rng.randf() < 0.15:
			out.wear["all"] = [any.call(CLOTHES.all), ""]
		else:
			for i in 2:
				var slot: String = ["top", "bot"][i]
				var part: String = any.call(CLOTHES[slot])
				var own: bool = Look.data()[out.base].parts[slot + "_" + part].has("own")
				out.wear[slot] = [part, "" if own and rng.randf() < 0.6 else pair[i]]
		var shoe: String = any.call(CLOTHES.shoe)
		out.wear["shoe"] = [shoe, FIRST.get("shoe_" + shoe, "")]
		if rng.randf() < 0.15:
			out.wear["hat"] = ["fedora", any.call(["", "232327", "6b4a2f"])]
	return out
