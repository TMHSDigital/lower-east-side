extends RefCounted
## The shops' doors (scripts/world/doors.gd): one in every front along a street, in the window of its
## own building, under the sign where the game sends the player in, clear of what stands on the
## sidewalk, and where the walls' shader looks for it.

const GROUP := "doors"
const Doors := preload("res://scripts/world/doors.gd")
const Signs := preload("res://scripts/signs.gd")
const Dressing := preload("res://scripts/world/dressing.gd")
const StreetLights := preload("res://scripts/street_lights.gd")
const START := Vector2(-213, -152)

static func run(t: SceneTree) -> void:
	_one_wall(t)
	_city(t)
	t._finished.append(GROUP)

class Curbs:
	func to_curb(_p: Vector2) -> float:
		return -4.0

class Flat:
	var ground := Curbs.new()
	func in_building(_p: Vector2) -> bool:
		return false

static func _one_wall(t: SceneTree) -> void:
	# A wall 18 m long that faces +y: along it the fronts run the other way than x.
	var wall := [Vector2(-18, 0), Vector2(0, 0), Vector2(0, 1)]
	var free: Array = Doors.lay([wall], Flat.new(), [], [], [], [])
	t._check(free.size() == 3 and free.all(func(d): return not d.none), "three fronts, three doors")
	var first: Vector2 = free[0].p
	var moved: Array = Doors.lay([wall], Flat.new(), [], [], [], [[first + Vector2(0, 3.5), 0.3, 1.0]])
	t._check(absf(moved[0].p.x - first.x) >= Doors.SINGLE + 0.3 and moved[1].p == free[1].p and moved[2].p == free[2].p, "a door gets out from behind a lamp, and only that one")
	var aside: Array = Doors.lay([wall], Flat.new(), [], [], [], [[first + Vector2(1.6, 3.5), 0.3, 1.0]])
	t._check(absf(aside[0].p.x - first.x - 1.6) > 2.4 or aside[0].p.x < first.x, "and farther from one that stands to the side")
	var lamps := [{"p": Vector2(-10, 3.5)}, {"p": Vector2(-3, 3.5)}, {"p": Vector2(-3, 30)}]
	var went: int = Doors.between(lamps, [wall], func(p: Vector2) -> bool: return p.x > -13.0)
	t._check(went == 2 and lamps[0].p.is_equal_approx(Vector2(-12, 3.5)) and is_zero_approx(fposmod(lamps[1].p.x + 0.001, 6.0) - 0.001) and lamps[2].p == Vector2(-3, 30), "a lamp goes to the pillar between two shops (%s)" % [lamps])
	var stoop: Array = Doors.lay([wall], Flat.new(), [], [], [], [[Vector2(-9, 0.5), 4.0, Doors.NEVER]])
	t._check(stoop.filter(func(d): return d.none).size() == 1, "none behind a stoop that takes up the front")
	var front := Vector2(-9, 0)
	var under: Array = Doors.lay([wall], Flat.new(), [{"xz": front + Vector2(0, 0.05), "n": Vector2(0, 1), "text": "GROCERY"}], [], [front], [])
	var it: Dictionary = under.filter(func(d): return d.p.distance_to(front) < 1.0)[0]
	t._check(it.half == Doors.DOUBLE and absf(it.p.x - front.x) < 0.3, "a grocery has two leaves, and a shop the player can enter has them under its sign")
	var own: Array = Doors.lay([wall], Flat.new(), [], [[front, 17]], [], [])
	t._check(own.filter(func(d): return d.none).size() == 1, "a place with a real door gets no second one")
	# Two houses on one front: the walls as they lie, -y is the street.
	var shared: Array = Doors.lay([[Vector2(-6, 0), Vector2(-3.4, 0), Vector2(0, -1)], [Vector2(-3.4, 0), Vector2(0, 0), Vector2(0, -1)]], Flat.new(), [], [], [], [])
	t._check(shared.filter(func(d): return not d.none).size() == 1 and shared.filter(func(d): return d.has("gate")).size() == 1 and shared.all(func(d): return d.has("gate") == (d.key.x < -3.4)), "two houses that share a front have one door between them, in the longer part")
	t._check(Doors.lay([[Vector2.ZERO, Vector2(1.6, 0), Vector2(0, -1)]], Flat.new(), [], [], [], []).all(func(d): return d.none), "a bit of wall has no room for one")
	var code := FileAccess.get_file_as_string("res://shaders/facade.gdshader")
	t._check(code.contains("SINGLE = %.2f;" % Doors.SINGLE) and code.contains("DOUBLE = %.2f;" % Doors.DOUBLE) and code.contains("(told.r - 1.0) * %.1f" % Doors.STEP) \
		and code.contains("told.r > %.1f && told.r < %.1f" % [Doors.GATE - 0.5, Doors.NONE - 0.5]) and code.contains("TAU * %.1f" % Doors.WAYS), "the shader reads the map as it is written")

