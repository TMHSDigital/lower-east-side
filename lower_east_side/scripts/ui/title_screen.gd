extends CanvasLayer
## The title screen the game opens on (#95): the name, Continue (only with a save, and a
## short summary of the run it continues), New Empire, Settings and Quit, over a slow
## camera pan of the street a run starts in, at the run's own time of day. Keyboard, mouse
## and gamepad all move the focus.
##
## A save that can't be read (SaveGame.status()) shows Continue greyed out, with a line
## saying the file was left alone.
##
## New Empire over a saved run, readable or not, asks first, in a panel of its own (never
## a blocking OS dialog); confirming goes on to the character creator. The old save stays
## as it is until Start there, which keeps it as a backup file. main.gd builds this only on a plain launch: the autotest, screenshots,
## benchmarks, the continue check, unit tests, other --pose runs and --play skip it.
## While it is up GameState.on_title holds the run still, and main.gd keeps the HUD
## hidden and the player, the police and the turf from running.

const Strings := preload("res://scripts/ui/strings.gd")
const Controls := preload("res://scripts/controls.gd")
const SaveGame := preload("res://scripts/save_game.gd")
const Credits := preload("res://scripts/ui/credits.gd")

## Continue was chosen: play on with the run loaded behind the title.
signal continue_chosen
## A new empire: `had_save` tells main.gd whether a run was set aside (then the scene
## must be built again, fresh) or the run behind the title is already a new one.
signal new_empire_chosen(had_save: bool)
signal settings_chosen
signal quit_chosen

const EYE := 2.3  # the camera stands at the start, this high, a little over a passer-by's head...
const PAN := 0.38  # ...and turns this far to either side of the view along the street...
const PAN_SECS := 75.0  # ...there and back in this long
const SHORT_WINDOW := 800.0  # below this height the title moves up, so Quit stays clear of the footer
const FOOTER := 104.0  # the hint and the credit at the bottom edge, with a little air over them
const SMALLEST := 0.6  # of the full size; the letters get no smaller
const TILT := 0.09  # looking up a little, at the houses
const CREAM := Color(0.96, 0.93, 0.86)  # the banner art's title colour
const GREEN := Color(0.22, 0.68, 0.36)  # the banner art's rule under the title
const GOLD := Color(1, 0.85, 0.45)

var state: Node  # GameState (set by main.gd or found in _ready); the tests pass their own
var has_save := false
var unreadable := false  # there is a save, but it can't be opened
var summary := ""  # the Continue summary (summary_text), shown under the button
var camera: Camera3D  # the panning camera, once start_pan() has the city
var continue_button: Button
var new_button: Button
var settings_button: Button
var credits_button: Button
var quit_button: Button
var confirm: Control  # the New Empire confirm panel
var confirm_yes: Button
var confirm_no: Button
var confirm_body: Label
var summary_label: Label
var notice := ""  # set_notice()
var status_label: Label
var hint_label: Label
var version_label: Label
var _menu: VBoxContainer
var _column: VBoxContainer  # the name, the tagline and the menu
var _gap: Control  # between the tagline and the menu
var _sized := {}  # the big lettering -> its full size, for fit_to()
var _center := Vector3.ZERO
var _angle := 0.0
var _along := 0.0  # the direction of the view along the street
var _ready_to_play := false

func _ready() -> void:
	layer = 9  # over the HUD, under the pause menu (10), which shows the settings
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("title_screen")
	if state == null and is_inside_tree():
		state = get_tree().root.get_node_or_null("GameState")
	if not is_built():
		build()
	if is_inside_tree():
		get_viewport().size_changed.connect(_fit)
		_fit()
	if is_inside_tree() and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _fit() -> void:
	if is_inside_tree():
		fit_to(get_viewport().get_visible_rect().size.y)

## Makes the name and the menu smaller, only as far as it takes, until Quit ends above the footer.
func fit_to(height: float) -> void:
	var short := height < SHORT_WINDOW
	_column.position.y = 40.0 if short else 96.0
	_gap.custom_minimum_size.y = 8.0 if short else 40.0
	var room := height - FOOTER - _column.position.y
	var k := 1.0
	while true:
		for l: Control in _sized:
			l.add_theme_font_size_override("font_size", roundi(_sized[l] * k))
		if k <= SMALLEST or _column.get_combined_minimum_size().y <= room:
			break
		k -= 0.04
	_column.reset_size()

func is_built() -> bool:
	return _menu != null

