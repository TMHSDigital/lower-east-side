extends RefCounted
## What every shop of the city looks like, by rules: which trade is where, whose shop it is, what sort
## of sign it has, in which colors, and what is taped to its window. All of it comes from where the shop
## stands, so it is the same in every run. The first block is made by hand (shop_looks.gd).

const Names := preload("res://scripts/catalog/shop_names.gd")
const Sheet := preload("res://scripts/catalog/sign_sheet.gd")

## The game's own places among the shops, and their trades.
const OWN := {"bodega": "corner", "laundromat": "laundry", "pizzeria": "pizza", "fence": "pawn"}
const APART := 45.0  # meters from a shop to the next one of its trade, at least
const FAR := 70.0  # farther than this is far enough, where none has the first choice
const SAME_NAME := 110.0  # meters: closer than this no name is there twice
const TILE := 55.0  # meters to a square of what is kept to look up neighbors

## The word on the lit sign that hangs out over the sidewalk, for the trades that have one: which of the
## words in assets/props/neon.webp (dressing.gd, NEON), and how many in a hundred have it.
const NEON := {"bar": [0, 100], "liquor": [1, 62], "pizza": [3, 55], "coffee": [4, 50], "pharmacy": [5, 45], "pawn": [6, 62],
	"bakery": [8, 25], "records": [9, 45], "nails": [10, 50], "beepers": [11, 55], "taqueria": [12, 45], "shoes": [13, 40], "checks": [14, 45], "fish": [15, 35]}

## How many in a hundred have which sort of sign; what is left has none, only what is in the window.
const SORTS := {"board": 36, "lit": 25, "awning": 19, "paint": 6, "cloth": 6}
const HANG_ON := ["discount", "furniture", "thrift", "shoes", "cleaners", "hardware"]  # may have a banner...
const BANNERS := ["LOST OUR LEASE", "GOING OUT OF BUSINESS", "EVERYTHING MUST GO", "UNDER NEW MANAGEMENT", "SAME OLD OWNER", "GRAND OPENING", "WHOLESALE & RETAIL"]
const KNOWN := ["corner", "discount", "shoes", "thrift", "fish", "chinese", "bakery", "coffee", "bar"]  # ...or none at all: everybody knows what they are
const PANELS := {"checks": ["CASH", "HERE"], "pawn": ["WE BUY", "7 DAYS"], "travel": ["FAX", "HERE"], "locks": ["KEYS", "MADE"], "hardware": ["KEYS", "MADE"], "chinese": ["FREE", "DELIVERY"],
	"pizza": ["FREE", "DELIVERY"], "corner": ["OPEN", "LATE"], "laundry": ["OPEN", "7 DAYS"], "liquor": ["OPEN", "LATE"], "pharmacy": ["OPEN", "7 DAYS"], "beepers": ["CASH", "ONLY"],
	"furniture": ["EST.", "1952"], "candy": ["EST.", "1934"], "tailor": ["EST.", "1934"], "coffee": ["EST.", "1971"], "bakery": ["OPEN", "7 DAYS"]}

## Paint, letters, small letters (the same if it isn't told).
const BOARDS := [["4a1216", "e0b45a"], ["143a63", "f1ead8", "e6c34d"], ["1f4a2d", "ece2c4", "e7bd57"], ["15130f", "c9a24b"], ["e4dcc3", "1c2c4c", "8c2a1f"], ["b5451c", "f6e3ae", "f6e3ae"],
	["17171a", "e9e3d0", "e0604a"], ["20586b", "eef0e2", "f0d58a"], ["8a1f1a", "f3e6c0", "f0c24a"], ["c99a2e", "1d1a16", "5e1512"], ["d8d2c0", "1f4a2d", "a3271d"], ["2b3a34", "e8c96a", "d9d3bd"],
	["3a2b52", "ecd98f", "e9dcef"], ["5b3a1e", "f0dcae"], ["dfe3dc", "8f1a18", "1a2f66"]]
## Plastic, letters, the strip below, letters on it.
const LIT := [["f0e6c4", "a31b16", "1a2f66", "f0e6c4"], ["efe9da", "7a1230", "7a1230", "efe9da"], ["e8edf0", "a81c22", "a81c22", "e8edf0"], ["dce9e6", "0b4750", "0f5a63", "dce9e6"],
	["f1c62e", "161616", "161616", "f1c62e"], ["eef0ea", "16428a", "eef0ea", "26262a"], ["cfe0ec", "1d3f86", "cfe0ec", "b0262b"], ["f2ead0", "1d6a3a", "1d6a3a", "f2ead0"],
	["b3201a", "fff3cf", "f1c62e", "7a1210"], ["1a3f86", "f4f0df", "f4f0df", "a81c22"], ["f3e3c2", "5b2167", "5b2167", "f3e3c2"]]
