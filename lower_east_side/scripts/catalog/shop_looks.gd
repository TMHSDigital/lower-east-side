extends RefCounted
## How the shop fronts of a block look: whose shop it is, what kind of sign it has and what is in the
## window. `text` in signs.gd stays the kind of shop, which the goods, the doors and the interiors go
## by; `name` is only what somebody reads. A front that isn't in here gets the plain lettering of signs.gd.
##
## So far one block, to judge the style by: Ludlow Street from Rivington to Delancey (#126).
##
## `at`: the front's place. `kind`: its `text`, so that a change to the map can't hang a sign on the wrong
## shop. `sign`: a picture of sign_sheet.gd, on a board ("board"), a box with tubes in it ("lit"), a cloth
## awning ("awning"), a banner ("cloth"), painted on the gate or the glass ("paint"), or none ("").
## `neon`: which of the lit signs hangs out over the sidewalk (dressing.gd), -1 for none.
## `up`: what is taped to the window: [picture, meters to the right of the front's middle, meters up to
## its middle, degrees askew].

const BLOCK := [
	# East side, from Rivington Street down
	{"at": Vector2(-91.16, -103.11), "kind": "PAWN", "name": "Kirschner Loans", "sign": "kirschner", "how": "lit", "neon": 6,
		"up": [["gold", -2.45, 1.86, -2.0]]},
	{"at": Vector2(-95.51, -91.93), "kind": "CANDY & NUTS", "name": "Mandelbaum Nuts & Candy", "sign": "mandelbaum", "how": "board", "neon": -1,
		"up": [["pistachio", -2.45, 2.02, 2.0], ["halvah", -1.80, 2.04, -1.5]]},
	{"at": Vector2(-97.69, -86.34), "kind": "DISCOUNT", "name": "", "sign": "banner", "how": "cloth", "neon": -1,
		"up": [["mustgo", -0.38, 1.80, 1.0], ["sheets", 0.32, 2.02, -3.0], ["socks", 0.90, 1.98, 2.0], ["mustgo", 2.12, 1.80, -1.0]]},
	{"at": Vector2(-104.23, -69.56), "kind": "WINES", "name": "Tannenbaum Wines & Liquors", "sign": "tannenbaum", "how": "lit", "neon": 1, "up": []},
	{"at": Vector2(-108.57, -58.43), "kind": "RECORDS", "name": "Scratch & Dent Records", "sign": "scratch", "how": "board", "neon": -1,
		"up": [["gig1", -1.25, 1.92, -3.0], ["gig2", -0.76, 1.90, 2.0], ["gig1", -0.27, 1.93, 1.0], ["drummer", 2.26, 1.95, -4.0], ["gig2", 1.84, 1.90, 3.0]]},
	{"at": Vector2(-110.75, -52.84), "kind": "BAKERY", "name": "Shulman & Shulman", "sign": "shulman", "how": "awning", "neon": -1,
		"up": [["halfprice", 2.15, 1.98, 2.0]]},
	{"at": Vector2(-112.93, -47.25), "kind": "FISH MARKET", "name": "Lupo & Sons", "sign": "lupo", "how": "board", "neon": -1,
		"up": [["whiting", -2.50, 2.06, -2.0], ["porgy", -1.98, 2.04, 3.0]]},
	# The corner store everybody knows without a sign
	{"at": Vector2(-115.11, -41.66), "kind": "GROCERY", "name": "", "sign": "", "how": "", "neon": -1,
		"up": [["beer", -0.40, 1.81, -1.0], ["dunmore", 0.26, 1.80, 1.0], ["farcall", 0.92, 1.81, 0.0], ["coffee", 1.53, 2.04, -3.0], ["roll", 1.54, 1.63, 2.0],
			["luna", 2.17, 1.80, 1.5], ["cat", -0.48, 1.18, 3.0], ["nocredit", 1.55, 1.20, -2.0], ["milk", 2.25, 1.14, -3.0],
			["coldbeer", -0.55, 2.80, 1.0], ["icecold", 0.95, 2.82, -1.0]]},
	{"at": Vector2(-117.29, -36.07), "kind": "CANDY & NUTS", "name": "Roth & Raisin", "sign": "raisin", "how": "awning", "neon": -1,
		"up": [["pistachio", 2.20, 1.98, -2.0]]},
	{"at": Vector2(-123.84, -19.26), "kind": "TAILOR", "name": "Perlmutter Custom Tailor", "sign": "perlmutter", "how": "board", "neon": -1,
		"up": [["saturday", 0.70, 1.55, 2.0]]},
	{"at": Vector2(-126.02, -13.67), "kind": "TRAVEL AGENCY", "name": "Polonaise Travel", "sign": "polonaise", "how": "lit", "neon": -1,
		"up": [["backmonday", -0.60, 1.60, -4.0]]},
	{"at": Vector2(-128.19, -8.08), "kind": "LOCKSMITH", "name": "Mrozek Locks & Gates", "sign": "mrozek", "how": "paint", "at_sign": Vector2(-0.18, 1.32), "neon": -1, "up": []},
	{"at": Vector2(-130.37, -2.49), "kind": "DRY CLEANING", "name": "Ready Tuesday Cleaners", "sign": "tuesday", "how": "lit", "neon": -1,
		"up": [["shirts", -2.45, 1.95, 1.0], ["sameday", -1.78, 2.02, -3.0]]},
	# West side
	{"at": Vector2(-105.25, -108.89), "kind": "BOTANICA", "name": "Botanica Siete Rayos", "sign": "sieterayos", "how": "board", "neon": -1, "up": []},
	{"at": Vector2(-107.44, -103.30), "kind": "CHECK CASHING", "name": "Fifth Friday Check Cashing", "sign": "fifthfriday", "how": "lit", "neon": -1,
		"up": [["moneyorder", 2.12, 1.90, 1.0], ["bills", 1.42, 2.04, -1.0], ["farcall", -1.18, 1.81, 1.0]]},
	{"at": Vector2(-109.63, -97.71), "kind": "BOTANICA", "name": "Botanica Agua Clara", "sign": "aguaclara", "how": "awning", "neon": -1,
		"up": [["candles", 2.20, 1.86, -1.0]]},
	{"at": Vector2(-111.82, -92.12), "kind": "TAILOR", "name": "Gruszka Alterations", "sign": "gruszka", "how": "paint", "at_sign": Vector2(-0.85, 1.70), "neon": -1, "up": []},
	{"at": Vector2(-116.21, -80.89), "kind": "DUMPLINGS", "name": "Four Tables Dumpling House", "sign": "fourtables", "how": "awning", "neon": -1,
		"up": [["dumpling", 2.12, 1.84, 0.0], ["lunch", 1.48, 1.83, 2.0]]},
	{"at": Vector2(-137.49, -29.78), "kind": "RECORDS", "name": "La Aguja Records", "sign": "aguja", "how": "board", "neon": -1,
		"up": [["dance", -2.45, 1.82, 1.0], ["dance", -1.84, 1.80, -2.0]]},
	{"at": Vector2(-139.62, -24.17), "kind": "DELI", "name": "Zablocki Delicatessen", "sign": "zablocki", "how": "board", "neon": -1, "up": []},
	{"at": Vector2(-141.75, -18.56), "kind": "FISH MARKET", "name": "Shapiro Herring & Fish", "sign": "shapiro", "how": "board", "neon": -1,
		"up": [["herring", -2.45, 2.03, -2.0], ["whiting", 2.20, 2.04, 3.0]]},
	{"at": Vector2(-143.88, -12.95), "kind": "OPTICAL", "name": "Big E Optical", "sign": "bige", "how": "lit", "neon": -1,
		"up": [["chart", -2.52, 1.80, 0.0], ["exam", -1.90, 2.04, 1.0]]},
	{"at": Vector2(-146.01, -7.34), "kind": "LAUNDROMAT", "name": "Halina's Wash & Fold", "sign": "halina", "how": "lit", "neon": -1,
		"up": [["washdry", 0.60, 1.60, -1.0]]},
]

## Doors of the houses, with their names and numbers, on the gates of fronts that have no shop:
## `at` the front's middle, `n` the way it faces, `x` meters to the right of that.
const HOUSES := [
	{"at": Vector2(-93.33, -97.52), "n": Vector2(-0.932, -0.363), "x": 1.6, "door": "rosalind"},
	{"at": Vector2(-106.40, -64.00), "n": Vector2(-0.932, -0.363), "x": 1.6, "door": "plain"},
	{"at": Vector2(-122.74, -64.17), "n": Vector2(0.932, 0.363), "x": 1.6, "door": "corinth"},
]

## Gives the fronts of signs.gd that are in the block above their looks, as `look`.
static func dress(fronts: Array) -> void:
	for b in BLOCK:
		for f in fronts:
			if f.text == b.kind and f.xz.distance_to(b.at) < 1.0:
				f.look = b
				break

## The doors of the houses, as signs to put up (signs.gd).
static func houses() -> Array:
	return HOUSES.map(func(h): return {"xz": h.at + h.n * 0.05, "n": h.n, "house": h})
