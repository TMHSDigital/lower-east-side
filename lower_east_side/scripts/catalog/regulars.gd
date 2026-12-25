extends RefCounted
## The regulars: the people who are always there. Who they are, where they sit and when.
## world/regulars.gd puts them on the street, catalog/street_talk.gd says what they say.
##
## A group has its place on a building's wall (`at`, on the ground plane), the way out of the
## wall to the street (`n`) and how wide the sidewalk is there (`walk`), all measured on the
## map. On another map the wall isn't there, and neither is the group.
##
## Their hours are the clock's, over midnight as 25, 26, ... `clock()` tells what time it is.

const DayNight := preload("res://scripts/day_night.gd")

## seat: "step" (k: which step, 1 the lowest), "crate", "chair" or "stand". x, z: meters along the
## wall and out from it (steps have their own z). turn: degrees they face away from straight out.
const GROUPS: Array[Dictionary] = [
	{"id": "allen", "at": Vector2(-183.4, -171.3), "n": Vector2(-0.931, -0.366), "walk": 3.31, "seat": "stoop",
		"stone": Color(0.34, 0.21, 0.16), "door": Color(0.09, 0.14, 0.1), "people": [
		{"who": "Female_Party_02", "seat": "step", "k": 3, "x": 0.42, "from": 6.5, "to": 23.5},
		{"who": "Business_Male_07", "seat": "step", "k": 2, "x": -0.5, "from": 8.0, "to": 21.5, "holds": "cup"},
		{"who": "Medical_Female_01", "seat": "step", "k": 4, "x": -0.45, "from": 5.0, "to": 10.5, "holds": "cup"},
		{"who": "Male_Adult_06", "seat": "stand", "x": 1.75, "z": 0.75, "turn": -48.0, "from": 14.5, "to": 24.5}]},
	{"id": "eldridge", "at": Vector2(-304.8, -123.5), "n": Vector2(-0.932, -0.364), "walk": 2.98, "seat": "stoop",
		"stone": Color(0.42, 0.4, 0.37), "door": Color(0.2, 0.05, 0.04), "people": [
		{"who": "Female_Adult_09", "seat": "step", "k": 3, "x": -0.4, "from": 7.0, "to": 20.5},
		{"who": "Gardener_Male_01", "seat": "stand", "x": -1.75, "z": 0.7, "turn": 45.0, "from": 6.0, "to": 18.5},
		{"who": "Male_Adult_20", "seat": "step", "k": 2, "x": 0.45, "from": 16.0, "to": 28.5}]},
	{"id": "ludlow", "at": Vector2(-94.4, -94.6), "n": Vector2(-0.931, -0.366), "walk": 3.28, "seat": "crates", "skully": true, "people": [
		{"who": "Sports_Male_04", "seat": "crate", "x": -0.55, "z": 0.5, "turn": 12.0, "from": 10.0, "to": 23.0},
		{"who": "Female_Adult_17", "seat": "crate", "x": 0.5, "z": 0.5, "turn": -14.0, "from": 11.0, "to": 22.0},
		{"who": "Male_Adult_01", "seat": "stand", "x": 1.7, "z": 0.75, "turn": -50.0, "from": 12.0, "to": 20.5}]},
	{"id": "essex", "at": Vector2(-20.3, -70.2), "n": Vector2(-0.931, -0.364), "walk": 4.64, "seat": "stoop", "radio": true,
		"stone": Color(0.3, 0.2, 0.17), "door": Color(0.05, 0.06, 0.1), "people": [
		{"who": "Female_Adult_04", "seat": "step", "k": 4, "x": 0.35, "from": 13.0, "to": 27.5},
		{"who": "Male_Adult_16", "seat": "step", "k": 2, "x": -0.5, "from": 12.0, "to": 26.0},
		{"who": "Female_Adult_12", "seat": "stand", "x": 1.8, "z": 0.8, "turn": -46.0, "from": 14.0, "to": 25.5}]},
	{"id": "clinton", "at": Vector2(93.3, 196.0), "n": Vector2(0.929, 0.369), "walk": 4.54, "seat": "stoop",
		"stone": Color(0.38, 0.26, 0.2), "door": Color(0.06, 0.1, 0.18), "people": [
		{"who": "Business_Female_03", "seat": "step", "k": 3, "x": 0.42, "from": 17.0, "to": 22.5, "holds": "cup"},
		{"who": "Male_Adult_11", "seat": "step", "k": 2, "x": -0.45, "from": 9.0, "to": 23.0},
		{"who": "Female_Adult_01", "seat": "stand", "x": -1.8, "z": 0.8, "turn": 48.0, "from": 8.0, "to": 19.5}]},
	{"id": "norfolk", "at": Vector2(60.2, -136.5), "n": Vector2(0.929, 0.37), "walk": 4.03, "seat": "crates", "people": [
		{"who": "Female_Adult_14", "seat": "chair", "x": -0.55, "z": 0.55, "turn": 15.0, "from": 8.0, "to": 21.0, "holds": "cup"},
		{"who": "Female_Adult_08", "seat": "crate", "x": 0.55, "z": 0.5, "turn": -18.0, "from": 10.0, "to": 23.0}]},
	{"id": "stanton", "at": Vector2(-122.7, -269.7), "n": Vector2(0.368, -0.93), "walk": 3.18, "seat": "crates", "people": [
		{"who": "Business_Male_06", "seat": "stand", "x": 0.95, "z": 0.65, "turn": -42.0, "from": 9.0, "to": 25.5, "holds": "cup"},
		{"who": "Chef_Female_01", "seat": "crate", "x": -0.3, "z": 0.5, "turn": 16.0, "from": 10.0, "to": 26.0}]},
	{"id": "norfolk_low", "at": Vector2(11.3, -12.6), "n": Vector2(0.929, 0.37), "walk": 3.91, "seat": "stoop",
		"stone": Color(0.4, 0.31, 0.24), "door": Color(0.16, 0.09, 0.05), "people": [
		{"who": "Sports_Female_02", "seat": "step", "k": 2, "x": 0.5, "from": 6.0, "to": 13.5},
		{"who": "Female_Adult_15", "seat": "step", "k": 3, "x": -0.42, "from": 18.0, "to": 29.5}]},
]