## Builds the screen. _ready does it; tests call it on a screen outside the tree.
func build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	# A shade from the left edge, so the words read over any part of the city.
	var shade := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(0.02, 0.02, 0.03, 0.88))
	grad.set_color(1, Color(0.02, 0.02, 0.03, 0.0))
	for k in range(1, 8):  # eased out, so that it has no edge to see
		var x := k / 8.0
		grad.add_point(x, Color(0.02, 0.02, 0.03, 0.88 * (1.0 - smoothstep(0.15, 1.0, x))))
	var gtex := GradientTexture2D.new()
	gtex.gradient = grad
	gtex.width = 256
	gtex.height = 4
	shade.texture = gtex
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	shade.offset_right = 1250
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(shade)

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_TOP_LEFT)
	col.position = Vector2(96, 96)
	col.custom_minimum_size = Vector2(760, 0)
	col.add_theme_constant_override("separation", 10)
	root.add_child(col)
	_column = col
	var title := Label.new()
	title.text = Strings.t("title_name")
	var display := Art.display_font()
	if display:
		title.add_theme_font_override("font", display)
	_sized[title] = 132 if display else 88
	title.add_theme_font_size_override("font_size", _sized[title])
	title.add_theme_color_override("font_color", CREAM)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	title.add_theme_constant_override("shadow_offset_x", 3)
	title.add_theme_constant_override("shadow_offset_y", 3)
	col.add_child(title)
	var rule := ColorRect.new()
	rule.color = GREEN
	rule.custom_minimum_size = Vector2(110, 6)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(rule)
	var tag := Label.new()
	tag.text = Strings.t("title_tagline")
	var bold := Art.font(true)
	if bold:
		tag.add_theme_font_override("font", bold)
	tag.add_theme_font_size_override("font_size", 26)
	tag.add_theme_color_override("font_color", CREAM)
	tag.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	tag.add_theme_constant_override("outline_size", 4)
	col.add_child(tag)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 40)
	col.add_child(gap)
	_gap = gap

	_menu = VBoxContainer.new()
	_menu.add_theme_constant_override("separation", 4)
	col.add_child(_menu)
	continue_button = _menu_button(Strings.t("title_continue"), choose_continue)
	summary_label = Label.new()
	summary_label.add_theme_font_size_override("font_size", 18)
	summary_label.add_theme_color_override("font_color", Color(0.86, 0.85, 0.8))
	summary_label.add_theme_constant_override("line_spacing", 2)
	var indent := MarginContainer.new()
	indent.add_theme_constant_override("margin_left", 22)
	indent.add_theme_constant_override("margin_bottom", 12)
	indent.add_child(summary_label)
	_menu.add_child(indent)
	new_button = _menu_button(Strings.t("title_new"), choose_new_empire)
	settings_button = _menu_button(Strings.t("title_settings"), choose_settings)
	credits_button = _menu_button(Strings.t("title_credits"), choose_credits)
	quit_button = _menu_button(Strings.t("title_quit"), choose_quit)
	status_label = Label.new()
	status_label.text = Strings.t("title_loading")
	status_label.add_theme_font_size_override("font_size", 22)
	status_label.add_theme_color_override("font_color", Color(0.86, 0.85, 0.8))
	col.add_child(status_label)

	var foot := VBoxContainer.new()
	foot.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	foot.offset_left = 96
	foot.offset_right = 856
	foot.offset_top = -96
	foot.offset_bottom = -28
	foot.grow_vertical = Control.GROW_DIRECTION_BEGIN
	foot.alignment = BoxContainer.ALIGNMENT_END
	foot.add_theme_constant_override("separation", 2)
	root.add_child(foot)
	hint_label = Label.new()
	hint_label.add_theme_font_size_override("font_size", 16)
	hint_label.add_theme_color_override("font_color", Color(0.86, 0.85, 0.8))
	foot.add_child(hint_label)
	var credit := Label.new()
	credit.text = Strings.t("title_credit")
	credit.add_theme_font_size_override("font_size", 14)
	credit.add_theme_color_override("font_color", Color(0.7, 0.7, 0.68))
	foot.add_child(credit)
	version_label = Label.new()  # small, in the bottom right corner
	version_label.text = Strings.t("title_version") % ProjectSettings.get_setting("application/config/version", "")
	version_label.add_theme_font_size_override("font_size", 14)
	version_label.add_theme_color_override("font_color", CREAM)
	version_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	version_label.add_theme_constant_override("outline_size", 4)
	version_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	version_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	version_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	version_label.offset_right = -28
	version_label.offset_bottom = -28
	root.add_child(version_label)
	_show_hint()

	_build_confirm(root)
	refresh()