## Cloth, letters, the strip that hangs, letters on it, the stripes at the ends ("" for none).
const CLOTH := [["1d4630", "efe6cc", "e9e0c6", "1d4630", "d9d0b6"], ["6a1a20", "efd9a0", "efd9a0", "6a1a20", ""], ["20586b", "eef0e2", "20586b", "eef0e2", ""], ["a8231c", "f7dc7e", "f7dc7e", "8a1a15", ""],
	["1b2f57", "f0e8cf", "f0e8cf", "1b2f57", "e6ddc2"], ["4a2f1c", "f0dcae", "4a2f1c", "f0dcae", ""], ["1a1a1c", "e9d08a", "1a1a1c", "e9d08a", ""], ["8a1f1a", "f3ead2", "f3ead2", "8a1f1a", "eadfc4"], ["55702f", "f4ecd0", "f4ecd0", "3c5220", ""]]
const GLASS := [["10100f", "e9c669"], ["123a2a", "f2e6c0"], ["5a1518", "f3dfa8"], ["14284e", "f1ead8"]]
const ON_GATE := ["efe3b8", "e0b32c", "e8e4d8"]
const SHEETS := [["ece6d6", "b81f1a"], ["f2d22e", "161616"], ["ece6d6", "143a7c"], ["b81f1a", "f5e9b8"]]

## What each trade hangs in its window, what is most like it first.
const PAPERS := {
	"corner": ["beer", "coffee", "roll", "farcall", "dunmore", "milk", "bombi", "luna", "nocredit", "zipple", "wexley", "tokens", "malt", "cat"],
	"laundry": ["washdry", "leave", "sameday"], "nails": ["manicure", "walkin"], "discount": ["mustgo", "sheets", "socks", "fans"], "checks": ["moneyorder", "bills", "farcall", "tokens"],
	"pizza": ["slice", "bombi", "zipple"], "tailor": ["hems", "sameday"], "liquor": ["wine", "beer", "malt", "nocredit"], "pharmacy": ["film", "cold", "bills"], "hardware": ["keys", "fans", "paint"],
	"barber": ["haircut", "walkin"], "chinese": ["dumpling", "lunch", "zipple"], "bakery": ["bagels", "dayold", "halfprice", "coffee"], "beepers": ["beeper", "farcall", "luna"], "locks": ["keys", "lockout"],
	"cleaners": ["shirts", "sameday", "hems"], "records": ["gig3", "dance2", "gig1", "dance", "gig4", "drummer"], "thrift": ["coats", "gig4", "drummer"], "fish": ["whiting", "porgy", "herring"],
	"botanica": ["candles"], "candy": ["pistachio", "halvah"], "taqueria": ["tacos", "special", "zipple"], "optical": ["chart", "exam"], "shoes": ["heels", "walkin"], "coffee": ["special", "soup", "cafe"],
	"travel": ["fares", "backmonday"], "furniture": ["sofa", "mustgo"], "pawn": ["gold", "backmonday"], "bar": ["happy", "beer", "gig3"], "tattoo": ["flash1", "flash2"]}
## What anybody lets people hang up.
const ANYBODY := ["lostcat", "forrent", "help", "gig4", "dance2", "drummer"]

static var _trades := {}  # kind of shop -> trade
static var _papers := {}

static func trade_of(kind: String) -> String:
	if _trades.is_empty():
		for t in Names.TRADES:
			for k in Names.TRADES[t].kinds:
				_trades[k] = t
	return _trades.get(kind, "")

## A whole number of its own for a place, 0 and up.
static func roll(xz: Vector2, what: int) -> int:
	return absi(hash(Vector3i(roundi(xz.x * 2.0), roundi(xz.y * 2.0), what)))

## Where things are, to find those near a point.
class Near:
	var _by := {}  # square -> [[Vector2, what]]

	func add(what: String, xz: Vector2) -> void:
		_by.get_or_add(Vector2i((xz / TILE).floor()), []).append([xz, what])

	## What there is within `reach` meters -> how far off the nearest of it is.
	func of(xz: Vector2, reach: float) -> Dictionary:
		var out := {}
		var lo := Vector2i(((xz - Vector2(reach, reach)) / TILE).floor())
		var hi := Vector2i(((xz + Vector2(reach, reach)) / TILE).floor())
		for x in range(lo.x, hi.x + 1):
			for y in range(lo.y, hi.y + 1):
				for e in _by.get(Vector2i(x, y), []):
					var d: float = xz.distance_to(e[0])
					if d < reach and d < out.get(e[1], INF):
						out[e[1]] = d
		return out

