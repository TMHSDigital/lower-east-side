extends RefCounted
## The character creator (creator/): what its choices do to a look, that it works with the
## keyboard alone and with a controller alone, its steps back, and that the saved run is left
## alone until Start.

const GROUP := "creator"
const Look := preload("res://scripts/look.gd")
const Choices := preload("res://scripts/creator/choices.gd")
const Creator := preload("res://scripts/creator/creator.gd")
const Strings := preload("res://scripts/ui/strings.gd")
const SaveGame := preload("res://scripts/save_game.gd")
const Controls := preload("res://scripts/controls.gd")

static func run(t: SceneTree) -> void:
	var pad: bool = Controls.using_pad
	_choices(t)
	_random(t)
	_fronts(t)
	await _keys(t)
	await _controller(t)
	await _mirror(t)
	await _undo(t)
	_save_waits(t)
	Controls.using_pad = pad
	t._finished.append(GROUP)

## Every option of every row in every tab gives a look that a save would keep as it is.
static func _choices(t: SceneTree) -> void:
	var bad: Array[String] = []
	var tried := 0
	for places in Choices.FACE:
		for line in Choices.rows("barber", "face", Look.DEFAULT, places):
			if line.has("slide") and Strings.t("slide_" + line.slide[-1]) == "slide_" + line.slide[-1]:
				bad.append("no word for %s" % [line.slide])
	for shop in Choices.TABS:
		for tab in Choices.TABS[shop]:
			if Strings.t("make_" + tab) == "make_" + tab:
				bad.append("no word for " + tab)
			for start in [Look.DEFAULT, Look.clean({"base": "f", "wear": {"all": ["denim", ""], "shoe": ["black", ""]}})]:
				for line in Choices.rows(shop, tab, start):
					if not line.has("pick") or line.pick == "spot":
						continue
					for i in Choices.options(line, start).size():
						var look: Dictionary = Choices.pick(line, start, i)
						tried += 1
						if look != Look.clean(look) or Choices.chosen(line, look) != i:
							bad.append("%s %s %d" % [tab, line.pick, i])
						for part in Look.parts_of(look):
							if not Look.has_part(look.base, part) or (part.get_slice("_", 0) in look.wear and Strings.t("part_" + part) == "part_" + part):
								bad.append(part)
	t._check(tried > 100 and bad.is_empty(), "every choice gives a whole look with a name (%d tried; %s)" % [tried, ", ".join(bad)])
	var suit := Look.DEFAULT.duplicate(true)
	Choices.put_on(suit, "all", "overalls")
	t._check(suit.wear.keys() == ["shoe", "all"], "overalls take the place of a top and pants (%s)" % [suit.wear.keys()])
	Choices.put_on(suit, "top", "tee")
	t._check(suit.wear.top[0] == "tee" and suit.wear.bot[0] == "jeans" and not suit.wear.has("all"), "and a T-shirt takes them off again, with pants to go with it")
	var line := {"slide": ["nose-narrow", "nose-wide"]}
	var a := Choices.slide(line, Look.DEFAULT, -0.5)
	t._check(a.sliders.get("nose-narrow") == 0.5 and not a.sliders.has("nose-wide") and Choices.value(line, a) == -0.5, "one slider has two ends")
	var tall := Choices.slide({"slide": ["height"]}, Look.DEFAULT, 2.0)
	t._check(tall.height == Look.HIGH and Choices.slide({"slide": ["height"]}, tall, 0.0).height == Look.LOW, "the height goes from 1.55 to 1.95 m")
	var hat := Look.clean({"hair": "long01", "wear": {"hat": ["fedora", ""]}})
	t._check(hat.hair == "long01" and not "hair_long01" in Look.parts_of(hat) and "hat_fedora" in Look.parts_of(hat), "a hat hides long hair but doesn't cut it")

