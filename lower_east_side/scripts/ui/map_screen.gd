extends CanvasLayer
## The full-screen map, on the `map` action (M, or Back on a controller). The world
## pauses while it is up, as it does under the pause menu; it won't open over the pause
## menu (or anything else that paused the game), and the pause menu won't open over it.
## The map action again, Esc or B closes it.
##
## The map itself is a map_view.gd filling the screen. Zoom with the mouse wheel or +/-
## (LB/RB or the triggers on a controller), pan by dragging or with WASD, the arrows or
## the left stick. A left click sets the map waypoint (waypoint.gd) there; a click on the
## waypoint clears it. On a controller, A sets or clears it at the cross in the middle.
## A small key in the corner names the marks, and the OpenStreetMap credit sits along
## the bottom (the map is drawn from its data), with the controls on a band of their own.

const Outline := preload("res://scripts/world/outline.gd")
const MapView := preload("res://scripts/ui/map_view.gd")
const Strings := preload("res://scripts/ui/strings.gd")
const QuietRun := preload("res://scripts/quiet_run.gd")
const Controls := preload("res://scripts/controls.gd")
const CrewCatalog := preload("res://scripts/catalog/crews.gd")

const MIN_ZOOM := 0.3  # pixels per metre: the whole neighborhood
const MAX_ZOOM := 4.0  # a single block
const START_ZOOM := 1.0
const ZOOM_STEP := 1.25  # one wheel notch or key press
const PAN_SPEED := 700.0  # pixels a second at full stick or a held key
const DRAG_START := 6.0  # pixels the mouse moves before a press becomes a drag
const CLEAR_PX := 18.0  # a click this close to the waypoint's point clears it
const LEGEND_W := 220.0

var view: MapView
var legend: Control
var title: Label
var band: PanelContainer  # along the bottom, under the controls and the credit
var _hint: Label
var _pressing := false
var _dragged := false
var _press_at := Vector2.ZERO

## The zoom after `steps` notches in (negative: out), held between MIN_ZOOM and MAX_ZOOM.
static func zoomed(px_per_m: float, steps: float) -> float:
	return clampf(px_per_m * pow(ZOOM_STEP, steps), MIN_ZOOM, MAX_ZOOM)

## True if a click at `click` (view pixels) lands on the waypoint drawn at `pin`.
static func on_waypoint(click: Vector2, pin) -> bool:
	return pin != null and click.distance_to(pin) <= CLEAR_PX

func _ready() -> void:
	layer = 9  # over the HUD, under the pause menu
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("map_screen")
	view = MapView.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(view)
	title = _text(Strings.t("map_title"), 30, Color(1, 0.9, 0.6))
	title.position = Vector2(24, 16)
	band = PanelContainer.new()
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	band.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var back := StyleBoxFlat.new()
	back.bg_color = Color(MapView.PAPER, 0.94)
	back.border_color = Color(0.85, 0.8, 0.68, 0.5)
	back.border_width_top = 1
	back.content_margin_left = 24
	back.content_margin_right = 24
	back.content_margin_top = 8
	back.content_margin_bottom = 10
	band.add_theme_stylebox_override("panel", back)
	add_child(band)
	var lines := VBoxContainer.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_child(lines)
	_hint = _text("", 15, Color(0.88, 0.86, 0.8), lines)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # on two lines in a narrow window
	_text(Strings.t("map_credit"), 14, Color(0.75, 0.73, 0.68), lines)
	view.crosshair = true
	legend = Legend.new()
	legend.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	legend.offset_left = -LEGEND_W - 20
	legend.offset_right = -20
	legend.offset_top = 20
	legend.offset_bottom = 20 + Legend.height()
	add_child(legend)
	visible = false

func _text(s: String, font_size: int, col: Color, on: Node = self) -> Label:
	var l := Label.new()
	l.text = s
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	on.add_child(l)
	return l

## Hands the map what it draws (see map_view.gd's setup).
func setup(roads, turf: Node, places: Dictionary, player: Node3D, waypoint: Node) -> void:
	view.setup(roads, turf, places, player, waypoint)
	view.bounds = view.bounds.merge(Outline.bounds()) if view.bounds.has_area() else Outline.bounds()

func is_open() -> bool:
	return visible

## Opens the map on the player, paused. Does nothing while something else holds the
## pause (the pause menu, the results), on the title screen or before the map is built.
func open() -> bool:
	if visible or get_tree().paused or view.roads == null or GameState.on_title:
		return false
	visible = true
	view.mark_dirty()
	view.center = view.player_xz()
	view.px_per_m = START_ZOOM
	view.rot = 0.0
	_pressing = false
	_hint.text = hint()
	get_tree().paused = true
	_keep_clear()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	view.queue_redraw()
	return true

## The line of controls for the keys or the pad in use.
static func hint() -> String:
	return Strings.t("map_hint_pad") if Controls.using_pad else Strings.t("map_hint_keys") % [Controls.move_keys(), Controls.map_key()]

func close() -> void:
	if not visible:
		return
	visible = false
	get_tree().paused = false
	if QuietRun.may_capture_mouse():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

