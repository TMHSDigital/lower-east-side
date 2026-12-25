extends RefCounted
## The barbers and thrift shops of a run (#110): what a new look costs, that money is taken once
## and never below nothing, that a run's shops change only hair, brows and clothes, when they are
## closed, and that the panel works with the keyboard alone and with a controller alone.

const GROUP := "shops"
const Look := preload("res://scripts/look.gd")
const Shops := preload("res://scripts/catalog/shops.gd")
const Choices := preload("res://scripts/creator/choices.gd")
const Creator := preload("res://scripts/creator/creator.gd")
const ShopDoor := preload("res://scripts/world/shop_door.gd")
const StreetRules := preload("res://scripts/street_rules.gd")

static func run(t: SceneTree) -> void:
	_prices(t)
	_money(t)
	_closed(t)
	var saved := {"cash": GameState.cash, "look": GameState.look, "closet": GameState.closet, "offered": GameState.look_offered}
	await _panel(t, {"right": KEY_D, "left": KEY_A, "down": KEY_S, "go": KEY_E, "back": KEY_ESCAPE, "buy": KEY_ENTER, "random": KEY_R}, "keyboard")
	var b := func(i: int) -> int: return -i - 1
	await _panel(t, {"right": b.call(JOY_BUTTON_DPAD_RIGHT), "left": b.call(JOY_BUTTON_DPAD_LEFT), "down": b.call(JOY_BUTTON_DPAD_DOWN), "go": b.call(JOY_BUTTON_A),
		"back": b.call(JOY_BUTTON_B), "buy": b.call(JOY_BUTTON_START), "random": b.call(JOY_BUTTON_Y)}, "controller")
	GameState.cash = saved.cash
	GameState.look = saved.look
	GameState.closet = saved.closet
	GameState.look_offered = saved.offered
	t._finished.append(GROUP)

static func _with(to: Dictionary) -> Dictionary:
	var out := Look.DEFAULT.duplicate(true)
	for key in to:
		if key == "wear":
			out.wear.merge(to.wear, true)
		else:
			out[key] = to[key]
	return out

static func _prices(t: SceneTree) -> void:
	var missing := []
	for slot in Choices.CLOTHES:
		for part in Choices.CLOTHES[slot]:
			if part != "" and Shops.CLOTHES.get("%s_%s" % [slot, part], 0) <= 0:
				missing.append(part)
	for hair in Choices.HAIR:
		if Shops.HAIR.get(hair, 0) <= 0:
			missing.append(hair)
	t._check(missing.is_empty(), "everything on the rails and at the barber has a price (%s)" % [missing])
	var mine := Look.clean_closet({"top_tee": ["7a2f2b"]}, Look.DEFAULT)
	t._check(Shops.bill(Look.DEFAULT, Look.DEFAULT, mine).is_empty(), "nothing new costs nothing")
	t._check(Shops.total(Shops.bill(Look.DEFAULT, _with({"wear": {"top": ["tee", "7a2f2b"]}}), mine)) == 0, "what is owned is free to wear")
	t._check(Shops.total(Shops.bill(Look.DEFAULT, _with({"wear": {"top": ["tee", "2f3d5d"]}}), mine)) == 4, "another color of it is a quarter, rounded up")
	t._check(Shops.total(Shops.bill(Look.DEFAULT, _with({"wear": {"top": ["suit", ""], "hat": ["fedora", ""]}}), mine)) == 170, "new things cost their full price")
	t._check(Shops.total(Shops.bill(Look.DEFAULT, _with({"hair": "long01", "hair_color": "8a3a1c", "brow": "06"}), mine)) == 65, "long hair, a color and brows are $65")
	t._check(Shops.total(Shops.bill(Look.DEFAULT, _with({"hair": ""}), mine)) == 10, "a shave is $10")
	var outfit := Choices.pick({"pick": "wear:all"}, Look.DEFAULT, 0, mine)
	var back := Choices.pick({"pick": "wear:top"}, outfit, 0, mine)
	t._check(back.wear.top == ["tee", "7a2f2b"] and Shops.total(Shops.bill(outfit, back, mine)) == 0, "out of overalls, one's own clothes come back (%s)" % [back.wear])

static func _money(t: SceneTree) -> void:
	var gs: Node = load("res://scripts/game_state.gd").new()
	var suit := _with({"wear": {"top": ["suit", ""]}})
	gs.cash = 139
	t._check(not gs.buy_look("thrift", suit) and gs.cash == 139 and gs.look == Look.DEFAULT and not gs.closet.has("top_suit"), "a dollar short buys nothing and costs nothing")
	gs.cash = 140
	t._check(gs.buy_look("thrift", suit) and gs.cash == 0 and gs.look == suit and gs.closet.has("top_suit") and gs.closet.has("top_jacket"), "exactly enough buys it, and the old jacket stays owned")
	t._check(gs.buy_look("thrift", Look.DEFAULT) and gs.cash == 0 and gs.look == Look.DEFAULT, "owned clothes go back on for nothing")
	gs.cash = 500
	var other := _with({"base": "f", "height": 1.6, "skin": 9, "tone": "a07c66", "eyes": "ice", "sliders": {"nose-long": 1.0}, "hair": "bob02", "brow": "09", "wear": {"top": ["tee", "2f3d5d"]}})
	gs.buy_look("barber", other)
	t._check(gs.look == _with({"hair": "bob02", "brow": "09"}) and gs.cash == 465, "a barber changes hair and brows only (%d, %s)" % [gs.cash, gs.look])
	gs.buy_look("thrift", other)
	t._check(gs.look == _with({"hair": "bob02", "brow": "09", "wear": {"top": ["tee", "2f3d5d"]}}) and gs.cash == 450, "a thrift shop clothes only")
	gs.take_free_look(other)
	t._check(gs.look == other and gs.cash == 450 and gs.look_offered and gs.closet.has("top_jacket"), "the free visit changes everything, costs nothing and is used up")
	gs.free()