## One menu entry: big condensed type on no box at all, and a gold bar at its left edge
## with a faint wash while it has the focus (from keys, the pad or the mouse).
func _menu_button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text.to_upper()
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(380, 0)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var display := Art.display_font()
	if display:
		b.add_theme_font_override("font", display)
	_sized[b] = 46 if display else 32
	b.add_theme_font_size_override("font_size", _sized[b])
	var plain := StyleBoxFlat.new()
	plain.bg_color = Color(0, 0, 0, 0)
	plain.content_margin_left = 22
	plain.content_margin_right = 22
	plain.content_margin_top = 2
	plain.content_margin_bottom = 2
	var lit := plain.duplicate() as StyleBoxFlat
	lit.bg_color = Color(1, 1, 1, 0.09)
	lit.border_color = GOLD
	lit.border_width_left = 5
	for st in ["normal", "pressed", "disabled"]:
		b.add_theme_stylebox_override(st, plain)
	for st in ["hover", "focus", "hover_pressed"]:
		b.add_theme_stylebox_override(st, lit)
	b.add_theme_color_override("font_color", CREAM)
	b.add_theme_color_override("font_hover_color", GOLD)
	b.add_theme_color_override("font_focus_color", GOLD)
	b.add_theme_color_override("font_pressed_color", GOLD)
	b.add_theme_color_override("font_hover_pressed_color", GOLD)
	b.add_theme_color_override("font_disabled_color", Color(CREAM, 0.45))
	b.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	b.add_theme_constant_override("outline_size", 4)
	b.mouse_entered.connect(func():
		if b.is_visible_in_tree() and not b.disabled:
			b.grab_focus())
	b.pressed.connect(action)
	_menu.add_child(b)
	return b