static func _city(t: SceneTree) -> void:
	var b = t.les().builder
	var fronts: Array = Signs.shop_fronts(b.roads, b.shop_edges)
	var blocks := []
	for s in b.street_samples:  # a lamp to every sample, on either side, where they stand
		for side in [-1.0, 1.0]:
			blocks.append([s.p + s.dir.orthogonal() * side * (s.w * 0.5 + 0.5), 0.3, 1.0])
	var t0 := Time.get_ticks_msec()
	var doors: Array = Doors.lay(b.front_walls, b, fronts, [], [], blocks)
	var t1 := Time.get_ticks_msec()
	var mat := ShaderMaterial.new()
	Doors.chart(mat, doors)
	print("DOORS_TEST lay %d ms, map %d ms, %d of %d" % [t1 - t0, Time.get_ticks_msec() - t1, doors.filter(func(d): return not d.none).size(), doors.size()])
	var real := doors.filter(func(d): return not d.none)
	var bad := 0
	var behind := 0
	var aslant := 0
	var near := {}
	for k in blocks:
		var c := Vector2i((k[0] / 8.0).floor())
		if not near.has(c):
			near[c] = []
		near[c].append(k)
	for d in real:
		var along := Vector2(-d.n.y, d.n.x)
		var x := fposmod(d.p.dot(along), 6.0)
		if x - d.half < Doors.GLASS.x or x + d.half > Doors.GLASS.y or not b.in_building(d.p - d.n * 0.4 + along * d.half * 0.9) or not b.in_building(d.p - d.n * 0.4 - along * d.half * 0.9):
			bad += 1
		var bad_by := Doors._behind(near, d.p, d.n, along, d.half)
		behind += int(bad_by >= 1.0)
		aslant += int(bad_by >= 0.3)
	t._check(real.size() > 5000 and bad < real.size() * 0.01, "every door is in the window of its own building (%d of %d not)" % [bad, real.size()])
	t._check(behind < real.size() * 0.02, "hardly one behind a lamp (%d)" % behind)
	t._check(aslant < real.size() * 0.06, "nor with one before it for whoever comes at an angle (%d)" % aslant)
	var all_seen: Array = Signs.shop_fronts(b.roads, b.shop_edges, [], b.in_building)
	t._check(all_seen.size() > fronts.size() * 0.9 and all_seen.size() < fronts.size() and all_seen.all(func(f): return Signs.STAND.all(func(m): return not b.in_building(f.xz + f.n * m))),
		"no shop where another house stands before the front (%d of %d are left)" % [all_seen.size(), fronts.size()])
	var without := []
	var seen := fronts.filter(func(f): return not b.in_building(f.xz + f.n * 0.4))
	for f in seen:
		if not real.any(func(d): return absf(d.p.x - f.xz.x) < 3.1 and absf(d.p.y - f.xz.y) < 3.1 and d.n.dot(f.n) > 0.99 and absf((d.p - f.xz).dot(f.n)) < 0.2):
			without.append("%s %s" % [f.text, f.xz])
	t._check(without.size() <= seen.size() * 0.01, "every shop with a sign one can see has one (%d of %d without: %s)" % [without.size(), seen.size(), without.slice(0, 5)])
	var img: Image = mat.get_shader_parameter("door_map").get_image()
	var from: Vector2 = mat.get_shader_parameter("doors_from")
	var lost := 0
	for d in real:
		var c := img.get_pixelv(Vector2i(((d.key - from) / Doors.CELL).floor()))
		if c.r8 != d.pos + 1 or c.g8 % Doors.WAYS != Doors.way(d.n):
			lost += 1
	t._check(lost < real.size() * 0.01, "and the shader finds it (%d of %d lost to another at a corner)" % [lost, real.size()])

	# What is put along the curb leaves the doors to be seen.
	var d: Node3D = Dressing.new()
	d.setup(b, fronts, [], [], doors.filter(func(q): return not q.none))
	t.root.add_child(d)
	d.set_process(false)
	d.finish(START)
	var pieces := d.find_children("*", "StaticBody3D", true, false).filter(func(n): return n.has_meta("piece"))
	t._check(pieces.size() > 120, "the streets are still furnished (%d)" % pieces.size())
	t._check(pieces.all(func(n): return d._off_doors(Vector2(n.position.x, n.position.z), 0.1)), "but nothing stands before a door")
	d.free()
