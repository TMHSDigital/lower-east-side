extends CanvasLayer
## Builds the HUD in code: cash, heat, prompts, toasts, the card-game timing bar.

var cash_label: Label
var heat_bar: ProgressBar
var heat_label: Label
var prompt_label: Label
var info_label: Label
var toast_box: VBoxContainer
var center_label: Label
var timing_panel: Panel
var _needle: ColorRect
var _zone: ColorRect
var _perfect: ColorRect
var _timing_cb: Callable
var _t := 0.0
var _speed := 1.4
var _timing := false
var _start_ms := 0

var _last_cash := 0
var _last_level := 0

func _ready() -> void:
	add_to_group("hud")
	var body := Art.font()
	if body:
		ThemeDB.fallback_font = body
		var th := Theme.new()
		th.default_font = body
		get_tree().root.theme = th
	var display := Art.display_font()
	_start_ms = Time.get_ticks_msec()

	cash_label = _label(56 if display else 40, Color(0.55, 0.95, 0.55))
	if display:
		cash_label.add_theme_font_override("font", display)
	_anchor(cash_label, Control.PRESET_TOP_RIGHT, Vector2(-260, 16), Vector2(240, 50))
	cash_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	heat_bar = ProgressBar.new()
	heat_bar.show_percentage = false
	heat_bar.max_value = 100
	_anchor(heat_bar, Control.PRESET_TOP_RIGHT, Vector2(-260, 72), Vector2(240, 14))
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.9, 0.25, 0.15)
	heat_bar.add_theme_stylebox_override("fill", fill)
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.1, 0.1, 0.1, 0.75)
	track.border_color = Color(1, 1, 1, 0.5)
	track.set_border_width_all(1)
	heat_bar.add_theme_stylebox_override("background", track)
	add_child(heat_bar)
	heat_label = _label(18, Color(1, 0.8, 0.7))
	_anchor(heat_label, Control.PRESET_TOP_RIGHT, Vector2(-260, 90), Vector2(240, 24))
	heat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	prompt_label = _label(26, Color.WHITE)
	_anchor(prompt_label, Control.PRESET_CENTER_BOTTOM, Vector2(-500, -120), Vector2(1000, 40))
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	info_label = _label(16, Color(0.9, 0.9, 0.85))
	info_label.position = Vector2(16, 12)
	info_label.size = Vector2(900, 120)

	toast_box = VBoxContainer.new()
	_anchor(toast_box, Control.PRESET_BOTTOM_LEFT, Vector2(16, -260), Vector2(600, 240))
	toast_box.alignment = BoxContainer.ALIGNMENT_END
	add_child(toast_box)

	center_label = _label(72 if display else 44, Color(1, 0.9, 0.6))
	if display:
		center_label.add_theme_font_override("font", display)
	_anchor(center_label, Control.PRESET_CENTER, Vector2(-600, -160), Vector2(1200, 120))
	center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_label.visible = false

	_build_timing()

	GameState.cash_changed.connect(func(c):
		cash_label.text = "$%d" % c
		if c > _last_cash:
			Art.play(get_tree(), "cash")
		_last_cash = c)
	GameState.heat_changed.connect(_on_heat)
	GameState.toast.connect(show_toast)
	GameState.busted.connect(func(lost):
		if _timing:
			_timing = false
			timing_panel.visible = false
			_timing_cb.call(false, false)
		Art.play(get_tree(), "bust")
		_flash("BUSTED\nThe cops took $%d" % lost, 3.0))
	GameState.goal_reached.connect(func():
		Art.play(get_tree(), "goal")
		var secs := (Time.get_ticks_msec() - _start_ms) / 1000
		_flash("YOU'RE ESTABLISHED\nOwn a business and $%d banked in %d:%02d" % [GameState.GOAL_CASH, secs / 60, secs % 60], 6.0))
	cash_label.text = "$0"
	_on_heat(0.0)

func _anchor(c: Control, preset: int, pos: Vector2, sz: Vector2) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = pos.x
	c.offset_top = pos.y
	c.offset_right = pos.x + sz.x
	c.offset_bottom = pos.y + sz.y

func _label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	add_child(l)
	return l

