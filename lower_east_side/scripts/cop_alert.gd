extends Control
## Warns of cops while you're Wanted or worse (#62): a red marker at the screen edge for each
## cop close by but out of view, pointing the way it is, and, while a cop is close
## enough to arrest you, a red edge glow and a meter that fills to the bust. At the
## wheel, the patrol cars chasing you get markers too, from further off.

const METER_UP := 184.0  # pixels from the bottom to the warning: under the player's feet, over the prompt
const RANGE := 35.0  # cops closer than this get an edge marker
const PATROL_RANGE := 90.0  # and patrol cars this close, while you drive
const MARGIN := 46.0  # how far in from the screen edge the markers sit
const BIGGEST := 30.0  # and how far one reaches from its middle
const MARK := Color(1.0, 0.22, 0.18)

var _catch := 0.0  # the highest catch progress among the cops, 0 to 1
var _marks: Array = []  # [position, angle (0 = up), closeness 0..1] per off-screen cop
var _label: Label
var _pulse := 0.0

func _ready() -> void:
	add_to_group("on_hud")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label = Label.new()
	_label.text = "COP ON YOU: RUN!"
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 30)
	_label.add_theme_color_override("font_color", Color(1, 0.85, 0.8))
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 8)
	var display: Font = Art.display_font()
	if display:
		_label.add_theme_font_override("font", display)
		_label.add_theme_font_size_override("font_size", 40)
	_label.visible = false
	add_child(_label)

## Where on screen a marker goes for a cop at this angle from straight ahead (radians,
## clockwise, 0 = ahead, PI = behind), on an ellipse just inside the edges of `area`.
static func edge_point(area: Vector2, angle: float, margin: float = MARGIN) -> Vector2:
	var half := area / 2.0 - Vector2(margin, margin)
	var dir := Vector2(sin(angle), -cos(angle))
	# Scale the direction out to the rectangle's edge, so markers hug the edges.
	var k := INF
	if absf(dir.x) > 0.0001:
		k = minf(k, half.x / absf(dir.x))
	if absf(dir.y) > 0.0001:
		k = minf(k, half.y / absf(dir.y))
	return area / 2.0 + dir * k

## A marker's place moved in from the edge until nothing of the HUD is under it: `p` is where
## it would sit, `boxes` what lies on the screen. The middle, where the player is, stays free.
static func clear_of(p: Vector2, area: Vector2, boxes: Array) -> Vector2:
	var way := (area * 0.5 - p).normalized()
	var q := p
	while q.distance_to(p) < area.y * 0.45:
		var on := boxes.filter(func(b: Rect2): return b.has_area() and b.grow(BIGGEST).has_point(q))
		if on.is_empty():
			return q
		q += way * 8.0
	return p

## The cops' catch progress and the off-screen markers, from the cops' positions and
## the camera. Split from _process so tests can feed it.
func scan(cops: Array, cam: Camera3D, player_pos: Vector3) -> void:
	_catch = 0.0
	_marks.clear()
	var view := get_viewport().get_visible_rect()
	var hud = get_parent()
	var boxes: Array = hud.taken() if hud != null and hud.has_method("taken") and not cops.is_empty() else []
	for c in cops:
		if not is_instance_valid(c):
			continue
		var h = c.get("health")
		if h != null and h.is_down():
			continue  # a cop on the ground is no threat: no marker, no arrest
		if c.has_method("catch_progress"):
			_catch = maxf(_catch, c.catch_progress())
		var pos: Vector3 = c.global_position + Vector3(0, 1.0, 0)
		var dist := pos.distance_to(player_pos)
		var reach := PATROL_RANGE if c.is_in_group("patrol") else RANGE
		if dist > reach or cam == null:
			continue
		if not cam.is_position_behind(pos) and view.has_point(cam.unproject_position(pos)):
			continue  # in view: no marker needed
		var local: Vector3 = cam.global_transform.basis.inverse() * (pos - cam.global_position)
		var angle := atan2(local.x, -local.z)
		_marks.append([clear_of(edge_point(size, angle), size, boxes), angle, 1.0 - dist / reach])

func catch_progress() -> float:
	return _catch

## Where the warning and its meter are while they show (hud.gd, taken).
func words() -> Rect2:
	return Rect2(size.x * 0.5 - 180.0, size.y - METER_UP, 360.0, 58.0) if _label.visible else Rect2()

func marker_count() -> int:
	return _marks.size()

func _process(delta: float) -> void:
	_pulse += delta
	var chasing := GameState.heat_level() >= 2
	var cops: Array = get_tree().get_nodes_in_group("cops") if chasing else []
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if chasing and player != null and player.get("vehicle") != null:
		cops += get_tree().get_nodes_in_group("patrol")
	scan(cops, get_viewport().get_camera_3d(), player.global_position if player else Vector3.ZERO)
	_label.visible = _catch > 0.05
	if _label.visible:
		_label.position = Vector2(0, size.y - METER_UP)
		_label.size = Vector2(size.x, 44)
	queue_redraw()

func _draw() -> void:
	if _catch > 0.0:
		# A soft red glow in from the edges, stronger as the bust gets closer.
		var depth := 40.0 + 50.0 * _catch
		var peak := 0.22 + 0.3 * _catch + 0.06 * sin(_pulse * 14.0)
		const STEPS := 10
		for i in STEPS:
			var w := depth * (1.0 - float(i) / STEPS)
			var col := Color(0.85, 0.05, 0.03, peak / STEPS * 1.1)
			draw_rect(Rect2(0, 0, size.x, w), col)
			draw_rect(Rect2(0, size.y - w, size.x, w), col)
			draw_rect(Rect2(0, w, w, size.y - 2 * w), col)
			draw_rect(Rect2(size.x - w, w, w, size.y - 2 * w), col)
		# The meter: fills to the bust.
		var bw := 360.0
		var r := Rect2(size.x / 2.0 - bw / 2.0, size.y - METER_UP + 46.0, bw, 12.0)
		draw_rect(r, Color(0, 0, 0, 0.7))
		draw_rect(Rect2(r.position, Vector2(bw * clampf(_catch, 0.0, 1.0), r.size.y)), MARK)
		draw_rect(r, Color(1, 1, 1, 0.6), false, 1.0)
	for m in _marks:
		var p: Vector2 = m[0]
		var ang: float = m[1]
		var s := 18.0 + 12.0 * float(m[2])
		var fwd := Vector2(sin(ang), -cos(ang))
		var side := Vector2(-fwd.y, fwd.x)
		var tri := PackedVector2Array([p + fwd * s, p - fwd * s * 0.6 + side * s * 0.8, p - fwd * s * 0.6 - side * s * 0.8])
		var blink := 0.75 + 0.25 * sin(_pulse * 8.0)
		draw_colored_polygon(tri, Color(MARK.r, MARK.g, MARK.b, blink))
		draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color(0, 0, 0, 0.8), 2.0)
