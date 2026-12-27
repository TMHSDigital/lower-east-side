extends RefCounted
## Every shop front in the city gets a name and a look from rules (catalog/shop_rules.gd) and the house
## doors theirs (world/houses.gd): spread out, the same in every game, and nothing on a closed gate.

const GROUP := "shop_rules"
const Signs := preload("res://scripts/signs.gd")
const Rules := preload("res://scripts/catalog/shop_rules.gd")
const Names := preload("res://scripts/catalog/shop_names.gd")
const Looks := preload("res://scripts/catalog/shop_looks.gd")
const Lines := preload("res://scripts/catalog/line_sheet.gd")
const Sheet := preload("res://scripts/catalog/sign_sheet.gd")
const ShopFront := preload("res://scripts/world/shop_front.gd")
const Houses := preload("res://scripts/world/houses.gd")
const Dressing := preload("res://scripts/world/dressing.gd")
const Doors := preload("res://scripts/world/doors.gd")
const Graffiti := preload("res://scripts/graffiti.gd")

static func run(t: SceneTree) -> void:
	var b = t.les().builder
	var bare := []
	var fronts: Array = Signs.shop_fronts(b.roads, b.shop_edges, [], b.in_building, [], bare)
	_names(t, fronts, b)
	_spread(t, fronts)
	_hang(t, fronts)
	_neon(t, fronts)
	_lines(t, fronts)
	_gates(t, b, fronts, bare)
	_houses(t, b, bare)
	_tags(t)
	t._finished.append(GROUP)

static func _names(t: SceneTree, fronts: Array, b) -> void:
	t._check(fronts.size() > 2500 and fronts.all(func(f): return f.has("look")), "every shop front in the city has a look (%d)" % fronts.size())
	var made := fronts.filter(func(f): return not f.look.has("sign"))
	var pieces := made.filter(func(f): return f.has("part"))
	var whole := made.size() - pieces.size()
	t._check(made.filter(func(f): return f.look.name != "" and not f.has("part")).size() > whole * 0.85, "most of them a name")
	t._check(pieces.size() > 400 and pieces.filter(func(f): return f.look.name != "").size() > pieces.size() * 0.4, "also where two buildings share a front (%d of %d)" % [pieces.filter(func(f): return f.look.name != "").size(), pieces.size()])
	var wrong := made.filter(func(f): return f.look.name != "" and not Names.TRADES[Rules.trade_of(f.text)].names.any(func(n): return n[0] == f.look.name))
	t._check(wrong.is_empty(), "each name is one of its trade (%s)" % [wrong.slice(0, 3).map(func(f): return [f.text, f.look.name])])
	var again: Array = Signs.shop_fronts(b.roads, b.shop_edges, [], b.in_building)
	var other := 0
	for i in fronts.size():
		other += int(str(again[i].look) != str(fronts[i].look) or again[i].text != fronts[i].text or again[i].shut != fronts[i].shut)
	t._check(again.size() == fronts.size() and other == 0, "the same ones in every game (%d differ)" % other)
	var hows := {}
	for f in made:
		hows[f.look.how] = hows.get(f.look.how, 0) + 1
	t._check(["board", "lit", "awning", "paint", "cloth", ""].all(func(h): return hows.get(h, 0) >= 20), "signs, lit boxes, awnings, paint, banners and shops with none (%s)" % [hows])

## Pairs of fronts closer than `r`.
static func _pairs(all: Array, r: float) -> Array:
	var cells := {}
	for f in all:
		cells.get_or_add(Vector2i((f.xz / r).floor()), []).append(f)
	var out := []
	for c in cells:
		for x in range(-1, 2):
			for y in range(-1, 2):
				for g in cells.get(c + Vector2i(x, y), []):
					for f in cells[c]:
						if f.xz.x < g.xz.x and f.xz.distance_to(g.xz) < r:
							out.append([f, g])
	return out

static func _spread(t: SceneTree, fronts: Array) -> void:
	# Walls lie on each other here and there: the same front twice is one.
	var twice := _pairs(fronts, Rules.SAME_NAME - 0.1).filter(func(p): return p[0].look.name != "" and p[0].look.name == p[1].look.name and p[0].xz.distance_to(p[1].xz) > 1.0)
	t._check(twice.is_empty(), "no name is there twice within %d m (%s)" % [Rules.SAME_NAME, twice.slice(0, 3).map(func(p): return p[0].look.name)])
	var close := _pairs(fronts, Rules.APART - 0.1).filter(func(p): return Rules.trade_of(p[0].text) == Rules.trade_of(p[1].text) and p[0].xz.distance_to(p[1].xz) > 1.0 and not (p[0].look.has("sign") and p[1].look.has("sign")))
	t._check(close.is_empty(), "two shops of a trade are %d m apart, but on the block made by hand (%s)" % [Rules.APART, close.slice(0, 3).map(func(p): return [p[0].text, p[0].xz, p[1].xz])])