## Sets the waypoint at a view pixel, or clears it if the click is on the waypoint.
## Returns true if a waypoint is set afterwards.
func click(at: Vector2) -> bool:
	var wp = view.waypoint
	if wp == null or not is_instance_valid(wp):
		return false
	var mt = wp.map_target
	if on_waypoint(at, view.world_to_view(mt) if mt != null else null):
		wp.clear_map_target()
		return false
	wp.set_map_target(view.view_to_world(at))
	return true

## Zooms by `steps` notches, keeping the world point under `at` (view pixels) still.
func zoom_at(steps: float, at: Vector2) -> void:
	var before := view.view_to_world(at)
	view.px_per_m = zoomed(view.px_per_m, steps)
	view.center += before - view.view_to_world(at)
	_keep_on_map()

## Moves the view by a pixel offset.
func pan(px: Vector2) -> void:
	view.center += px / view.px_per_m
	_keep_on_map()

func _keep_on_map() -> void:
	if view.bounds.has_area():
		view.center = view.center.clamp(view.bounds.position, view.bounds.end)

func _input(event: InputEvent) -> void:
	if not visible:
		if event.is_action_pressed("map") and not event.is_echo() and open():
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.keycode == KEY_F11:
		return  # fullscreen still toggles (pause_menu.gd)
	get_viewport().set_input_as_handled()  # nothing under the map sees input while it is up
	if Controls.note(event):
		_hint.text = hint()
	var esc: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE
	var pad_back: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B
	if esc or pad_back or (event.is_action_pressed("map") and not event.is_echo()):
		close()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_at(1.0, mb.position)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_at(-1.0, mb.position)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_pressing = true
				_dragged = false
				_press_at = mb.position
			elif _pressing:
				_pressing = false
				if not _dragged:
					click(mb.position)
	elif event is InputEventMouseMotion and _pressing:
		var mm := event as InputEventMouseMotion
		if _dragged or mm.position.distance_to(_press_at) > DRAG_START:
			_dragged = true
			pan(-mm.relative)
	elif event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
				zoom_at(1.0, view.size * 0.5)
			KEY_MINUS, KEY_KP_SUBTRACT:
				zoom_at(-1.0, view.size * 0.5)
	elif event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_A:
				click(view.size * 0.5)
			JOY_BUTTON_RIGHT_SHOULDER:
				zoom_at(1.0, view.size * 0.5)
			JOY_BUTTON_LEFT_SHOULDER:
				zoom_at(-1.0, view.size * 0.5)

func _process(delta: float) -> void:
	if not visible:
		return
	var move := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var arrows := Vector2(
		float(Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_LEFT)),
		float(Input.is_physical_key_pressed(KEY_DOWN)) - float(Input.is_physical_key_pressed(KEY_UP)))
	var dir := (move + arrows).limit_length(1.0)
	if dir != Vector2.ZERO:
		pan(dir * PAN_SPEED * delta)
	var trig := Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)
	if absf(trig) > 0.2:
		zoom_at(trig * 3.0 * delta, view.size * 0.5)
	_keep_clear()
	view.queue_redraw()
	legend.queue_redraw()

## No name on the map runs in under the heading, the key or the band.
func _keep_clear() -> void:
	view.covered.assign([title, legend, band].map(func(c: Control) -> Rect2: return c.get_global_rect()))

## The key: each mark the map uses, with its name.
class Legend extends Control:
	const ROW := 22.0
	const ROWS := ["legend_you", "legend_held", "legend_crew", "legend_neutral", "legend_owned", "legend_for_sale",
		"legend_contact", "legend_job", "legend_push", "legend_protect", "legend_shop", "legend_lockup", "legend_waypoint"]
	const KINDS := ["you", "held", "crew", "neutral", "owned", "for_sale", "contact", "job", "push", "protect", "shop", "lockup", "waypoint"]

	static func height() -> float:
		return 40.0 + ROWS.size() * ROW + 10.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(MapView.PAPER, 0.92))
		draw_rect(r, Color(0.85, 0.8, 0.68, 0.5), false, 1.0)
		var font := get_theme_default_font()
		if font == null:
			return
		draw_string(font, Vector2(14, 26), Strings.t("legend"), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 0.9, 0.6))
		for i in ROWS.size():
			var y := 46.0 + i * ROW
			var at := Vector2(26, y)
			var kind: String = KINDS[i]
			if kind == "you":
				draw_colored_polygon(MapView.arrow_points(at, 0.0, 9.0), MapView.OUTLINE)
				draw_colored_polygon(MapView.arrow_points(at, 0.0, 6.5), Color.WHITE)
			elif kind == "waypoint":
				MapView.draw_mark(self, kind, at + Vector2(0, 7), 18.0)
			else:
				MapView.draw_mark(self, kind, at, 12.0 if kind != "push" else 14.0, 0.0)
			var words := Strings.t(ROWS[i])
			if kind == "crew":
				words = words % CrewCatalog.ALL[0].name
			draw_string(font, Vector2(48, y + 5), words, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.9, 0.88, 0.82))
