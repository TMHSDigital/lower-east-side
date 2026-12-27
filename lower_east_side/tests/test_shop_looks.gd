extends RefCounted
## Shop fronts with a look of their own (catalog/shop_looks.gd, world/shop_front.gd): each finds its shop,
## uses pictures that are in the sheet, and hangs clear of the door.

const GROUP := "shop_looks"
const Signs := preload("res://scripts/signs.gd")
const Looks := preload("res://scripts/catalog/shop_looks.gd")
const Sheet := preload("res://scripts/catalog/sign_sheet.gd")
const ShopFront := preload("res://scripts/world/shop_front.gd")
const Dressing := preload("res://scripts/world/dressing.gd")
const Houses := preload("res://scripts/world/houses.gd")
const Cars := preload("res://scripts/cars.gd")

static func run(t: SceneTree) -> void:
	_looks(t)
	_meshes(t)
	_vans(t)
	var b = t.les().builder
	var mine: Array = Signs.shop_fronts(b.roads, b.shop_edges).filter(func(f): return f.look.has("sign"))
	t._check(mine.size() == Looks.BLOCK.size(), "every look finds its shop on the map (%d of %d)" % [mine.size(), Looks.BLOCK.size()])
	t._check(mine.all(func(f): return not f.shut or f.look.up.is_empty()), "and none of them has a poster on its gate (%s)" % [mine.filter(func(f): return f.shut and not f.look.up.is_empty()).map(func(f): return f.look.name)])
	t._finished.append(GROUP)

static func _looks(t: SceneTree) -> void:
	var fronts := Looks.BLOCK.map(func(b): return {"xz": b.at + Vector2(0.004, -0.003), "n": Vector2.DOWN, "text": b.kind})
	fronts.append({"xz": Looks.BLOCK[0].at + Vector2(30, 0), "n": Vector2.DOWN, "text": Looks.BLOCK[0].kind})
	Looks.dress(fronts)
	t._check(fronts.slice(0, -1).all(func(f): return f.has("look") and f.look.kind == f.text) and not fronts[-1].has("look"),
		"a front gets the look made for its place, and the next one doesn't")
	var moved := [{"xz": Looks.BLOCK[0].at, "n": Vector2.DOWN, "text": "BARBER"}]
	Looks.dress(moved)
	t._check(not moved[0].has("look"), "a pawn shop's sign is never hung on a barber's")
	t._check(Looks.BLOCK.all(func(b): return Signs.KINDS.has(b.kind)), "every kind is one that has goods")
	var names := Looks.BLOCK.map(func(b): return b.name).filter(func(n): return n != "")
	var once := {}
	for n in names:
		once[n] = true
	t._check(once.size() == names.size() and names.size() >= 20, "no name is on the block twice (%d)" % names.size())
	t._check(Looks.BLOCK.any(func(b): return b.kind == "GROCERY" and b.sign == "" and b.up.size() >= 6),
		"the corner store has no sign and a window full of posters")
	var hows := {}
	for b in Looks.BLOCK:
		hows[b.how] = true
	t._check(hows.size() == 6, "the fronts are of every sort: %s" % [hows.keys()])
	t._check(Dressing.neon_at({"xz": Vector2.ZERO, "look": {"neon": -1}}) == -1 and Dressing.neon_at({"xz": Vector2.ZERO, "look": {"neon": 6}}) == 6,
		"the lit sign over a shop is the one it was given")

static func _meshes(t: SceneTree) -> void:
	var missing := []
	for b in Looks.BLOCK:
		for p in ([b.sign] if b.sign != "" else []) + b.up.map(func(u): return u[0]) + ([b.sign + "_edge"] if b.how == "awning" else []):
			if not Sheet.AT.has(p):
				missing.append(p)
	for h in Houses.DOORS:
		if not Sheet.AT.has(h):
			missing.append(h)
	t._check(missing.is_empty(), "every picture is in the sheet (%s)" % [missing])
	var sheet: Texture2D = load(ShopFront.PICTURES.picture)
	t._check(sheet != null and sheet.get_size() == Sheet.SIZE, "and the sheet is the one the list was made for")
	var bad := []
	var wide := 0.0
	for b in Looks.BLOCK:
		var mi := ShopFront.make({"xz": b.at, "n": Vector2.DOWN, "look": b})
		var box := mi.mesh.get_aabb()
		wide = maxf(wide, maxf(-box.position.x, box.end.x))
		if mi.mesh.get_surface_count() > 2 or box.position.y < 0.3 or box.end.y > 3.25 or box.position.z < 0.0 or box.end.z > 1.0:
			bad.append([b.name, box])
		mi.free()
	t._check(bad.is_empty(), "a front is two draw calls at most, over nobody's head and against its wall (%s)" % [bad])
	t._check(wide < 3.0, "and ends where the next one begins (%.2f m)" % wide)
	var parent := Node3D.new()
	t.root.add_child(parent)
	for d in [{"xz": Vector2.ZERO, "n": Vector2.DOWN, "text": "PAWN", "look": Looks.BLOCK[0]}, {"xz": Vector2(9, 0), "n": Vector2.DOWN, "text": "", "house": {"x": 1.6, "door": Houses.DOORS[0], "number": 186, "name": "THE ROSALIND"}, "look": {"neon": -1}}]:
		Signs.put_up(parent, d)
	t._check(parent.get_child_count() == 2 and parent.get_child(0).is_in_group("shop_board") and parent.get_child(0).visibility_range_end == ShopFront.RANGE,
		"each is put up as one thing that fades out far off")
	var out: Vector3 = parent.get_child(0).global_basis.z
	t._check(out.is_equal_approx(Vector3(0, 0, 1)), "and faces the street")
	parent.free()

static func _vans(t: SceneTree) -> void:
	for id in Cars.LETTERED:
		var many: int = Cars.COMPANIES[id].size() + 1
		var seen := {}
		for plate in many:
			var car: Node3D = Cars.make(id, Cars.PAINTS[0], plate)
			for mi in Cars._meshes(car):
				for i in mi.mesh.get_surface_count():
					if mi.mesh.surface_get_material(i).resource_name == "car_decal":
						var m: StandardMaterial3D = mi.get_surface_override_material(i)
						seen[[m.albedo_texture.resource_path, m.uv1_offset]] = plate
			car.free()
		t._check(seen.size() == many and many >= 3, "%s: %d companies, each with its own lettering (%d)" % [id, many, seen.size()])
