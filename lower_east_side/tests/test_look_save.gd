extends RefCounted
## The player's look in the save (#105): an old save has none and gets the default, a value that
## makes no sense falls back alone, and a whole look comes back as it was saved.

const GROUP := "look_save"
const Look := preload("res://scripts/look.gd")

const CHOSEN := {"base": "f", "height": 1.62, "skin": 7, "tone": "ffe0c8", "eyes": "green", "hair": "bob01",
	"hair_color": "8a3a1c", "brow": "06", "sliders": {"nose-long": 0.25, "body-heavy": 1.0},
	"wear": {"all": ["overalls", "2f5d62"], "shoe": ["sneakers", "e8e4da"], "hat": ["fedora", ""]}}

static func run(t: SceneTree) -> void:
	var gs: Node = load("res://scripts/game_state.gd").new()
	t._check(gs.look == Look.DEFAULT and gs.closet == {"top_jacket": [""], "bot_jeans": [""], "shoe_boots": [""]} and not gs.look_offered,
		"a fresh run has the default look, owns what it wears and still has its free visit")
	gs.load_save({"version": 3, "cash": 50})
	t._check(gs.cash == 50 and gs.look == Look.DEFAULT and gs.closet.size() == 3 and not gs.look_offered, "so does a save from before looks")
	# There and back, through the text of a real file.
	gs.look = CHOSEN.duplicate(true)
	gs.closet = {"top_tee": ["", "7a2f2b"], "all_overalls": ["2f5d62"], "shoe_sneakers": ["e8e4da"], "hat_fedora": [""]}
	gs.look_offered = true
	var closet: Dictionary = gs.closet.duplicate(true)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(gs.to_save()))
	gs.reset()
	t._check(gs.look == Look.DEFAULT and not gs.look_offered, "a new run starts with the default look")
	gs.load_save(saved)
	t._check(gs.look == CHOSEN and typeof(gs.look.skin) == TYPE_INT, "a look comes back as it was saved (%s)" % [gs.look])
	t._check(gs.closet == closet and gs.look_offered, "and so do the closet and the used free visit")
	# Nonsense in one place costs only that place.
	for raw in [null, 7, "x", [], {"wear": 3, "sliders": "a", "skin": "2", "height": null}]:
		gs.load_save({"look": raw, "closet": raw, "look_offered": "yes"})
		t._check(gs.look == Look.DEFAULT and gs.closet.size() == 3 and not gs.look_offered, "nonsense gives the default (%s)" % [raw])
	for c in [["base", "x"], ["skin", 0], ["skin", 10], ["skin", NAN], ["tone", "zzz"], ["tone", "#ffffff"], ["eyes", "../x"], ["hair", "wig"], ["hair_color", 3], ["brow", "99"], ["height", "tall"]]:
		var one := CHOSEN.duplicate(true)
		one[c[0]] = c[1]
		var want := CHOSEN.duplicate(true)
		want[c[0]] = Look.DEFAULT[c[0]]
		t._check(Look.clean(one) == want, "%s: %s is replaced alone" % c)
	var far := Look.clean({"height": 9.0, "sliders": {"nose-long": 4, "body-heavy": -1, "wings": 1, "jaw-wide": "x"}})
	t._check(far.height == 1.95 and far.sliders == {"nose-long": 1.0}, "numbers too far out are brought back, unknown sliders dropped (%s)" % [far])
	var odd := Look.clean({"wear": {"top": ["cape", ""], "bot": ["skirt", "nope"], "shoe": 3, "tail": ["x", ""]}})
	t._check(odd.wear == {"top": ["jacket", ""], "bot": ["skirt", ""], "shoe": ["boots", ""]}, "nobody goes without a top, pants or shoes (%s)" % [odd.wear])
	t._check(Look.clean({"hair": ""}).hair == "" and Look.clean({"wear": {"top": ["tee", ""], "all": ["denim", ""]}}).wear.keys() == ["all", "shoe"],
		"a shaved head is a look, and a whole outfit replaces top and pants")
	t._check(Look.clean_closet({"top_tee": ["", "", "bad", 3], "hair_bob01": [""], "bot_x": [""], "bot_skirt": []}, Look.DEFAULT)
		== {"top_tee": [""], "top_jacket": [""], "bot_jeans": [""], "shoe_boots": [""]}, "the closet keeps real clothes and colors")
	var names := Look.SLIDERS.duplicate()
	var body := Look._part(Look.DIR + "f/body.glb")
	t._check(names.size() == 27 and names.all(func(n): return body.find_blend_shape_by_name(n) >= 0), "every slider is on the body")
	body.free()
	gs.free()
	t._finished.append(GROUP)