func _on_heat(h: float) -> void:
	heat_bar.value = h
	var lvl := GameState.heat_level()
	if lvl > _last_level:
		Art.play(get_tree(), "alert")
	_last_level = lvl
	heat_label.text = ["Calm", "Noticed", "Wanted: cops on foot", "Hunted: every cop in the area"][GameState.heat_level()]

func set_prompt(text: String) -> void:
	prompt_label.text = text

var _last_toast := ""
var _last_toast_t := -10.0

func show_toast(text: String) -> void:
	# Don't stack the same message twice in a row (two cops arriving, say).
	var now := Time.get_ticks_msec() / 1000.0
	if text == _last_toast and now - _last_toast_t < 4.0:
		return
	_last_toast = text
	_last_toast_t = now
	var l := Label.new()
	l.text = text
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.55)
	sb.set_content_margin_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	l.add_theme_stylebox_override("normal", sb)
	l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)
	toast_box.add_child(l)
	var tw := create_tween()
	tw.tween_interval(3.0)
	tw.tween_property(l, "modulate:a", 0.0, 0.8)
	tw.tween_callback(l.queue_free)

func _flash(text: String, secs: float) -> void:
	center_label.text = text
	center_label.visible = true
	await get_tree().create_timer(secs).timeout
	center_label.visible = false

func _build_timing() -> void:
	timing_panel = Panel.new()
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.05, 0.05, 0.06, 0.85)
	psb.set_corner_radius_all(4)
	timing_panel.add_theme_stylebox_override("panel", psb)
	_anchor(timing_panel, Control.PRESET_CENTER_BOTTOM, Vector2(-260, -220), Vector2(520, 70))
	add_child(timing_panel)
	var bg := ColorRect.new()
	bg.color = Color(0.1, 0.1, 0.1)
	bg.position = Vector2(10, 30)
	bg.size = Vector2(500, 28)
	timing_panel.add_child(bg)
	_zone = ColorRect.new()
	_zone.color = Color(0.2, 0.7, 0.3)
	_zone.size = Vector2(80, 28)
	bg.add_child(_zone)
	_perfect = ColorRect.new()
	_perfect.color = Color(0.95, 0.85, 0.2)
	_perfect.size = Vector2(16, 28)
	_zone.add_child(_perfect)
	_perfect.position.x = 32
	_needle = ColorRect.new()
	_needle.color = Color.WHITE
	_needle.size = Vector2(4, 36)
	_needle.position.y = -4
	bg.add_child(_needle)
	var t := Label.new()
	t.text = "Press E when the card lines up with the green"
	t.position = Vector2(10, 4)
	timing_panel.add_child(t)
	timing_panel.visible = false

func start_timing(cb: Callable) -> void:
	_timing_cb = cb
	Art.play(get_tree(), "click")
	_t = 0.0
	_speed = randf_range(1.1, 1.7)
	_zone.position.x = randf_range(140, 400)
	timing_panel.visible = true
	_timing = true

func needle_x() -> float:
	return (sin(_t * _speed * PI - PI / 2) * 0.5 + 0.5) * 496.0

func set_needle_time(t: float) -> void:
	_t = t

func force_needle_to_perfect() -> void:
	# Debug and autotest helper: move the needle onto the yellow band.
	var target_x: float = _zone.position.x + _perfect.position.x + 6
	var best_t := 0.0
	for i in 2000:
		_t = i * 0.001
		if absf(needle_x() - target_x) < 3.0:
			best_t = _t
			break
	_t = best_t

func resolve_timing() -> void:
	if not _timing:
		return
	_timing = false
	timing_panel.visible = false
	var x := needle_x()
	var hit := x >= _zone.position.x and x <= _zone.position.x + _zone.size.x
	var perfect := x >= _zone.position.x + _perfect.position.x - 2 and x <= _zone.position.x + _perfect.position.x + _perfect.size.x + 2
	_timing_cb.call(hit, perfect)

func _process(delta: float) -> void:
	if _timing:
		_t += delta
		_needle.position.x = needle_x()
		if _t > 6.0:  # took too long
			_t = 0.0
			_timing = false
			timing_panel.visible = false
			_timing_cb.call(false, false)

func _unhandled_input(event: InputEvent) -> void:
	if _timing and event.is_action_pressed("interact"):
		get_viewport().set_input_as_handled()
		resolve_timing()

func set_info(text: String) -> void:
	info_label.text = text