func _build_confirm(root: Control) -> void:
	confirm = Control.new()
	confirm.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(confirm)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	confirm.add_child(dim)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.06, 0.95)
	sb.border_color = GOLD
	sb.border_width_top = 4
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(560, 0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	confirm.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	panel.add_child(box)
	var head := Label.new()
	head.text = Strings.t("title_confirm_head").to_upper()
	var display := Art.display_font()
	if display:
		head.add_theme_font_override("font", display)
	head.add_theme_font_size_override("font_size", 44 if display else 32)
	head.add_theme_color_override("font_color", CREAM)
	box.add_child(head)
	confirm_body = Label.new()
	confirm_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	confirm_body.custom_minimum_size = Vector2(504, 0)
	confirm_body.add_theme_font_size_override("font_size", 20)
	box.add_child(confirm_body)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	confirm_no = Button.new()
	confirm_no.text = Strings.t("title_confirm_no")
	confirm_yes = Button.new()
	confirm_yes.text = Strings.t("title_confirm_yes")
	for b in [confirm_no, confirm_yes]:
		b.add_theme_font_size_override("font_size", 22)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	for b: Button in [confirm_no, confirm_yes]:  # the focus stays on these two, off the dimmed menu behind
		var other: Button = confirm_yes if b == confirm_no else confirm_no
		for side in [SIDE_LEFT, SIDE_RIGHT]:
			b.set_focus_neighbor(side, b.get_path_to(other))
		for side in [SIDE_TOP, SIDE_BOTTOM]:
			b.set_focus_neighbor(side, NodePath("."))
		b.focus_next = b.get_path_to(other)
		b.focus_previous = b.focus_next
	confirm_no.pressed.connect(cancel_new_empire)
	confirm_yes.pressed.connect(confirm_new_empire)
	confirm.visible = false

## Whether there is a run to continue, and its summary line (summary_text()).
func set_save(saved: bool, summary_line := "") -> void:
	has_save = saved
	summary = summary_line if saved else ""
	refresh()

## Whether the save there can't be opened: Continue is greyed out and says so.
func set_unreadable(on: bool) -> void:
	unreadable = on
	refresh()

## Something the player must know before starting, such as why this run can't be saved;
## it stands where the saved run's summary would.
func set_notice(text: String) -> void:
	notice = text
	refresh()

## Shows the menu once the city is built (before that, the loading line).
func set_ready(on: bool) -> void:
	_ready_to_play = on
	refresh()

## A line under the loading text, such as a failed download (main.gd passes it on).
func set_status(text: String) -> void:
	status_label.text = text
	refresh()

func refresh() -> void:
	if not is_built():
		return
	_menu.visible = _ready_to_play
	status_label.visible = not _ready_to_play
	continue_button.visible = has_save or unreadable
	continue_button.disabled = unreadable
	continue_button.focus_mode = Control.FOCUS_NONE if unreadable else Control.FOCUS_ALL
	summary_label.text = Strings.t("title_unreadable") if unreadable else notice if notice != "" else summary
	summary_label.get_parent().visible = unreadable or notice != "" or (has_save and summary != "")
	_fit()
	if _ready_to_play and not confirm.visible:
		# With a save that can't be opened, restarting may help: not New Empire by default.
		_focus(quit_button if unreadable else continue_button if has_save else new_button)

## The Continue summary for a run's state: cash on you, the stash, rep level, the
## businesses owned, the blocks held and the time played.
static func summary_of(gs) -> Dictionary:
	var blocks := 0
	for z in gs.turf:
		if gs.turf[z].get("owner", "") == "player":
			blocks += 1
	return {"cash": gs.cash, "stash": gs.stash, "rep_level": gs.rep_level(), "businesses": gs.owned.size(),
		"blocks": blocks, "elapsed": gs.elapsed}

## "$1,540 on you   $800 stashed / Rep level 2   2 businesses   1 block / 34 min played".
static func summary_text(s: Dictionary) -> String:
	var biz := int(s.get("businesses", 0))
	var blocks := int(s.get("blocks", 0))
	return Strings.t("title_summary") % ["$" + _commas(int(s.get("cash", 0))), "$" + _commas(int(s.get("stash", 0))),
		int(s.get("rep_level", 0)), "%d %s" % [biz, "business" if biz == 1 else "businesses"],
		"%d %s" % [blocks, "block" if blocks == 1 else "blocks"], played_text(float(s.get("elapsed", 0.0)))]

## Time played, to the minute: "34 min", "2 h 05 min".
static func played_text(secs: float) -> String:
	var mins := int(maxf(secs, 0.0)) / 60
	return "%d min" % mins if mins < 60 else "%d h %02d min" % [mins / 60, mins % 60]

static func _commas(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out

func choose_continue() -> void:
	if has_save and not unreadable and _ready_to_play and not confirm.visible:
		continue_chosen.emit()

## New Empire: straight to a new run, or, with a save there, the confirm panel first.
func choose_new_empire() -> void:
	if not _ready_to_play or confirm.visible:
		return
	if has_save or unreadable:
		confirm_body.text = Strings.t("title_confirm_body_unreadable" if unreadable else "title_confirm_body") % SaveGame.backup_path().get_file()
		confirm.visible = true
		_focus(confirm_no)  # the safe choice has the focus
		return
	new_empire_chosen.emit(false)

## Confirmed: clear the run and start fresh. The saved one isn't touched here.
func confirm_new_empire() -> void:
	if not confirm.visible:
		return
	confirm.visible = false
	if state != null:
		if has_save:
			state.last_look = state.look.duplicate(true)
		state.reset()
	has_save = false
	unreadable = false
	new_empire_chosen.emit(true)

## Gives a button the focus on the next frame, if it is still on screen by then.
func _focus(b: Button) -> void:
	if b.is_inside_tree():
		_grab_focus_now.call_deferred(b.get_instance_id())

func _grab_focus_now(id: int) -> void:
	var b := instance_from_id(id) as Button
	if b != null and b.is_visible_in_tree():
		b.grab_focus()

func cancel_new_empire() -> void:
	if not confirm.visible:
		return
	confirm.visible = false
	refresh()

func choose_settings() -> void:
	if _ready_to_play and not confirm.visible:
		settings_chosen.emit()

func choose_credits() -> void:
	if _ready_to_play and not confirm.visible:
		_column.visible = false
		Credits.open(self, func():
			_column.visible = true
			_focus(credits_button))

func choose_quit() -> void:
	if not confirm.visible:
		quit_chosen.emit()

## Back from the settings: the focus returns to the menu.
func settings_closed() -> void:
	refresh()

func _input(event: InputEvent) -> void:
	Controls.note(event)
	_show_hint()  # whoever noted the device first: the pause menu sees each event before this
	if not confirm.visible:
		return
	var esc: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE
	var pad_back: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B
	if esc or pad_back:
		cancel_new_empire()
		get_viewport().set_input_as_handled()

func _show_hint() -> void:
	var text := Strings.t("title_hint_pad") if Controls.using_pad else Strings.t("title_hint_keys")
	if hint_label.text != text:
		hint_label.text = text

## The slow pan: a camera of the title's own on the sidewalk where a run starts, looking the way
## `along` goes, made current.
func start_pan(parent: Node3D, center: Vector3, along := Vector2(0, -1)) -> void:
	_center = center
	_along = atan2(-along.x, -along.y)
	camera = Camera3D.new()
	camera.name = "TitleCamera"
	camera.fov = 60.0
	camera.far = 1500.0
	parent.add_child(camera)
	_place_camera()
	camera.current = true

func _place_camera() -> void:
	camera.position = _center + Vector3(0, EYE, 0)
	camera.rotation = Vector3(TILT, _along + sin(_angle) * PAN, 0)

func _process(delta: float) -> void:
	if camera != null and not get_tree().paused:
		_angle = fposmod(_angle + TAU / PAN_SECS * delta, TAU)
		_place_camera()

## Takes the title down: its camera goes too (main.gd makes the player's current).
func dismiss() -> void:
	if camera != null:
		camera.queue_free()
		camera = null
	queue_free()