static func _random(t: SceneTree) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var bad := 0
	var seen := {}
	for i in 300:
		var look := Choices.random(Look.DEFAULT, "", rng)
		var face: int = look.sliders.keys().filter(func(s): return not s.begins_with("body-")).size()
		if look != Look.clean(JSON.parse_string(JSON.stringify(look))) or face > 5 or look.sliders.values().any(func(v): return v > 0.6):
			bad += 1
		seen[look.base + look.hair] = true
	t._check(bad == 0 and seen.size() == 22, "300 rolled people are whole, and none is extreme (%d bad, %d kinds)" % [bad, seen.size()])
	var odd := 0
	var colors := {}
	for i in 1500:
		var look := Choices.random(Look.DEFAULT, "", rng)
		var fair: bool = (int(look.skin) - 1) % 3 == 2
		colors[look.eyes] = true
		colors[look.hair_color] = true
		if not fair and not look.eyes in ["brown", "brownlight"] or look.hair_color in ["7a2f5a", "2f5d8a"]:
			odd += 1
	t._check(odd > 0 and odd < 150, "Random seldom gives somebody eyes or hair that don't go with the skin (%d of 1500)" % odd)
	t._check(Look.EYES.all(func(e): return colors.has(e)) and Choices.HAIR_COLORS.all(func(h): return colors.has(h)), "but every eye and hair color comes up now and then")
	var dressed := Choices.random(Look.DEFAULT, "thrift", rng)
	dressed.wear = Look.DEFAULT.wear.duplicate(true)
	t._check(dressed == Look.DEFAULT, "in the thrift shop only the clothes are rolled")

static func _fronts(t: SceneTree) -> void:
	var n := Vector2(-0.367, 0.930)
	var signs := [{"xz": Vector2(61.84, 211.0), "n": n, "text": "BARBER"}, {"xz": Vector2(300, 0), "n": n, "text": "PHARMACY"},
		{"xz": Vector2(67.42, 213.2), "n": n, "text": "PHARMACY"}, {"xz": Vector2(73.0, 215.41), "n": n, "text": "THRIFT"}]
	var found := Creator.find_fronts(signs)
	t._check(found.map(func(f): return f.xz) == [signs[0].xz, signs[2].xz, signs[3].xz], "the three shops side by side are found (%s)" % [found])
	signs.pop_back()
	found = Creator.find_fronts(signs)
	t._check(found[2].xz.distance_to(Vector2(73.0, 215.41)) < 0.3, "a missing sign's shop still has its place (%s)" % found[2].xz)
	t._check(Creator.find_fronts([]).size() == 3, "and a map without any still opens the creator")

static func _made(t: SceneTree) -> Creator:
	var stage := Node3D.new()
	t.root.add_child(stage)
	var c := Creator.new()
	stage.add_child(c)
	c._rng.seed = 3
	c.open(stage, Creator.find_fronts([]), 0.0)
	return c

static func _tap(c: Node, code: int, hold := false) -> void:
	for down in [true] if hold else [true, false]:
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

## Key codes are positive; -1 - button stands for a controller's button.
static func _drive(t: SceneTree, c: Creator, keys: Dictionary, what: String) -> void:
	var told := []
	c.start_chosen.connect(func(look): told.append(look))
	c.title_chosen.connect(func(): told.append("title"))
	_tap(c, keys.right)
	t._check(c.at == 2 and c.place == "", "%s: walks to the thrift shop" % what)
	_tap(c, keys.go)
	t._check(c.place == "thrift", "%s: goes in" % what)
	_tap(c, keys.right)
	t._check(c.look.wear.top[0] == "suit", "%s: tries on the next top (%s)" % [what, c.look.wear.top])
	_tap(c, keys.down)
	_tap(c, keys.right)
	t._check(c.look.wear.top[1] == Choices.COLORS[0], "%s: dyes it (%s)" % [what, c.look.wear.top])
	_tap(c, keys.down)
	_tap(c, keys.right)
	t._check(c.look.wear.bot[0] == "slacks", "%s: other pants" % what)
	_tap(c, keys.tab)
	_tap(c, keys.down)
	t._check(c.tab == 1 and c.row == 1, "%s: the next page" % what)
	for i in 3:
		_tap(c, keys.tab)
	_tap(c, keys.right)
	t._check(c.look.wear.has("all") and not c.look.wear.has("top"), "%s: a whole outfit (%s)" % [what, c.look.wear])
	_tap(c, keys.undo)
	t._check(c.look.wear.has("top"), "%s: and back" % what)
	var before := c.look.duplicate(true)
	_tap(c, keys.random)
	t._check(c.look != before, "%s: Random" % what)
	_tap(c, keys.back)
	t._check(c.place == "" and told.is_empty(), "%s: back on the street" % what)
	_tap(c, keys.back)
	t._check(c.asking, "%s: back again asks" % what)
	_tap(c, keys.back)
	t._check(not c.asking and told.is_empty(), "%s: and once more goes on" % what)
	_tap(c, keys.back)
	_tap(c, keys.right)
	_tap(c, keys.right)
	_tap(c, keys.go)
	t._check(told == ["title"], "%s: back to the title (%s)" % [what, told])
	told.clear()
	_tap(c, keys.start)
	t._check(told == [c.look], "%s: Start" % what)
	c.get_parent().free()
	await t.process_frame