## Those who come out when a hydrant is open (world/hydrants.gd): Curtis Boone and whoever is hot.
## `hydrant`: where it stands along the wall. `does`: the moves they do again and again.
const WATERS: Array[Dictionary] = [
	{"id": "ludlow_water", "at": Vector2(-111.6, -50.4), "n": Vector2(-0.931, -0.366), "walk": 3.43, "seat": "stand", "hydrant": 0.0, "people": [
		{"who": "Construction_Male_01", "seat": "stand", "x": 1.25, "z": 2.75, "turn": -62.0, "from": 5.0, "to": 29.0, "holds": "wrench"},
		{"who": "Male_Adult_08", "seat": "stand", "x": -1.75, "z": 2.95, "turn": 38.0, "from": 5.0, "to": 29.0, "base": "dance"},
		{"who": "Female_Adult_07", "seat": "stand", "x": -2.8, "z": 2.8, "turn": 52.0, "from": 5.0, "to": 29.0, "does": ["clap", "laugh", "cheer"]},
		{"who": "Female_Adult_02", "seat": "stand", "x": 2.6, "z": 0.55, "turn": -30.0, "from": 5.0, "to": 29.0, "does": ["laugh", "clap"]}]},
	{"id": "norfolk_water", "at": Vector2(93.9, -223.3), "n": Vector2(0.929, 0.371), "walk": 4.68, "seat": "stand", "hydrant": 0.0, "people": [
		{"who": "Construction_Male_01", "seat": "stand", "x": 1.25, "z": 4.0, "turn": -62.0, "from": 5.0, "to": 29.0, "holds": "wrench"},
		{"who": "Male_Adult_08", "seat": "stand", "x": -1.75, "z": 4.2, "turn": 38.0, "from": 5.0, "to": 29.0, "base": "dance"},
		{"who": "Female_Adult_07", "seat": "stand", "x": -2.8, "z": 4.05, "turn": 52.0, "from": 5.0, "to": 29.0, "does": ["clap", "laugh", "cheer"]},
		{"who": "Female_Adult_02", "seat": "stand", "x": 2.6, "z": 0.8, "turn": -30.0, "from": 5.0, "to": 29.0, "does": ["laugh", "clap"]}]},
]

## Everybody's height. Hers is what is left of five foot seven.
const TALL := {"Female_Party_02": 1.68, "Business_Male_07": 1.72, "Medical_Female_01": 1.63, "Male_Adult_06": 1.84,
	"Female_Adult_09": 1.6, "Gardener_Male_01": 1.76, "Male_Adult_20": 1.8, "Sports_Male_04": 1.81, "Female_Adult_17": 1.69,
	"Male_Adult_01": 1.77, "Female_Adult_04": 1.7, "Male_Adult_16": 1.83, "Female_Adult_12": 1.62, "Business_Female_03": 1.68,
	"Male_Adult_11": 1.86, "Female_Adult_01": 1.66, "Female_Adult_14": 1.64, "Female_Adult_08": 1.71, "Business_Male_06": 1.78,
	"Chef_Female_01": 1.61, "Sports_Female_02": 1.67, "Female_Adult_15": 1.72, "Construction_Male_01": 1.79}

const CURTIS := "Construction_Male_01"  # Curtis Boone, water commissioner. Nobody appointed him.
const ADELE := "Female_Party_02"  # Mrs. Adele Baptiste. Has seen everything and will testify to none of it.

## The people of all groups, each once.
static func everybody() -> Array[String]:
	var out: Array[String] = []
	for g in GROUPS:
		for p in g.people:
			if not out.has(p.who):
				out.append(p.who)
	return out

## The time on the clock at a moment of play, 5.0 up to 29.0: the light says the same (day_night.gd).
static func clock(elapsed: float) -> float:
	var f := fposmod(elapsed, DayNight.CYCLE) / DayNight.CYCLE
	var marks := [[0.0, 7.0], [DayNight.DUSK, 19.0], [DayNight.NIGHT, 21.0], [DayNight.DAWN, 29.0], [1.0, 31.0]]
	for i in marks.size() - 1:
		if f <= marks[i + 1][0]:
			var h := remap(f, marks[i][0], marks[i + 1][0], marks[i][1], marks[i + 1][1])
			return h - 24.0 if h >= 29.0 else h
	return 7.0

## Whether someone with these hours is out at this time.
static func out_at(person: Dictionary, hour: float) -> bool:
	return (hour >= person.from and hour < person.to) or (hour + 24.0 >= person.from and hour + 24.0 < person.to)