## Moves trades that would stand close together apart: each front keeps its `text` (the kind of shop) if none of
## its trade is within APART, and gets the trade that is farthest away otherwise. A shared front with every
## trade that near is marked `full`: there is no room for one more shop. `fixed`: those with `keeps` set
## don't change. `taken`: [[Vector2, trade]] of the places that aren't among the fronts.
static func spread(fronts: Array, taken: Array) -> void:
	var near := Near.new()
	for e in taken:
		near.add(e[1], e[0])
	for f in fronts:
		if f.has("keeps"):
			near.add(trade_of(f.text), f.xz)
	var all := Names.TRADES.keys()
	var used := {}
	for f in fronts:
		if f.has("keeps"):
			continue
		var h := roll(f.xz, 11)
		var want := "bar" if h % 45 == 0 else trade_of(f.text)
		var there := near.of(f.xz, FAR)
		if there.get(want, FAR) < APART:
			var best := -INF
			for i in all.size():
				var t: String = all[(i + h) % all.size()]
				var d: float = there.get(t, FAR)
				d = d - 1000.0 if d < APART else d - used.get(t, 0) * 0.02  # those there are few of come first
				if d > best:
					best = d
					want = t
			if best < 0.0 and f.has("part"):
				f.full = true
				continue
		if want != trade_of(f.text):
			var kinds: Array = Names.TRADES[want].kinds
			f.text = kinds[(h / 100) % kinds.size()]
		used[want] = used.get(want, 0) + 1
		near.add(want, f.xz)

## Gives each front its `look` (shop_looks.gd says what is in one) but for its papers.
static func dress(fronts: Array) -> void:
	var near := Near.new()
	for f in fronts:
		if f.has("look") and f.look.name != "":
			near.add(f.look.name, f.xz)
	for f in fronts:
		if f.has("look"):
			continue
		var trade := trade_of(f.text)
		var h := roll(f.xz, 21)
		var look := {"at": f.xz, "kind": f.text, "name": "", "how": "", "neon": neon(trade, f.xz), "up": []}
		f.look = look
		var names: Array = Names.TRADES[trade].names if trade != "" else []
		if names.is_empty():
			continue
		var how := sort_of(trade, h % 100)
		if f.has("part"):  # a narrower board is all there is room for
			look.part = f.part
			look.neon = -1
			if how != "" or f.part.y - f.part.x < 4.5:  # nor is there much of a window for papers
				how = "lit" if how == "lit" else "board"
		var c := roll(f.xz, 22)
		if how == "cloth" and (h / 100) % 3 > 0:  # only the banner: whose shop it is, nobody has painted yet
			look.how = how
			look.big = BANNERS[c % BANNERS.size()]
			look.tilt = ((c / 100) % 9 - 4) * 0.012
			look.colors = {"paper": Color(SHEETS[(c / 1000) % SHEETS.size()][0]), "ink": Color(SHEETS[(c / 1000) % SHEETS.size()][1])}
			continue
		if how == "":
			continue
		if how == "cloth":
			how = "board"
		var there := near.of(f.xz, SAME_NAME)
		var mine = null
		for i in names.size():
			var n: Array = names[(h / 1000 + i) % names.size()]
			if not there.has(n[0]):
				mine = n
				break
		if mine == null:
			continue
		near.add(mine[0], f.xz)
		if trade == "bakery" and not mine[2].contains("BAGELS"):
			look.neon = -1
		look.merge({"name": mine[0], "how": how, "big": mine[1], "sub": mine[2], "colors": colors(how, c, f.get("shut", false))}, true)
		if how in ["board", "lit"] and PANELS.has(trade) and not f.has("part") and (c / 7) % 3 == 0:
			look.panel = [[-1 if (c / 21) % 2 == 0 else 1] + PANELS[trade]]

static func sort_of(trade: String, h: int) -> String:
	for s in SORTS:
		h -= SORTS[s]
		if h < 0:
			return "board" if s == "cloth" and not trade in HANG_ON else s
	return "" if trade in KNOWN else "board"

static func neon(trade: String, xz: Vector2) -> int:
	return NEON[trade][0] if NEON.has(trade) and roll(xz, 77) % 100 < NEON[trade][1] else -1