static func _at_barber(t: SceneTree, keys: Dictionary, what: String) -> void:
	var c := _made(t)
	c.walk_to(0)
	await _pages(t, c, keys, what)

static func _keys(t: SceneTree) -> void:
	var keys := {"right": KEY_D, "left": KEY_A, "down": KEY_S, "go": KEY_E, "tab": KEY_E, "undo": KEY_Z, "random": KEY_R, "back": KEY_ESCAPE, "start": KEY_ENTER}
	await _drive(t, _made(t), keys, "keyboard")
	await _at_barber(t, keys, "keyboard")

static func _controller(t: SceneTree) -> void:
	var b := func(i: int) -> int: return -i - 1
	var keys := {"right": b.call(JOY_BUTTON_DPAD_RIGHT), "left": b.call(JOY_BUTTON_DPAD_LEFT), "down": b.call(JOY_BUTTON_DPAD_DOWN), "go": b.call(JOY_BUTTON_A),
		"tab": b.call(JOY_BUTTON_RIGHT_SHOULDER), "undo": b.call(JOY_BUTTON_X), "random": b.call(JOY_BUTTON_Y), "back": b.call(JOY_BUTTON_B),
		"start": b.call(JOY_BUTTON_START)}
	await _drive(t, _made(t), keys, "controller")
	await _at_barber(t, keys, "controller")

## Every page of the barber and the pharmacy, with the same few keys.
static func _pages(t: SceneTree, c: Creator, keys: Dictionary, what: String) -> void:
	_tap(c, keys.go)
	t._check(c.place == "barber", "%s: into the barber" % what)
	var spots := {}
	for i in c.spots().size():
		spots[c.spots()[c.spot]] = true
		_tap(c, keys.right)
	t._check(spots.size() == 7, "%s: every place of the face can be chosen (%s)" % [what, spots.keys()])
	_tap(c, keys.down)
	_tap(c, keys.right)
	t._check(c.look.sliders.size() > Look.DEFAULT.sliders.size() or c.look.sliders != Look.DEFAULT.sliders, "%s: and shaped (%s)" % [what, c.look.sliders])
	var stuck: Array[String] = []
	for go in ["build", "hair", "skin"]:
		if go == "skin":
			_tap(c, keys.back)
			_tap(c, keys.right)
			_tap(c, keys.go)
		else:
			_tap(c, keys.tab)
		if c.tabs()[c.tab] != go:
			stuck.append("no way to " + go)
		for r in c.rows().size():
			var before := c.look.duplicate(true)
			_tap(c, keys.right)
			if c.look == before:
				_tap(c, keys.left)
				_tap(c, keys.left)
			if c.row != r or c.look == before:
				stuck.append("%s %d" % [go, r])
			_tap(c, keys.down)
	t._check(stuck.is_empty() and c.place == "pharmacy", "%s: every row of the other pages can be changed (%s)" % [what, stuck])
	c.get_parent().free()
	await t.process_frame

## The mirror: the dots lie on the face and go with it, and pulling at it moves the sliders.
static func _mirror(t: SceneTree) -> void:
	for base in ["m", "f"]:
		var c := _made(t)
		c.change(Look.clean({"base": base, "sliders": {}}))
		c.enter(0)
		c._process(0.1)
		t._check(c.in_mirror() and c.spots().size() == 7, "%s: the barber has a mirror with the face's places" % base)
		var at := {}
		for n in Choices.DOTS[base]:
			at[n] = Look.point_of(c.figure, c.look, Choices.DOTS[base][n]) - c.figure.position
		t._check(at.brows.y > at.eyes.y and at.eyes.y > at.nose.y and at.nose.y > at.lips.y and at.lips.y > at.jaw.y and at.cheeks.y < at.eyes.y,
			"%s: from the brows down to the jaw (%s)" % [base, at])
		var before: Vector3 = at.nose
		c.choose_spot(c.spots().find("nose"))
		c.pull(Vector2(0.5, 0.5))
		t._check(c.look.sliders.get("nose-wide") == 0.5 and c.look.sliders.get("nose-long") == 0.5, "%s: pulling at the nose makes it wide and long (%s)" % [base, c.look.sliders])
		var after: Vector3 = Look.point_of(c.figure, c.look, Choices.DOTS[base].nose) - c.figure.position
		t._check(after.distance_to(before) > 0.0005 and after.distance_to(before) < 0.03, "%s: and its dot goes with it (%.4f m)" % [base, after.distance_to(before)])
		for i in 30:  # a slow pull still arrives
			c.pull(Vector2(-0.004, 0))
		t._check(absf(c.look.sliders.get("nose-wide", 0.0) - 0.38) < 0.011, "%s: small pulls add up (%s)" % [base, c.look.sliders.get("nose-wide")])
		c.choose_spot(c.spots().find("brows"))
		c.pull(Vector2(0.3, -0.3))
		t._check(c.look.sliders.get("brow-up") == 0.3, "%s: brows go up" % base)
		c.get_parent().free()
		await t.process_frame

