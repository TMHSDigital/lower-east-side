extends RefCounted
## Far-off signs fade out (Task 28, #91): a long view down a street saw hundreds of shop
## names through the blocks, two draw calls each. signs.gd gives every shop front and
## street plate a visibility range with a fade. No pole stands in front of the letters of a plate.

const GROUP := "sign_ranges"
const Signs := preload("res://scripts/signs.gd")
const ShopFront := preload("res://scripts/world/shop_front.gd")

static func run(t: SceneTree) -> void:
	var l := Label3D.new()
	Signs.fade_beyond(l, ShopFront.RANGE)
	t._check(is_equal_approx(l.visibility_range_end, ShopFront.RANGE) and is_equal_approx(l.visibility_range_end_margin, Signs.FADE)
		and l.visibility_range_fade_mode == GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF,
		"a shop name fades out past %d m over %d m" % [ShopFront.RANGE, Signs.FADE])
	t._check(ShopFront.RANGE >= 60.0 and Signs.STREET_SIGN_RANGE > ShopFront.RANGE,
		"shop names stay up to 60 m at least, and the bigger street plates further")
	l.free()
	_poles(t)
	t._finished.append(GROUP)

## A corner with one name, and one with two on a pole: the plates turn to the camera, so nothing
## of a pole may be at the height of a plate (it hid the foot of the second E in ESSEX ST).
static func _poles(t: SceneTree) -> void:
	for names in [["ESSEX ST"], ["ESSEX ST", "DELANCEY ST"]]:
		var corner := Node3D.new()
		t.root.add_child(corner)
		for i in names.size():
			Signs.put_up(corner, {"xz": Vector2(5, 7), "text": names[i], "w": 2.4, "lift": Signs.STACK * i})
		var poles := []
		var plates := []
		for pole: MeshInstance3D in corner.get_children():
			poles.append([pole.position.y - pole.mesh.height * 0.5, pole.position.y + pole.mesh.height * 0.5])
			var at: float = pole.get_child(0).global_position.y
			plates.append([at - Signs.PLATE_TALL * 0.5, at + Signs.PLATE_TALL * 0.5])
			t._check(is_equal_approx(pole.get_child(1).global_position.y, at), "%s is written on the middle of its plate" % names[plates.size() - 1])
		var clear := poles.all(func(p): return plates.all(func(q): return p[1] <= q[0] + 0.001 or p[0] >= q[1] - 0.001))
		t._check(clear and poles[0][0] < 0.01 and is_equal_approx(poles[0][1], plates[0][0]), "%s: the pole holds the plate up from below and hides none of it" % " and ".join(names))
		corner.free()
