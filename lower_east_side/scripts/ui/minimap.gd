extends "res://scripts/ui/map_view.gd"
## The minimap: a square in the HUD's bottom-left corner showing RADIUS metres round the
## player each way, turned so the camera looks straight up it. It shows the streets and
## the turf tints (map_view.gd's cached mesh), a push on your turf, cops and patrol cars,
## crew or rivals fighting you, the job's next place, the arrow's target (held to the
## rim when it is further off) and the player in the middle.
##
## Everything is drawn in this node's one _draw, each draw call counted in draw_ops, so
## a test can hold the minimap to its budget (MAX_DRAWS). The dots for cops and fighters
## are one multiline call whatever their number. It redraws only when the view has moved
## or turned (at most 30 times a second) and otherwise ten times a second. The Settings toggle "Minimap" hides it.

const Settings := preload("res://scripts/settings.gd")

const RADIUS := 120.0  # metres from the middle to the edge
const SIZE := 210.0  # pixels across
const MAX_DRAWS := 20  # the budget the tests hold it to
const DOT := 6.0  # pixels across a cop or fighter dot
const COP_DOT := Color(0.45, 0.68, 1.0)
const FIGHTER_DOT := Color(1.0, 0.3, 0.25)
const BORDER := Color(0.85, 0.8, 0.68, 0.7)
const FIGHT_STATES := [2, 3]  # fighter.gd's THREATEN and FIGHT

const MIN_GAP := 1.0 / 30.0  # seconds: redraws at most 30 times a second
const MAX_GAP := 0.1  # and at least 10

var draw_ops := 0  # draw calls in the last _draw
var _since := MAX_GAP  # seconds since the last redraw was asked for
var _drawn_center := Vector2(INF, INF)
var _drawn_rot := 0.0

## A point in view pixels from the middle, held inside a square of half side `r`: one
## further out slides in along its own line to the rim.
static func clamp_to_rim(p: Vector2, r: float) -> Vector2:
	var m := maxf(absf(p.x), absf(p.y))
	return p if m <= r else p * (r / m)

func _ready() -> void:
	add_to_group("minimap")
	add_to_group("on_hud")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	offset_left = 16
	offset_right = 16 + SIZE
	offset_top = -16 - SIZE
	offset_bottom = -16
	px_per_m = SIZE * 0.5 / RADIUS

## Whether to draw again: at most every MIN_GAP seconds while the view moves (moved
## metres, turned radians since the last draw), and every MAX_GAP seconds regardless, so
## the dots and the push ring keep up. A minimap standing still costs next to nothing.
static func needs_redraw(moved: float, turned: float, since: float) -> bool:
	if since >= MAX_GAP:
		return true
	return since >= MIN_GAP and (moved > 0.15 or turned > 0.005)

func _process(delta: float) -> void:
	var on: bool = Settings.get_value("minimap") and player != null and is_instance_valid(player)
	visible = on
	if not on:
		_since = MAX_GAP  # draw straight away when it comes back
		return
	_since += delta
	var c := player_xz()
	var r := rot_for_heading(heading())
	if not needs_redraw(c.distance_to(_drawn_center), absf(angle_difference(r, _drawn_rot)), _since):
		return
	center = c
	rot = r
	_drawn_center = c
	_drawn_rot = r
	_since = 0.0
	px_per_m = size.x * 0.5 / RADIUS
	queue_redraw()

## The cops (on foot and in patrol cars) and the fighters coming for the player, as
## world points: [cops, fighters].
func threats() -> Array:
	var cops := []
	var fighters := []
	if not is_inside_tree():
		return [cops, fighters]
	var tree := get_tree()
	for c in tree.get_nodes_in_group("cops"):
		if c is Node3D and c.get("state") != 5:  # not down
			cops.append(_xz(c))
	for c in tree.get_nodes_in_group("patrol"):
		if c is Node3D:
			cops.append(_xz(c))
	for f in tree.get_nodes_in_group("fighters"):
		if f is Node3D and not f.is_in_group("cops") and f.get("hostile_to_player") == true and f.get("state") in FIGHT_STATES:
			fighters.append(_xz(f))
	return [cops, fighters]

## The arrow's target this frame (waypoint.gd), or null.
func arrow_target():
	if waypoint == null or not is_instance_valid(waypoint):
		return null
	return waypoint.target_xz

func _draw() -> void:
	draw_ops = 0
	var half := size * 0.5
	var rim := half.x - 9.0
	_op()
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)  # opaque, so no world line shows through
	var mesh := map_mesh()
	if mesh != null:
		_op()
		draw_set_transform_matrix(world_xform())
		_op()
		draw_mesh(mesh, null)
		_op()
		draw_set_transform_matrix(Transform2D.IDENTITY)
	var pc = zone_center(push_zone())
	if pc != null:
		var at := world_to_map(pc, center, px_per_m, rot)
		var pulse := fposmod(Time.get_ticks_msec() / 1000.0, 1.2) / 1.2
		_op()
		draw_arc(half + clamp_to_rim(at, rim), 9.0 + 5.0 * pulse, 0.0, TAU, 20, Color(PUSH_INK, 1.0 - 0.6 * pulse), 3.0)
	var dots := PackedVector2Array()
	var cols := PackedColorArray()
	var th := threats()
	for k in 2:
		for w in th[k]:
			var p := half + world_to_map(w, center, px_per_m, rot)
			if k == 0 and GameState.elapsed < GameState.tip_until and not Rect2(Vector2.ZERO, size).grow(-DOT).has_point(p):
				p = half + clamp_to_rim(p - half, rim)  # somebody on the block said where it is
			if Rect2(Vector2.ZERO, size).grow(-2.0).has_point(p):
				dots.append_array([p - Vector2(DOT * 0.5, 0), p + Vector2(DOT * 0.5, 0)])
				cols.append(COP_DOT if k == 0 else FIGHTER_DOT)
	if not dots.is_empty():
		_op()
		draw_multiline_colors(dots, cols, DOT)
	var jp = job_place()
	if jp != null:
		var at := half + clamp_to_rim(world_to_map(jp, center, px_per_m, rot), rim)
		_op()
		draw_colored_polygon(PackedVector2Array([at + Vector2(0, -7), at + Vector2(7, 0), at + Vector2(0, 7), at + Vector2(-7, 0)]), JOB_INK)
	var wt = arrow_target()
	if wt != null:
		var at := half + clamp_to_rim(world_to_map(wt, center, px_per_m, rot), rim)
		_op()
		draw_colored_polygon(pin_points(at, 20.0), OUTLINE)
		_op()
		draw_colored_polygon(pin_points(at, 16.0), WAYPOINT_INK)
	_op()
	draw_colored_polygon(arrow_points(half, 0.0, 10.0), OUTLINE)
	_op()
	draw_colored_polygon(arrow_points(half, 0.0, 7.0), Color.WHITE)
	_op()
	draw_rect(Rect2(Vector2.ZERO, size), BORDER, false, 2.0)

func _op() -> void:
	draw_ops += 1