static func _closed(t: SceneTree) -> void:
	var was := [GameState.heat, GameState.job]
	GameState.heat = 0.0
	GameState.job = {}
	var cop := Node3D.new()
	cop.position = Vector3(10, 0, 0)
	t._check(ShopDoor.refusal("", Vector3.ZERO, []) == "", "the door is open")
	t._check(ShopDoor.refusal("", Vector3.ZERO, [cop]) != "" and ShopDoor.refusal("", Vector3(-20, 0, 0), [cop]) == "", "not with a cop close by")
	t._check(ShopDoor.refusal("pager", Vector3.ZERO, []) != "", "not while carrying goods")
	GameState.job = {"id": "x", "left": 30.0}
	t._check(ShopDoor.refusal("", Vector3.ZERO, []) != "", "not during a job with a timer")
	GameState.job = {"id": "x", "left": -1.0, "package": true}
	t._check(ShopDoor.refusal("", Vector3.ZERO, []) != "", "nor with a job's package")
	GameState.job = {"id": "x", "left": -1.0}
	t._check(ShopDoor.refusal("", Vector3.ZERO, []) == "", "a job without one doesn't matter")
	GameState.heat = 60.0
	t._check(ShopDoor.refusal("", Vector3.ZERO, []) != "", "not while Wanted")
	GameState.heat = was[0]
	GameState.job = was[1]
	cop.free()

static func _tap(c: Node, code: int) -> void:
	for down in [true, false]:
		var e: InputEvent
		if code >= 0:
			e = InputEventKey.new()
			e.keycode = code
			e.physical_keycode = code
		else:
			e = InputEventJoypadButton.new()
			e.button_index = -code - 1
		e.pressed = down
		c._input(e)

static func _panel(t: SceneTree, keys: Dictionary, what: String) -> void:
	for kind in ["thrift", "barber"]:
		GameState.look = Look.DEFAULT.duplicate(true)
		GameState.closet = Look.clean_closet({}, GameState.look)
		GameState.cash = 60
		var stage := Node3D.new()
		t.root.add_child(stage)
		var c := Creator.new()
		c.look = GameState.look.duplicate(true)
		c.visit = "shop"
		stage.add_child(c)
		c._rng.seed = 5
		c.open_shop(stage, kind, {"xz": Vector2.ZERO, "n": Vector2.DOWN}, 0.0)
		var told := []
		c.start_chosen.connect(func(look): told.append(look))
		c.title_chosen.connect(func(): told.append("left"))
		var name := "%s, %s" % [what, kind]
		t._check(c.place == kind and (kind == "thrift" or c.tabs() == ["hair"]), "%s: straight in, and only what is for sale" % name)
		_tap(c, keys.back)
		t._check(told == ["left"], "%s: out again without a question" % name)
		told.clear()
		if kind == "thrift":  # from the field jacket: the suit, $140
			_tap(c, keys.right)
			_tap(c, keys.buy)
			t._check(told.is_empty() and not c.asking and c.note != "", "%s: too dear, and it says so" % name)
			for i in 6:
				_tap(c, keys.left)
		else:
			_tap(c, keys.right)
		var costs := Shops.total(c.bill())
		t._check(costs > 0 and costs <= 60, "%s: something for $%d" % [name, costs])
		_tap(c, keys.buy)
		t._check(told.is_empty() and c.asking and c.answer == 0, "%s: Buy asks first" % name)
		_tap(c, keys.back)
		t._check(told.is_empty() and not c.asking, "%s: back to looking" % name)
		_tap(c, keys.back)
		t._check(c.asking and c.answer == 2, "%s: leaving with something new on asks" % name)
		_tap(c, keys.go)
		t._check(told == ["left"] and GameState.cash == 60 and GameState.look == Look.DEFAULT, "%s: and leaves as we came" % name)
		told.clear()
		_tap(c, keys.buy)
		_tap(c, keys.go)
		t._check(told == [c.look] and GameState.buy_look(kind, told[0]) and GameState.cash == 60 - costs, "%s: bought" % name)
		var made := c.look.duplicate(true)
		for i in 10:
			_tap(c, keys.random)
		for key in ["base", "height", "skin", "tone", "eyes", "sliders"]:
			made[key] = c.look[key] == Look.DEFAULT[key]
		t._check(["base", "height", "skin", "tone", "eyes", "sliders"].all(func(k): return made[k]), "%s: Random leaves face, build and skin alone" % name)
		stage.free()
		await t.process_frame