static func _undo(t: SceneTree) -> void:
	var c := _made(t)
	c.last_time = Look.clean({"base": "f", "hair": "afro01"})
	c.undo()
	t._check(c.look.hair == "afro01" and c.look.base == "f", "the first step back is the look of last time")
	var first := c.look.duplicate(true)
	for i in 35:
		c.roll()
	for i in 35:
		c.undo()
	t._check(c.look == first, "35 steps can be taken back")
	c._push({"slide": ["body-strong"]}, 0.1)
	c._push({"slide": ["body-strong"]}, 0.1)
	c.undo()
	t._check(c.look == first, "one pull on a slider is one step")
	# Holding a direction goes on by itself, and letting go stops it.
	c.enter(2)
	_tap(c, KEY_DOWN, true)
	c._process(0.4)
	c._process(0.2)
	t._check(c.row == 3, "a held key goes on (row %d)" % c.row)
	c._hold("key%d" % KEY_DOWN, Vector2i.ZERO)
	c.row = 0
	c._process(0.5)
	t._check(c.row == 0, "until it is let go")
	_tap(c, KEY_DOWN, true)
	c.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	c.row = 0
	c._process(0.5)
	t._check(c.row == 0, "or another window has the keys")
	var seen := [0]
	var after := Node.new()  # comes after it for the keys, as the pause menu does
	var script := GDScript.new()
	script.source_code = "extends Node\nvar seen: Array\nfunc _input(e):\n\tif e is InputEventKey and e.pressed: seen[0] = e.keycode\n"
	script.reload()
	after.set_script(script)
	after.seen = seen
	t.root.add_child(after)
	t.root.move_child(after, 0)
	for code in [KEY_DOWN, KEY_F11]:
		var e := InputEventKey.new()
		e.keycode = code
		e.pressed = true
		t.root.push_input(e)
	t._check(seen[0] == KEY_F11, "F11 passes the creator on its way to the settings, other keys don't")
	after.free()
	t._check(c.figure.get_parent() == c.get_parent() and c.camera.is_inside_tree(), "the person stands on the block")
	c.get_parent().free()
	await t.process_frame

## New runs from the title and from the pause menu leave the save as it is; Start keeps it as
## the backup, or changes nothing if it can't.
static func _save_waits(t: SceneTree) -> void:
	var real_path: String = SaveGame.path
	var real_copy: Callable = SaveGame.copy_fn
	SaveGame.path = "user://_test_creator/save.json"
	DirAccess.make_dir_recursive_absolute(SaveGame.path.get_base_dir())
	SaveGame.erase()
	var gs: Node = load("res://scripts/game_state.gd").new()
	gs.look = Look.clean({"base": "f"})
	gs.cash = 777
	SaveGame.write(gs.to_save())
	var bytes := FileAccess.get_file_as_bytes(SaveGame.path)
	gs.new_run(false)
	t._check(gs.start_mode == &"create" and gs.cash == 0 and gs.last_look.base == "f" and gs.look == Look.DEFAULT, "a new run opens the creator and remembers the last look")
	t._check(FileAccess.get_file_as_bytes(SaveGame.path) == bytes, "the saved run is untouched, so quitting there comes back to it")
	SaveGame.copy_fn = func(_a: String, _b: String) -> int: return ERR_CANT_OPEN
	var chosen := Look.clean({"hair": "bob02"})
	t._check(not gs.begin_run(chosen) and gs.look == Look.DEFAULT and FileAccess.get_file_as_bytes(SaveGame.path) == bytes, "Start without a backup changes nothing")
	SaveGame.copy_fn = real_copy
	t._check(gs.begin_run(chosen) and gs.look == chosen and gs.look_offered and gs.closet.has("top_jacket"), "Start takes the look and its clothes")
	t._check(not SaveGame.exists() and FileAccess.get_file_as_bytes(SaveGame.backup_path()) == bytes, "and only then is the old run the backup")
	DirAccess.remove_absolute(SaveGame.backup_path())
	gs.free()
	SaveGame.path = real_path
