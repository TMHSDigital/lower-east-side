extends CanvasLayer
## Esc (or Start on a controller) pauses the game and shows this panel:
## resume, mouse sensitivity, invert Y, volume, card game assist, fullscreen, the top arrow and
## the minimap, keys, new run, quit to title, quit. Settings save as
## they change. The three ways out of a run (new run, quit to title, quit) save it first,
## and ask before leaving one that couldn't be saved. A second tab, the ledger (ui/ledger.gd), lists what you
## own and what it makes. The title screen's Settings opens this panel too, without
## the tabs, the run's buttons or a pause (open_settings).

const Leave := preload("res://scripts/leave.gd")
const Credits := preload("res://scripts/ui/credits.gd")
const Settings := preload("res://scripts/settings.gd")
const QuietRun := preload("res://scripts/quiet_run.gd")
const Controls := preload("res://scripts/controls.gd")
const KeyBindings := preload("res://scripts/key_bindings.gd")
const Switches := preload("res://scripts/switches.gd")
const Ledger := preload("res://scripts/ui/ledger.gd")
const Strings := preload("res://scripts/ui/strings.gd")

const LEDGER_STEP := 60  # pixels

var panel: PanelContainer
var pause_on_focus_loss := pauses_on_focus_loss(DisplayServer.get_name() == "headless", Switches.read())  # tests turn it on

## Whether losing window focus should pause: in a real windowed game, yes; headless,
## or in a debug run (a screenshot, a pose, a benchmark), no, or another window
## popping up would freeze the run before it saves its frame. --play (a manual run that
## skips the title) plays like a normal launch, so it pauses too.
static func pauses_on_focus_loss(headless: bool, switches: Dictionary) -> bool:
	return not headless and switches.keys().all(func(k): return k == "--play")
var _box: VBoxContainer  # the menu tab: resume, settings, keys, new run, quit
var ledger: VBoxContainer  # the ledger tab (ui/ledger.gd)
var _menu_tab: Button
var _ledger_tab: Button
var _scroll: ScrollContainer
var _resume: Button
var _fullscreen: CheckBox
var about: Label  # the goal and the controls, from the HUD
var _credits: Button
var _new_run: Button
var _quit_title: Button  # save and quit to the title screen
var _quit: Button
var _tabs: HBoxContainer
var _heading: Label
var _from_title := Callable()  # while the title's Settings is open: what to call on Back
var _key_buttons := {}  # action -> its button in the keys grid
var _waiting := ""  # the action waiting for a new key, if any

func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("pause_menu")
	_build()
	visible = false

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	# Opaque: a see-through panel let world labels and the HUD's help text bleed into
	# the ledger and the settings.
	sb.bg_color = Color(0.05, 0.05, 0.06, 1.0)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(640, 0)  # wide enough for the credits on one line each
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)

	# The list is taller than a small window once the keys are in, so it scrolls; focus
	# moving to a row (keyboard or controller) scrolls to it.
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	panel.add_child(_scroll)
	if is_inside_tree():  # tests build the menu without a tree
		_fit_scroll()
		get_viewport().size_changed.connect(_fit_scroll)
	var pages := VBoxContainer.new()
	pages.add_theme_constant_override("separation", 12)
	pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(pages)

	var title := Label.new()
	title.text = "PAUSED"
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color(1, 0.9, 0.6))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pages.add_child(title)
	_heading = title

	# Two tabs: the menu and the ledger. One shows at a time.
	var tabs := HBoxContainer.new()
	_tabs = tabs
	tabs.add_theme_constant_override("separation", 8)
	pages.add_child(tabs)
	var group := ButtonGroup.new()
	_menu_tab = _tab_button(tabs, "Menu", group, show_menu)
	_ledger_tab = _tab_button(tabs, "Ledger", group, show_ledger)
	_menu_tab.button_pressed = true

	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 12)
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pages.add_child(_box)
	ledger = Ledger.new()
	ledger.visible = false
	pages.add_child(ledger)

	_resume = add_button("Resume", close)
	_add_slider("Mouse sensitivity", "mouse_sensitivity", 0.0008, 0.008, 0.0002)
	_add_check("Invert camera Y", "invert_y")
	_add_slider("Volume", "volume", 0.0, 1.0, 0.05)
	_add_check("Card game assist (slower card, wider zone)", "card_assist")
	_fullscreen = _add_check("Fullscreen (F11)", "fullscreen")
	_add_check(Strings.t("setting_top_arrow"), "top_arrow")
	_add_check(Strings.t("setting_minimap"), "minimap")
	_add_check(Strings.t("setting_low"), "low_graphics")
	_add_keys()
	_credits = add_button(Strings.t("title_credits"), show_credits)
	_new_run = add_button(Strings.t("pause_new_run"), _on_new_run)
	_quit_title = add_button(Strings.t("pause_quit_to_title"), quit_to_title)
	_quit = add_button(Strings.t("pause_quit"), _quit_game)
	about = Label.new()
	about.add_theme_font_size_override("font_size", 14)
	about.add_theme_color_override("font_color", Color(0.8, 0.8, 0.78))
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.custom_minimum_size = Vector2(592, 0)
	about.focus_mode = Control.FOCUS_ALL  # below the last button: without a mouse, only the focus gets there
	_box.add_child(about)