static func _hang(t: SceneTree, fronts: Array) -> void:
	var on_gate := []
	var over_door := []
	var none := []
	var off := []
	var doors := 0
	for f in fronts:
		if f.look.has("sign"):
			continue
		var g: Dictionary = f.duplicate(true)
		g.door = [[-1.9, Doors.SINGLE], [0.0, Doors.DOUBLE], [1.4, Doors.SINGLE]][doors % 3]
		doors += 1
		if g.has("part"):
			g.door[0] = clampf(g.door[0], g.part.x + g.door[1], g.part.y - g.door[1])
		Rules.hang(g)
		if g.shut and not g.look.up.is_empty():
			on_gate.append(f.xz)
		if not g.shut and g.look.up.is_empty() and g.look.how == "":
			none.append([f.text, f.xz])
		for u in g.look.up:
			var half: float = Sheet.AT[u[0]][4] * 0.5
			if absf(u[1] - g.door[0]) < half + g.door[1]:
				over_door.append([u[0], g.door])
			if g.has("part") and (u[1] - half < g.part.x or u[1] + half > g.part.y) or u[1] - half < Rules.PANE.x - 0.01 or u[1] + half > Rules.PANE.y + 0.01 or u[2] + Sheet.AT[u[0]][5] * 0.5 > Rules.TOP:
				off.append([u[0], u[1], u[2]])
	t._check(on_gate.is_empty(), "no poster is on a gate or behind one (%s)" % [on_gate.slice(0, 3)])
	t._check(over_door.is_empty(), "none over a door (%s)" % [over_door.slice(0, 3)])
	t._check(off.is_empty(), "none beside the glass (%s)" % [off.slice(0, 3)])
	t._check(none.is_empty(), "an open shop without a sign has something in its window (%s)" % [none.slice(0, 3)])

static func _neon(t: SceneTree, fronts: Array) -> void:
	var wrong := fronts.filter(func(f): return not f.look.has("sign") and f.look.neon >= 0 and Rules.NEON.get(Rules.trade_of(f.text), [-1])[0] != f.look.neon)
	t._check(wrong.is_empty(), "a lit word says what the shop under it is (%s)" % [wrong.slice(0, 3).map(func(f): return [f.text, f.look.neon])])
	t._check(Rules.NEON.values().all(func(n): return n[0] >= 0 and n[0] < Dressing.NEON.size()), "and every one is a word there is")
	t._check(fronts.any(func(f): return f.look.neon == 0) and fronts.all(func(f): return f.look.neon != 0 or f.text == "BAR"), "BAR only hangs over bars")

static func _lines(t: SceneTree, fronts: Array) -> void:
	var sheet: Texture2D = load(ShopFront.PICTURES.lines)
	t._check(sheet != null and Vector2i(sheet.get_size()) == Vector2i(Lines.SIZE), "the lettering is the one its list was made for")
	var missing := {}
	for trade in Names.TRADES:
		for n in Names.TRADES[trade].names:
			for key in ["big " + n[1], "sub " + n[2]]:
				if not Lines.AT.has(key):
					missing[key] = true
	for w in Houses.NAMES + Houses.FIXED.map(func(h): return h[1]).filter(func(n): return n != ""):
		if not Lines.AT.has("house " + w):
			missing["house " + w] = true
	t._check(missing.is_empty(), "every name, small line and house is in it (%s)" % [missing.keys().slice(0, 5)])
	var bad := []
	var seen := {}
	for f in fronts:
		var key := "%s %s %s" % [f.look.how, f.shut, f.look.name]
		if seen.has(key):
			continue
		seen[key] = true
		var g: Dictionary = f.duplicate(true)
		g.door = [-1.9, Doors.SINGLE]
		Rules.hang(g)
		var mi := ShopFront.make(g)
		var box := mi.mesh.get_aabb()
		if mi.mesh.get_surface_count() > 2 or box.size != Vector3.ZERO and (box.position.y < 0.3 or box.end.y > 3.3 or box.position.z < 0.0 or box.end.z > 1.0 or box.position.x < -3.0 or box.end.x > 3.0):
			bad.append([key, box])
		mi.free()
	t._check(bad.is_empty() and seen.size() > 300, "each sort of front stays within its own 6 m, over nobody's head (%d, %s)" % [seen.size(), bad.slice(0, 3)])