static func colors(how: String, c: int, shut: bool) -> Dictionary:
	match how:
		"lit":
			var l: Array = LIT[c % LIT.size()]
			return {"paper": Color(l[0]), "ink": Color(l[1]), "band": Color(l[2]), "on_band": Color(l[3]), "side": Color(l[1]), "on_side": Color(l[0])}
		"awning":
			var a: Array = CLOTH[c % CLOTH.size()]
			var out := {"paper": Color(a[0]), "ink": Color(a[1]), "band": Color(a[2]), "on_band": Color(a[3])}
			if a[4] != "":
				out.stripe = Color(a[4])
			return out
		"paint":
			var g: Array = GLASS[c % GLASS.size()]
			return {"paper": Color(g[0]), "ink": Color(ON_GATE[c % ON_GATE.size()] if shut else g[1])}
	var b: Array = BOARDS[c % BOARDS.size()]
	return {"paper": Color(b[0]), "ink": Color(b[1]), "band": Color(b[0]), "on_band": Color(b[2] if b.size() > 2 else b[1]), "side": Color(b[1]), "on_side": Color(b[0])}

# ---------------------------------------------------------------- the window

const PANE := Vector2(-2.86, 2.50)  # where the glass begins and ends, seen from the street
const TOP := 2.25  # and its upper edge
const DOOR_ROOM := 0.12  # meters from a door's frame to the first paper

## The parts of the window where paper can hang: not on the door, `at` meters to the right of the middle
## and `half` as wide, nor on the next building (`part`). A front whose door isn't known has none.
static func panes(at: float, half: float, part := Vector2(-3, 3)) -> Array:
	var out := []
	for p in [Vector2(maxf(PANE.x, part.x + 0.14), at - half - DOOR_ROOM), Vector2(at + half + DOOR_ROOM, minf(PANE.y, part.y - 0.14))]:
		if p.y - p.x > 0.5:
			out.append(p)
	out.sort_custom(func(a, b): return a.y - a.x > b.y - b.x)
	return out

## Hangs the papers of a front that is open: `door` is [meters to the right of the middle, half as wide].
## A name painted on the glass takes the larger pane.
static func hang(f: Dictionary) -> void:
	var look: Dictionary = f.look
	if look.has("sign"):
		return
	look.up = []
	if f.get("shut", false):
		if look.how == "paint":
			look.colors = colors("paint", roll(f.xz, 22), true)
		return
	if not f.has("door"):
		if look.how == "paint":
			look.how = ""
			look.name = ""
		return
	var free := panes(f.door[0], f.door[1], f.get("part", Vector2(-3, 3)))
	if look.how == "paint":
		look.colors = colors("paint", roll(f.xz, 22), false)
		var p: Vector2 = free[0] if not free.is_empty() else Vector2.ZERO
		if p.y - p.x < 2.0:
			look.how = ""
			look.name = ""
		else:
			look.span = Vector2(p.x + 0.12, minf(p.y - 0.12, p.x + 3.3))
			free.remove_at(0)
	var trade := trade_of(f.text)
	var rng := RandomNumberGenerator.new()
	rng.seed = roll(f.xz, 31)
	var many := rng.randi_range(1, 3)
	if look.how == "":  # it has to say what it is
		many = 4
	if trade == "corner":
		many += 3
	var own: Array = PAPERS.get(trade, []).duplicate()
	if own.size() > 4:  # not every one of them has the same ones
		var first = own.pop_at(rng.randi() % 3)
		for i in own.size():
			own.append(own.pop_at(rng.randi() % (own.size() - i)))
		own.push_front(first)
	own = own.slice(0, many)
	if rng.randf() < 0.3:
		own.append(ANYBODY[rng.randi() % ANYBODY.size()])
	for p: Vector2 in free:
		var from_left := rng.randf() < 0.5
		var x := p.x + 0.04 if from_left else p.y - 0.04
		while not own.is_empty():
			var paper: String = own[0]
			var size := Vector2(Sheet.AT[paper][4], Sheet.AT[paper][5])
			if (p.y - x if from_left else x - p.x) < size.x + 0.04:
				break
			own.pop_front()
			var low := 0.0
			if size.y < 0.45 and not own.is_empty() and Sheet.AT[own[0]][5] < 0.45 and rng.randf() < 0.45:  # one under the other
				var below: String = own.pop_front()
				var wide: float = Sheet.AT[below][4]
				low = size.y + 0.05
				look.up.append([below, _at(x, maxf(size.x, wide), from_left), TOP - 0.03 - low - Sheet.AT[below][5] * 0.5, rng.randf_range(-3.0, 3.0)])
				size.x = maxf(size.x, wide)
			look.up.append([paper, _at(x, size.x, from_left), TOP - 0.03 - rng.randf() * 0.05 - size.y * 0.5, rng.randf_range(-2.5, 2.5)])
			x += (size.x + 0.05 + rng.randf() * 0.12) * (1.0 if from_left else -1.0)

static func _at(x: float, wide: float, from_left: bool) -> float:
	return x + wide * (0.5 if from_left else -0.5)
