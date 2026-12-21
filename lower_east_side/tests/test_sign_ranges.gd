extends RefCounted
## Far-off signs fade out (Task 28, #91): a long view down a street saw hundreds of shop
## names through the blocks, two draw calls each. signs.gd gives every shop name and
## street plate a visibility range with a fade.

const GROUP := "sign_ranges"
const Signs := preload("res://scripts/signs.gd")

static func run(t: SceneTree) -> void:
	var l := Label3D.new()
	Signs.fade_beyond(l, Signs.SHOP_SIGN_RANGE)
	t._check(is_equal_approx(l.visibility_range_end, Signs.SHOP_SIGN_RANGE) and is_equal_approx(l.visibility_range_end_margin, Signs.FADE)
		and l.visibility_range_fade_mode == GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF,
		"a shop name fades out past %d m over %d m" % [Signs.SHOP_SIGN_RANGE, Signs.FADE])
	t._check(Signs.SHOP_SIGN_RANGE >= 60.0 and Signs.STREET_SIGN_RANGE > Signs.SHOP_SIGN_RANGE,
		"shop names stay up to 60 m at least, and the bigger street plates further")
	l.free()
	t._finished.append(GROUP)