static func _gates(t: SceneTree, b, fronts: Array, bare: Array) -> void:
	var code := FileAccess.get_file_as_string("res://shaders/facade.gdshader")
	t._check(code.contains("%.2f" % Signs.GATES) and code.contains("SHUT = %d" % Signs.SHUT), "the wall and the posters go by the same gates")
	var whole := fronts.filter(func(f): return not f.has("part"))  # of the shared ones only those that are open are among them
	t._check(absf(whole.filter(func(f): return f.shut).size() / float(whole.size()) - (1.0 - Signs.GATES)) < 0.04, "about half of them are down")
	var mat := ShaderMaterial.new()
	Signs.stock(mat, fronts, b.shop_edges, [], bare)
	var img: Image = mat.get_shader_parameter("shop_kinds").get_image()
	var from: Vector2 = mat.get_shader_parameter("kinds_from")
	var told := func(p: Vector2) -> int: return img.get_pixelv(Vector2i(((p - from) / Signs.KIND_CELL).floor())).r8
	var odd := bare.filter(func(f): return told.call(f.xz) & Signs.SHUT == 0)
	t._check(odd.size() <= bare.size() * 0.02, "a store without a shop has its gate down (%d of %d haven't)" % [odd.size(), bare.size()])
	# A name painted on a gate and a big piece of graffiti on the same one can't be read, either of them.
	t._check(code.contains("EMPTY = %d" % Signs.EMPTY) and code.contains("bool named = down && empty;") and code.contains("if (r < 0.55 && !named) {") and Signs.NAMED < Signs.OPEN, "the wall keeps big pieces off the gates that are named")
	var named := func(p: Vector2) -> bool: return told.call(p) < Signs.OPEN and told.call(p) & Signs.NAMED == Signs.NAMED
	var painted := fronts.filter(func(f): return f.shut and f.look.how == "paint")
	var plain := bare + fronts.filter(func(f): return f.shut and f.look.how != "paint")
	var both := painted.filter(func(f): return not named.call(f.xz))
	t._check(painted.size() > 50 and both.is_empty(), "every gate in the city with a name painted on it is one of them (%d, but not %s)" % [painted.size(), both.map(func(f): return [f.look.name, f.xz])])
	var kept := plain.filter(func(f): return named.call(f.xz) and not painted.any(func(p): return p.xz.distance_to(f.xz) < 3.0))
	t._check(plain.size() > 1000 and kept.is_empty(), "and none of the other %d gates (%s)" % [plain.size(), kept.map(func(f): return f.xz)])
	# The doors: each open shop has its own, and none with its name on the glass turns out to be shut.
	var with := {}
	var beside := {}
	for d in Doors.lay(b.front_walls, b, fronts, [], [], []):
		if d.has("shop"):
			if not d.none:
				with[d.shop.xz] = true
			elif d.has("gate"):
				beside[d.shop.xz] = true
	var without := fronts.filter(func(f): return not f.shut and not with.has(f.xz) and not beside.has(f.xz))
	t._check(without.is_empty(), "every open shop has a door (%s)" % [without.map(func(f): return [f.look.name, f.xz])])
	var late := fronts.filter(func(f): return not f.shut and f.look.how == "paint" and not with.has(f.xz))
	t._check(late.is_empty(), "no painted window ends up behind a gate (%s)" % [late.map(func(f): return [f.look.name, f.xz])])

static func _houses(t: SceneTree, b, bare: Array) -> void:
	var all: Array = Houses.lay(bare, b.street_samples, [])
	t._check(all.size() > 200, "there are house doors all over the city (%d)" % all.size())
	t._check(Houses.FIXED.all(func(f): return all.any(func(h): return h.xz.distance_to(f[0]) < 1.0 and h.house.name == f[1])), "the ones on the block made by hand are there")
	var streets := {}
	for h in all:
		streets.get_or_add(h.street, []).append(h)
	var wrong := []
	for s in streets:
		var row: Array = streets[s]
		row.sort_custom(func(x, y): return x.house.number < y.house.number)
		var ends: Vector2 = row[-1].xz - row[0].xz
		for i in row.size():
			for j in range(i + 1, row.size()):
				# Even and odd stand across from each other, on Delancey 65 m apart and so a little askew.
				var back := 1.0 if (row[i].house.number - row[j].house.number) % 2 == 0 else -30.0
				if row[i].house.number == row[j].house.number or ends.length() > 60.0 and (row[j].xz - row[i].xz).dot(ends.normalized()) < minf(back, 0.0):
					wrong.append([s, row[i].house.number, row[j].house.number])
	t._check(wrong.is_empty(), "their numbers rise along every street (%s)" % [wrong.slice(0, 4)])
	t._check(all.all(func(h): return Houses.DOORS.has(h.house.door) and (h.house.name == "" or Lines.AT.has("house " + h.house.name))), "each has a door, and a name one can read if any")
	t._check(all.all(func(h): return h.look.neon == Houses.LIT.get(h.house.name, -1)), "ROOMS and HOTEL hang over the houses that are that")

static func _tags(t: SceneTree) -> void:
	t._check(Graffiti.CREW == "KRUMB" and Array(Graffiti.CREW.split("")).all(func(c): return Graffiti.GLYPHS.has(c)), "the crew's name can be sprayed")
	var bad := []
	for style in Graffiti.STYLES.size():
		for variant in 8:
			var l: Dictionary = Graffiti.layout(style, variant)
			var lo := INF
			var hi := -INF
			for i in l.segs.size():
				lo = minf(lo, minf(l.segs[i].x, l.segs[i].z) - l.radii[i])
				hi = maxf(hi, maxf(l.segs[i].x, l.segs[i].z) + l.radii[i])
			if l.segs.size() > Graffiti.MAX_SEGS or lo < -Graffiti.GATE_W * 0.5 or hi > Graffiti.GATE_W * 0.5:
				bad.append([style, l.segs.size(), lo, hi])
	t._check(bad.is_empty(), "all of it, and on the gate (%s)" % [bad.slice(0, 3)])
