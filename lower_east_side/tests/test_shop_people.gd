extends RefCounted
## The people behind the shop windows (shaders/shop_people.gdshaderinc): their pictures, who works
## where, and that the shaders the shops are drawn by go together. How they look: play.

const GROUP := "shop_people"
const Signs := preload("res://scripts/signs.gd")
const DIR := "res://shaders/"

static func run(t: SceneTree) -> void:
	_pictures(t)
	_clerks(t)
	_names(t)
	t._finished.append(GROUP)

static func _pictures(t: SceneTree) -> void:
	var sheet: Image = load("res://assets/tex/shop_people.webp").get_image()
	var deep: Image = load("res://assets/tex/shop_people_deep.webp").get_image()
	if sheet.is_compressed():
		sheet.decompress()
	t._check(sheet.get_size() == Vector2i(4096, 4096) and deep.get_size() == Vector2i(2048, 2048), "the pictures fit what the shader takes them for")
	var bad := []
	for n in 19 * 7:
		var cell := Vector2i(n % 18 * 224, n / 18 * 512)
		var feet := 0
		var inside := 0
		for x in range(4, 224, 4):
			for y in range(480, 512, 4):
				feet += int(sheet.get_pixelv(cell + Vector2i(x, y)).a > 0.5)
			for y in range(150, 480, 16):
				inside += int(sheet.get_pixelv(cell + Vector2i(x, y)).a > 0.5)
		if feet < 5 or inside < 100:
			bad.append(n)
	t._check(bad.is_empty(), "each of the 19 is there from all seven sides, down to the floor (not %s)" % [bad])

## Works out clerk_of() as the shader does, from its own text.
static func _clerks(t: SceneTree) -> void:
	var code := FileAccess.get_file_as_string(DIR + "shop_people.gdshaderinc")
	var both := []
	for name in ["even", "other"]:
		var from := code.find("int %s = " % name)
		both.append(code.substr(from, code.find(";", from) - from).get_slice(" = ", 1).replace("\n", " ").replace("\t", " "))
	var same := []
	for kind in Signs.KINDS.values():
		var who := []
		for text: String in both:
			who.append(-1)
			for part in text.split(" : "):
				var is_so := part.get_slice(" ? ", 0).replace("(", "").replace(")", "")
				if not part.contains("?") or Array(is_so.split(" || ")).any(func(c): return _fits(c, kind)):
					who[-1] = int(part.get_slice(" ? ", 1) if part.contains("?") else part)
					break
		if who[0] == who[1] or who.any(func(w): return w < 0 or w > 8):
			same.append([kind, who])
	t._check(same.is_empty(), "next to each other, two shops of one kind have different people behind the counter (%s)" % [same])

static func _fits(says: String, kind: int) -> bool:
	for c in says.split(" && "):
		var w := c.strip_edges().split(" ")
		if not (kind == int(w[2]) if w[1] == "==" else kind >= int(w[2]) if w[1] == ">=" else kind <= int(w[2])):
			return false
	return true

## A door shows a shop by the same code as the walls do. A name there that the door's shader has a
## uniform by is an error only it has, and then the door is plain white; a run without a window
## compiles no shader and says nothing.
static func _names(t: SceneTree) -> void:
	var taken := []
	for file in ["thing.gdshaderinc", "facade.gdshader", "glow.gdshaderinc", "lamp.gdshaderinc"]:
		for m in RegEx.create_from_string("(?m)^(?:instance )?(?:uniform|varying|const)\\s+\\w+\\s+(\\w+)").search_all(FileAccess.get_file_as_string(DIR + file)):
			taken.append(m.get_string(1))
	t._check(taken.has("sheet") and taken.has("tint"), "the names a door's shader takes are found (%d)" % taken.size())
	var clash := []
	for m in RegEx.create_from_string("\\b(?:float|int|bool|vec2|vec3|vec4)\\s+(\\w+)\\s*[=;,)]").search_all(FileAccess.get_file_as_string(DIR + "shop.gdshaderinc")):
		if taken.has(m.get_string(1)):
			clash.append(m.get_string(1))
	t._check(clash.is_empty(), "and the shops' code uses none of them for its own (%s)" % [clash])
