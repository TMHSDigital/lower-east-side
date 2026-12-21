extends RefCounted
## The contacts, as data: named characters standing on the map who hand out jobs
## (jobs.gd). Each stands at its own place in places.gd and only shows up once the
## player's rep level (rep.gd) reaches `rep`: below it the contact isn't there at all.
##   id     the contact's id; jobs name it in `contact`, GameState.contacts_met keeps it
##   name   what the prompts and toasts call them
##   title  the floating title over them
##   place  the places.gd id they stand at
##   rep    the rep level they appear at
##   lines  "greet" the first words when you talk, "busy" while you are on a job,
##          "done" when they have nothing (left) for you
##   look   colours for Art.person() (Azul shirt, Blanco trousers, Negro shoes)
##   sells  weapons.gd ids they sell, in the order they're offered (jobs/arms.gd)
##   ammo   a gun id they sell rounds for, or ""

const ALL: Array[Dictionary] = [
	{"id": "lenny", "name": "Lenny Two-Carts", "title": "LENNY\npackage runs", "place": "courier", "rep": 0,
		"lines": {"greet": "You got legs? I got boxes that need to be somewhere else.",
			"busy": "You're already carrying for somebody. Finish that first.",
			"done": "Nothing going out right now."},
		"look": {"Azul": Color(0.45, 0.32, 0.15), "Blanco": Color(0.2, 0.2, 0.22), "Negro": Color(0.08, 0.08, 0.08)},
		"sells": ["knuckles", "bat"], "ammo": ""},
	{"id": "dot", "name": "Dot Varga", "title": "DOT\njobs", "place": "dot", "rep": 2,
		"lines": {"greet": "So you're the one they keep talking about. Sit, don't touch the shoes.",
			"busy": "Come back when your hands are free.",
			"done": "Nothing for you today. Ask me again when the street's moved."},
		"look": {"Azul": Color(0.5, 0.12, 0.18), "Blanco": Color(0.15, 0.15, 0.17), "Negro": Color(0.3, 0.2, 0.12)},
		"sells": ["handgun"], "ammo": "handgun"},
]

## The entry for a contact id, or {} if there is none.
static func by_id(id: String) -> Dictionary:
	for c in ALL:
		if c.id == id:
			return c
	return {}

## The contact standing at a places.gd id, or {} if none stands there.
static func at_place(place: String) -> Dictionary:
	for c in ALL:
		if c.place == place:
			return c
	return {}
