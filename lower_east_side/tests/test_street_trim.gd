extends RefCounted
## Streets that run through buildings lose that stretch (scripts/world/street_trim.gd), and
## tunnels and covered ways go altogether (#100).

const GROUP := "street_trim"
const StreetTrim := preload("res://scripts/world/street_trim.gd")

static func _way(pts: Array, tags := {}, w := 10.0) -> Dictionary:
	return {"pts": PackedVector2Array(pts), "w": w, "tags": tags}

static func _block(x0: float, y0: float, x1: float, y1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])

static func _len(pts: PackedVector2Array) -> float:
	var d := 0.0
	for i in pts.size() - 1:
		d += pts[i].distance_to(pts[i + 1])
	return d

static func run(t: SceneTree) -> void:
	var street := _way([Vector2(0, 0), Vector2(100, 0)], {"name": "Test Street"})
	var out := StreetTrim.trim([street], [_block(40, -20, 60, 20)])
	t._check(out.size() == 2 and out[0].pts[-1].distance_to(Vector2(40, 0)) < 0.1 and out[1].pts[0].distance_to(Vector2(60, 0)) < 0.1,
		"a street through a 20 m wide building is split in two (%s)" % [out.map(func(w): return w.pts)])
	t._check(out.all(func(w): return w.tags.name == "Test Street" and w.w == 10.0), "both keep its name and width")
	t._check(out[0].cut == [false, true] and out[1].cut == [true, false], "each knows which end is cut")
	t._check(is_equal_approx(out[1].from, 60.0) and is_equal_approx(out[1].to, 100.0), "and where along the street it was")
	t._check(street.pts.size() == 2 and not street.has("cut"), "the way given is left as it was")

	out = StreetTrim.trim([_way([Vector2(0, 0), Vector2(100, 0)])], [_block(40, -20, 43, 0.5)])
	t._check(out.size() == 1 and out[0].pts == PackedVector2Array([Vector2(0, 0), Vector2(100, 0)]), "one that clips a corner by 3 m is kept whole")
	out = StreetTrim.trim([_way([Vector2(0, 0), Vector2(100, 0)])], [_block(40, -20, 43, 5), _block(43, -20, 46, 5)])
	t._check(out.size() == 2, "two buildings wall to wall count as one (%d pieces)" % out.size())
	out = StreetTrim.trim([_way([Vector2(0, 0), Vector2(100, 0)])], [_block(-10, -20, 30, 20)])
	t._check(out.size() == 1 and absf(_len(out[0].pts) - 70.0) < 0.1 and out[0].cut == [true, false], "a street that starts in a building loses that end")
	t._check(StreetTrim.trim([_way([Vector2(0, 0), Vector2(20, 0)])], [_block(-10, -20, 30, 20)]).is_empty(), "one wholly inside goes")
	# A bend inside the building, and one after it: the corner points left are the street's own.
	out = StreetTrim.trim([_way([Vector2(0, 0), Vector2(50, 0), Vector2(50, 50), Vector2(100, 50)])], [_block(40, -20, 60, 20)])
	t._check(out.size() == 2 and out[1].pts == PackedVector2Array([Vector2(50, 20), Vector2(50, 50), Vector2(100, 50)]), "round a bend too (%s)" % [out.map(func(w): return w.pts)])

	for tags in [{"tunnel": "yes"}, {"tunnel": "building_passage"}, {"covered": "yes"}, {"layer": "-1"}]:
		t._check(StreetTrim.trim([_way([Vector2(0, 0), Vector2(100, 0)], tags)], []).is_empty(), "%s is left out" % tags)
	for tags in [{"tunnel": "no"}, {"covered": "no"}, {"layer": "1"}, {"layer": "junk"}, {}]:
		t._check(StreetTrim.trim([_way([Vector2(0, 0), Vector2(100, 0)], tags)], []).size() == 1, "%s stays" % tags)

	t._check(StreetTrim.trim([_way([Vector2(0, 0), Vector2(100, 0)], {"tunnel": false, "layer": -1})], []).is_empty(), "a downloaded file's tags can be of any type")

	# The lanes: a wall 1 m off the middle doesn't cut the street, but no car drives there.
	var index := StreetTrim.index_of([_block(40, 1, 60, 20)])
	var piece: Dictionary = StreetTrim.trim([street], [_block(40, 1, 60, 20)])[0]
	t._check(_len(piece.pts) == 100.0, "a wall beside the middle line leaves the street")
	var lanes := StreetTrim.lanes(piece, index, 1.4)
	t._check(lanes.size() == 2 and lanes[0].pts[-1].x <= 40.0 - StreetTrim.END_GAP + 0.1 and lanes[1].pts[0].x >= 60.0 + StreetTrim.END_GAP - 0.1,
		"but its lanes stop short of the wall (%s)" % [lanes.map(func(w): return w.pts)])
	t._check(StreetTrim.inside(Vector2(50, 5), index) and not StreetTrim.inside(Vector2(50, 0), index), "and a point can be looked up")

	# Cut to an area.
	out = StreetTrim.clip(piece, _block(20, -5, 80, 5))
	t._check(out.size() == 1 and out[0].pts == PackedVector2Array([Vector2(20, 0), Vector2(80, 0)]) and out[0].cut == [true, true] and out[0].from == 20.0,
		"a street can be cut to an area (%s)" % [out])

	# Bits of street no car can get anywhere on are no use to traffic.
	var net := [_way([Vector2(0, 0), Vector2(100, 0)]), _way([Vector2(101, 0), Vector2(200, 0)]), _way([Vector2(500, 0), Vector2(530, 0)])]
	t._check(StreetTrim.drop_scraps(net, 150.0).size() == 2, "streets that meet stay, a scrap on its own goes")
	t._finished.append(GROUP)
