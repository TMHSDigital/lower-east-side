extends RefCounted
## The business catalog and ownership keyed by id (#76): catalog order and numbers, the
## waypoint's generic "next business" rule, and a save round trip, including old saves
## that stored display names.

const GROUP := "business_catalog"

static func run(t: SceneTree) -> void:
	var C = load("res://scripts/catalog/businesses.gd")
	var W = load("res://scripts/waypoint.gd")
	var gs: Node = t.root.get_node("GameState")
	var saved_owned: Dictionary = gs.owned.duplicate()
	t._check(C.ALL.map(func(b): return b.id) == ["bodega", "laundromat", "pizzeria"], "catalog order")
	t._check(C.by_id("laundromat").price == 1500 and C.by_id("pizzeria").cap == 2000, "today's numbers")
	t._check(C.by_id("nope").is_empty(), "unknown id")
	var biz := [{"id": "bodega", "owned": true, "price": 600, "register": 0},
		{"id": "laundromat", "owned": false, "price": 1500, "register": 0},
		{"id": "pizzeria", "owned": false, "price": 2500, "register": 0}]
	t._check(W.choose("", 1600, biz, false, false) == "laundromat", "next business once the previous is owned")
	t._check(W.choose("", 3000, [biz[0], {"id": "laundromat", "owned": false, "price": 1500, "register": 0}, biz[2]], false, false) == "laundromat", "never skips ahead")
	# A shop that earns more has to have more in its register before it is worth a walk.
	var full := {"id": "pizzeria", "owned": true, "price": 2500, "register": 499, "cap": 2000}
	t._check(W.choose("", 0, [full]) == "", "$499 of $2000 can wait")
	full.register = 500
	t._check(W.choose("", 0, [full]) == "pizzeria", "a quarter of the register is worth collecting")
	full = {"id": "bodega", "owned": true, "price": 600, "register": 100, "cap": 400}
	t._check(W.choose("", 0, [full]) == "bodega", "which is $100 at the bodega")
	t._check(W.choose("pager", 0, biz, true, true) == "fence", "goods first")
	# ownership by id survives a save round trip
	gs.owned = {"bodega": true}
	var d: Dictionary = gs.to_save()
	gs.reset()
	gs.load_save(d)
	t._check(gs.owned.has("bodega"), "owned is keyed by id")
	# saves from before the catalog stored display names
	gs.reset()
	gs.load_save({"owned": ["BODEGA", "LAUNDROMAT", "PIZZERIA"]})
	t._check(gs.owned.has("bodega") and gs.owned.has("laundromat") and gs.owned.has("pizzeria") and gs.owned.size() == 3, "old display-name saves map to ids")
	t._check(C.id_for_name("Tres Lunas Grocery") == "bodega" and C.id_for_name("somebody else") == "", "so does the name of today, and no other")
	gs.owned = saved_owned
	t._finished.append(GROUP)