func _tab_button(parent: Container, text: String, group: ButtonGroup, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_group = group
	b.add_theme_font_size_override("font_size", 20)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# The open tab reads as open: a warm tint, the title's gold text and a gold underline.
	var on := StyleBoxFlat.new()
	on.bg_color = Color(1, 0.9, 0.6, 0.16)
	on.border_color = Color(1, 0.9, 0.6)
	on.border_width_bottom = 3
	on.set_corner_radius_all(3)
	on.set_content_margin_all(6)
	b.add_theme_stylebox_override("pressed", on)
	b.add_theme_stylebox_override("hover_pressed", on)
	b.add_theme_color_override("font_pressed_color", Color(1, 0.9, 0.6))
	b.add_theme_color_override("font_hover_pressed_color", Color(1, 0.9, 0.6))
	b.pressed.connect(action)
	parent.add_child(b)
	return b

## Shows the menu tab (settings, keys, new run, quit).
func show_menu() -> void:
	_menu_tab.set_pressed_no_signal(true)
	_ledger_tab.set_pressed_no_signal(false)  # without a signal the group doesn't unpress it
	_box.visible = true
	ledger.visible = false

## Shows the ledger tab, filled from the game as it is now.
func show_ledger() -> void:
	_ledger_tab.set_pressed_no_signal(true)
	_menu_tab.set_pressed_no_signal(false)
	_waiting = ""  # no key is picked from in here
	_refresh_keys()
	ledger.refresh()
	ledger.visible = true
	_box.visible = false
	_scroll.scroll_vertical = 0

## Keeps the scrolling list inside the window: the panel's margins and a gap each side.
func _fit_scroll() -> void:
	var h := get_viewport().get_visible_rect().size.y
	_scroll.custom_minimum_size = Vector2(0, clampf(h - 120.0, 240.0, 760.0))

## Adds a button to the end of the panel.
func add_button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(action)
	_box.add_child(b)
	return b

func _add_slider(text: String, key: String, lo: float, hi: float, step: float) -> HSlider:
	var l := Label.new()
	l.text = text
	_box.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = Settings.get_value(key)
	s.value_changed.connect(func(v): Settings.set_value(key, v))
	# The default slider shows no focus; frame it like the buttons' focus outline.
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", _frame_style(false))
	frame.add_child(s)
	s.focus_entered.connect(func(): frame.add_theme_stylebox_override("panel", _frame_style(true)))
	s.focus_exited.connect(func(): frame.add_theme_stylebox_override("panel", _frame_style(false)))
	_box.add_child(frame)
	return s

## Space around a slider, with a white outline while it has focus.
static func _frame_style(focused: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.set_content_margin_all(6)
	sb.set_corner_radius_all(3)
	if focused:
		sb.border_color = Color(1, 1, 1, 0.95)
		sb.set_border_width_all(2)
	return sb

## Checkbox icon that reads on the dark panel: a light outlined box, filled when checked.
static func box_icon(checked: bool) -> ImageTexture:
	var n := 22
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in n:
		for x in n:
			var edge := x < 2 or y < 2 or x >= n - 2 or y >= n - 2
			var inside := x >= 5 and y >= 5 and x < n - 5 and y < n - 5
			if edge:
				img.set_pixel(x, y, Color(0.85, 0.85, 0.85))
			elif checked and inside:
				img.set_pixel(x, y, Color(1, 0.85, 0.3))
	return ImageTexture.create_from_image(img)

func _add_check(text: String, key: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.add_theme_icon_override("checked", box_icon(true))
	c.add_theme_icon_override("unchecked", box_icon(false))
	c.button_pressed = Settings.get_value(key)
	c.toggled.connect(func(on): Settings.set_value(key, on))
	_box.add_child(c)
	return c

## The keys grid: select an action, then press the key for it. Esc cancels.
func _add_keys() -> void:
	var l := Label.new()
	l.text = "Keys (select one, then press the new key; Esc cancels)"
	_box.add_child(l)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 6)
	_box.add_child(grid)
	for action in KeyBindings.ACTIONS:
		var b := _small_button(grid, func(): _start_rebind(action))
		_key_buttons[action] = b
	for action in KeyBindings.MOUSE_NAMES:  # the mouse buttons are fixed, listed so players can find them
		var m := Label.new()
		m.text = KeyBindings.MOUSE_NAMES[action]
		grid.add_child(m)
	_small_button(grid, func():
		_waiting = ""
		KeyBindings.reset()
		_keys_changed()).text = "Reset keys"
	_refresh_keys()

func _small_button(parent: Container, action: Callable) -> Button:
	var b := Button.new()
	b.add_theme_font_size_override("font_size", 18)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(action)
	parent.add_child(b)
	return b

func _refresh_keys() -> void:
	for action in _key_buttons:
		var b: Button = _key_buttons[action]
		var shown := "press a key..." if action == _waiting else KeyBindings.key_name(action)
		b.text = "%s: %s" % [KeyBindings.NAMES[action], shown]

func _start_rebind(action: String) -> void:
	_waiting = action
	_refresh_keys()

## Takes the next key press while an action is waiting for one. Returns true if
## the event was used.
func take_key(event: InputEvent) -> bool:
	if _waiting == "":
		return false
	if event is InputEventJoypadButton and event.pressed:
		_waiting = ""  # keys only; a controller press cancels
		_refresh_keys()
		return true
	if not (event is InputEventKey and event.pressed and not event.echo):
		return false
	var key: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	var action := _waiting
	_waiting = ""
	if KeyBindings.can_bind(key):
		var ok := KeyBindings.bind(action, key)
		_keys_changed()
		if not ok:  # the swap would leave two things on one key
			_key_buttons[action].text = "%s: %s  (%s is taken)" % [KeyBindings.NAMES[action], KeyBindings.key_name(action), KeyBindings.shown(key)]
	else:
		_refresh_keys()  # Esc or F11: cancelled
	return true

## Prompts, the controls line and this grid all follow the new keys.
func _keys_changed() -> void:
	_refresh_keys()
	if not is_inside_tree():
		return
	var hud = get_tree().get_first_node_in_group("hud")
	if hud:
		hud.device_changed()
	if visible:
		_show_about()

func is_open() -> bool:
	return visible

func open() -> void:
	# Only pause a running game: another screen may already hold the pause, and the
	# title screen has no game to pause (its Settings uses open_settings).
	if visible or get_tree().paused or GameState.on_title:
		return
	visible = true
	show_menu()
	_new_run.text = Strings.t("pause_new_run")
	_quit_title.text = Strings.t("pause_quit_to_title")
	_quit.text = Strings.t("pause_quit")
	_waiting = ""
	_refresh_keys()
	_show_about()
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_resume.grab_focus.call_deferred()

func show_credits() -> void:
	Credits.open(self, func(): _credits.grab_focus())

## The goal and the controls, worded for the device in use.
func _show_about() -> void:
	var hud = get_tree().get_first_node_in_group("hud")
	about.text = hud.info_text() if hud else ""
	about.visible = about.text != ""

## The settings alone, for the title screen: no tabs, no Resume, New run or Quit (Back
## instead), no run text, and no pause, so the title's camera keeps turning behind.
## `back` is called when the panel closes.
func open_settings(back: Callable) -> void:
	if visible:
		return
	_from_title = back
	visible = true
	show_menu()
	_title_mode(true)
	_waiting = ""
	_refresh_keys()
	about.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_resume.grab_focus.call_deferred()

## Switches the panel between the pause menu and the title's settings.
func _title_mode(on: bool) -> void:
	_tabs.visible = not on
	_new_run.visible = not on
	_quit_title.visible = not on
	_quit.visible = not on
	_resume.text = Strings.t("settings_back") if on else "Resume"
	_heading.text = Strings.t("title_settings").to_upper() if on else "PAUSED"

func is_title_settings() -> bool:
	return _from_title.is_valid()

func close() -> void:
	if not visible:
		return
	visible = false
	_waiting = ""
	if _from_title.is_valid():
		var back := _from_title
		_from_title = Callable()
		_title_mode(false)
		back.call()
		return
	get_tree().paused = false
	if QuietRun.may_capture_mouse():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

## The game was left alone while something else held the pause: pause now.
func left_alone() -> void:
	if pause_on_focus_loss:
		open()

## Alt-tabbing away pauses, so the cops don't catch you while you're gone.
## Coming back leaves the menu up; the player resumes when ready.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and pause_on_focus_loss:
		open()

func _input(event: InputEvent) -> void:
	if visible and take_key(event):
		get_viewport().set_input_as_handled()
		return
	# The HUD follows the device, but it is paused while this menu is up and never
	# sees the Start press that opens it, so note the device here too.
	if Controls.note(event):
		var hud = get_tree().get_first_node_in_group("hud")
		if hud:
			hud.device_changed()
		if visible:
			_show_about()
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		_fullscreen.button_pressed = not _fullscreen.button_pressed  # its toggled signal saves it
		get_viewport().set_input_as_handled()
		return
	if visible and ledger.visible:  # nothing in it takes the focus, so up and down scroll it
		var way := int(event.is_action_pressed("ui_down", true)) - int(event.is_action_pressed("ui_up", true))
		if way != 0:
			_scroll.scroll_vertical += way * LEDGER_STEP
			get_viewport().set_input_as_handled()
			return
	var esc: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE
	var start: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_START
	var back: bool = visible and event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B
	if not (esc or start or back):
		return
	if visible:
		close()
		get_viewport().set_input_as_handled()
	elif not get_tree().paused and not GameState.on_title:  # the title's own panel takes Esc there
		open()
		get_viewport().set_input_as_handled()

## New run starts over, so it asks for a second press. The run is saved first; if that
## fails the button says so, and a further press goes ahead. The save stays until Start in
## the character creator, which keeps it as the backup file (GameState.begin_run()).
func _on_new_run() -> void:
	if _new_run.text == Strings.t("pause_new_run"):
		_new_run.text = Strings.t("pause_new_run_confirm")
		return
	if not _saved_or_agreed(_new_run, Strings.t("pause_new_run_save_failed")):
		return  # the backup should hold the run as it is now
	visible = false
	_start_over()

## Saves the run before `button` leaves it. When that fails the button says `failed` and
## this is false; pressed again, it tries once more and is true either way.
func _saved_or_agreed(button: Button, failed: String) -> bool:
	var main := get_tree().current_scene if is_inside_tree() else null
	if main == null or not main.has_method("save_run") or main.save_run() or button.text == failed:
		return true
	button.text = failed
	return false

## Saves the run and closes the game. Closing the window saves as well (main.gd), but
## can't be held up by a failed save.
func _quit_game() -> void:
	if _saved_or_agreed(_quit, Strings.t("pause_save_failed")):
		_quit_now()

## Saves the run and goes back to the title screen, which offers Continue.
func quit_to_title() -> void:
	if _saved_or_agreed(_quit_title, Strings.t("pause_save_failed")):
		_to_title()

# Leaving itself, on its own so that tests can stay.

func _quit_now() -> void:
	Leave.quit(get_tree())

func _start_over() -> void:
	GameState.new_run(is_inside_tree())

func _to_title() -> void:
	visible = false
	GameState.start_mode = &"title"
	get_tree().paused = false
	get_tree().reload_current_scene()
