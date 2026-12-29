extends CanvasLayer
## Builds the HUD in code: cash, heat, the next milestone, the job's objective and time
## left, prompts, toasts, the milestone banner, the card-game timing bar and the bar for
## spraying a tag. main.gd keeps it hidden while the title screen is up.

const Settings := preload("res://scripts/settings.gd")
const Controls := preload("res://scripts/controls.gd")
const Graffiti := preload("res://scripts/graffiti.gd")
const CopAlert := preload("res://scripts/cop_alert.gd")
const AimReticle := preload("res://scripts/aim_reticle.gd")
const MilestoneCatalog := preload("res://scripts/catalog/milestones.gd")
const Strings := preload("res://scripts/ui/strings.gd")
const Fit := preload("res://scripts/ui/fit.gd")
const Titles := preload("res://scripts/ui/titles.gd")
const MILESTONE_SECS := 4.0  # how long a milestone banner stays up
## The milestone banner's top edge: under the waypoint arrow and its line (waypoint.gd,
## 100 px down), and ending above the player's head. The other banners take the same place, one
## after the other.
const MILESTONE_TOP := 158.0
const STEP_TOP := 160.0  # the first steps' line, in the same place
const MIDDLE_W := 500.0  # pixels: what stands at the top in the middle is no wider...
const COLUMN_W := 420.0  # ...and the figures at the right no wider than this, or than what that leaves
const EDGE := 20.0  # from the figures to the edge of the screen
const CORNERS := 300.0  # the bottom corners: the minimap in one, the health bar in the other
const PROMPT_W := 1000.0  # the prompt, between them, is no wider than this
const PROMPT_SIZE := 22
const BANNER_SIZE := 72
const ZONE_WIDTH := 80.0
const PERFECT_WIDTH := 16.0
const ASSIST_SPEED := 0.65  # card game assist: needle at 65% speed...
const ASSIST_ZONE := 1.4  # ...and a zone 40% wider
const TIMING_TEXT := "Press %s with the card in the zone. Between the ticks pays more."  # fits the 500 px bar
const HEAT_TOP := 84.0  # the heat bar and its label, from the top...
const HEAT_LABEL_TOP := 102.0
const STASH_ROW := 20.0  # ...and how far they and the lines below move down for the stash line
const TOAST_BOTTOM := 242.0  # the toasts' bottom edge, from the bottom of the screen: clear of the minimap

var cash_label: Label
var heat_bar: ProgressBar
var heat_label: Label
var job_label: Label  # the job's objective, and its clock when it has one
var spray_bar: ProgressBar
var tags_label: Label
var stash_label: Label  # money banked in the stash, under the cash, while there is any
var weapon_label: Label  # the weapon in hand and its rounds, bottom right
var rep_label: Label  # street rep level and progress, bottom right above the health bar
var health_bar: ProgressBar  # the player's hit points, above the weapon line
var speed_label: Label  # MPH while driving, above the rep line
const SPEED_INK := Color(0.95, 0.92, 0.8)
const FLAT_INK := Color(0.95, 0.65, 0.15)  # ...with a flat tire
var _flats_shown := 0
var car_bar: ProgressBar  # the car's condition while driving, under the speed
var _car_fill: StyleBoxFlat
var inventory  # the player's Inventory, bound by bind_player
var health  # the player's Health node
var goal_label: Label  # the next milestone and the progress toward it (#68)
var milestone_panel: PanelContainer  # the milestone banner, a band above the centre
var _milestone_title: Label
var _milestone_desc: Label
var milestone_log: Array[String] = []  # every milestone banner shown, by id, for checks that each fires once
var _milestone_id := 0
var prompt_label: Label
var step_label: Label  # show_step()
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

var _last_cash := 0
var _info_text := ""  # set_info() text; "{controls}" stands for the current device's controls
var _timing_label: Label
var _last_level := 0
var _heat_fill: StyleBoxFlat
## The heat bar's fill per level: Calm, Noticed, Wanted, Hunted, Manhunt (a hot magenta,
## apart from Hunted's red, so the top level reads at a glance).
const HEAT_COLORS := [Color(0.95, 0.75, 0.2), Color(0.98, 0.55, 0.12), Color(0.92, 0.25, 0.12), Color(0.85, 0.08, 0.2),
	Color(0.9, 0.1, 0.65)]
const HEAT_NAMES := ["Calm", "Noticed", "Wanted: cops on foot", "Hunted: every cop in the area", "Manhunt: armed police"]
const HEAT_LABEL_W := 420.0  # the heat label's box, right-aligned to the screen edge
var _back: Panel  # the dark ground behind the figures at the top right
var _wide := 0.0  # the width of the screen the boxes were last placed for
var _waiting: Array[Callable] = []  # banners that come after the one up now
var cop_alert: Control  # cop_alert.gd: edge markers and the bust meter (#62)
var aim_reticle: Control  # aim_reticle.gd: the crosshair, or the lock brackets, while aiming

func _ready() -> void:
	add_to_group("hud")
	cop_alert = CopAlert.new()
	add_child(cop_alert)  # first, so every other HUD element draws over it
	aim_reticle = AimReticle.new()
	add_child(aim_reticle)
	var body := Art.font()
	if body:
		ThemeDB.fallback_font = body
		var th := Theme.new()
		th.default_font = body
		get_tree().root.theme = th
	var display := Art.display_font()

	# White on a bright wall can't be read, outline or not.
	_back = Panel.new()
	var ground := StyleBoxFlat.new()
	ground.bg_color = Color(0, 0, 0, 0.5)
	ground.set_corner_radius_all(4)
	_back.add_theme_stylebox_override("panel", ground)
	_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_back.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	add_child(_back)
	move_child(_back, 0)  # the marks of the cops go over it

	cash_label = _label(56 if display else 40, Color(0.55, 0.95, 0.55))
	if display:
		cash_label.add_theme_font_override("font", display)
	_anchor(cash_label, Control.PRESET_TOP_RIGHT, Vector2(-260, 16), Vector2(240, 50))
	cash_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	heat_bar = ProgressBar.new()
	heat_bar.show_percentage = false
	heat_bar.max_value = GameState.HEAT_MAX
	_anchor(heat_bar, Control.PRESET_TOP_RIGHT, Vector2(-260, HEAT_TOP), Vector2(240, 14))  # clear of the cash digits
	_heat_fill = StyleBoxFlat.new()
	_heat_fill.bg_color = HEAT_COLORS[0]
	heat_bar.add_theme_stylebox_override("fill", _heat_fill)
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.1, 0.1, 0.1, 0.75)
	track.border_color = Color(1, 1, 1, 0.5)
	track.set_border_width_all(1)
	heat_bar.add_theme_stylebox_override("background", track)
	add_child(heat_bar)
	# Where Noticed, Wanted, Hunted and Manhunt start (#69).
	for at in GameState.HEAT_LEVELS:
		var tick := ColorRect.new()
		tick.color = Color(1, 1, 1, 0.7)
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tick.position = Vector2(240.0 * at / GameState.HEAT_MAX - 1.0, -3.0)
		tick.size = Vector2(2, 20)
		heat_bar.add_child(tick)
	heat_label = _label(18, Color(1, 0.8, 0.7))
	# As wide as the goal line, so the longest level ("Manhunt: armed police  (cooling)")
	# fits; anything longer grows leftward, never off the right edge of the screen.
	_anchor(heat_label, Control.PRESET_TOP_RIGHT, Vector2(-440, HEAT_LABEL_TOP), Vector2(HEAT_LABEL_W, 24))
	heat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	heat_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	job_label = _label(20, Color(1, 0.85, 0.45))
	# As wide as the heat label, growing leftward, so a long objective stays on screen.
	_anchor(job_label, Control.PRESET_TOP_RIGHT, Vector2(-440, 128), Vector2(HEAT_LABEL_W, 30))
	job_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	job_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	job_label.visible = false
	stash_label = _label(16, Color(0.75, 0.9, 1.0))
	_anchor(stash_label, Control.PRESET_TOP_RIGHT, Vector2(-260, 80), Vector2(240, 20))  # a row of its own, under the cash digits
	stash_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stash_label.visible = false
	weapon_label = _label(26, Color(0.95, 0.92, 0.8))
	_anchor(weapon_label, Control.PRESET_BOTTOM_RIGHT, Vector2(-280, -52), Vector2(260, 34))
	weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	weapon_label.text = "FISTS"
	rep_label = _label(16, Color(0.95, 0.8, 0.45))
	_anchor(rep_label, Control.PRESET_BOTTOM_RIGHT, Vector2(-280, -94), Vector2(260, 22))
	rep_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	health_bar = ProgressBar.new()
	health_bar.show_percentage = false
	health_bar.max_value = 100
	health_bar.value = 100
	_anchor(health_bar, Control.PRESET_BOTTOM_RIGHT, Vector2(-280, -70), Vector2(260, 14))
	var hp_fill := StyleBoxFlat.new()
	hp_fill.bg_color = Color(0.35, 0.8, 0.4)
	health_bar.add_theme_stylebox_override("fill", hp_fill)
	var hp_track := StyleBoxFlat.new()
	hp_track.bg_color = Color(0.1, 0.1, 0.1, 0.75)
	hp_track.border_color = Color(1, 1, 1, 0.5)
	hp_track.set_border_width_all(1)
	health_bar.add_theme_stylebox_override("background", hp_track)
	add_child(health_bar)
	speed_label = _label(30 if display else 26, SPEED_INK)
	if display:
		speed_label.add_theme_font_override("font", display)
	_anchor(speed_label, Control.PRESET_BOTTOM_RIGHT, Vector2(-280, -150), Vector2(260, 36))
	speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	speed_label.visible = false
	car_bar = ProgressBar.new()
	car_bar.show_percentage = false
	car_bar.max_value = 100
	_anchor(car_bar, Control.PRESET_BOTTOM_RIGHT, Vector2(-180, -112), Vector2(160, 8))
	_car_fill = StyleBoxFlat.new()
	_car_fill.bg_color = Color(0.75, 0.78, 0.82)
	car_bar.add_theme_stylebox_override("fill", _car_fill)
	car_bar.add_theme_stylebox_override("background", hp_track)
	car_bar.visible = false
	add_child(car_bar)
	goal_label = _label(17, Color(0.9, 0.9, 0.82))
	_anchor(goal_label, Control.PRESET_TOP_RIGHT, Vector2(-440, 128), Vector2(420, 24))
	goal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tags_label = _label(18, Color(0.95, 0.55, 0.85))  # the crew's gates tagged so far (graffiti.gd)
	_anchor(tags_label, Control.PRESET_TOP_RIGHT, Vector2(-260, 128), Vector2(240, 24))
	tags_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tags_label.visible = false

	# How far a tag has got while you spray (graffiti.gd), just above the prompt.
	spray_bar = ProgressBar.new()
	spray_bar.show_percentage = false
	spray_bar.max_value = 1.0
	spray_bar.step = 0.0
	_anchor(spray_bar, Control.PRESET_CENTER_BOTTOM, Vector2(-160, -150), Vector2(320, 16))
	var spray_fill := StyleBoxFlat.new()
	spray_fill.bg_color = Color(0.95, 0.3, 0.75)
	spray_bar.add_theme_stylebox_override("fill", spray_fill)
	spray_bar.add_theme_stylebox_override("background", track)
	add_child(spray_bar)
	spray_bar.visible = false

	prompt_label = _label(PROMPT_SIZE, Color.WHITE)
	# A line or two starts 120 px up; a longer prompt (a business of yours) grows upward
	# from there, so its last lines never run off the bottom of the screen.
	_anchor(prompt_label, Control.PRESET_CENTER_BOTTOM, Vector2(-PROMPT_W * 0.5, -120), Vector2(PROMPT_W, 104))
	prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	step_label = _label(26, Color(0.97, 0.95, 0.88))
	_anchor(step_label, Control.PRESET_CENTER_TOP, Vector2(-MIDDLE_W * 0.5, STEP_TOP), Vector2(MIDDLE_W, 34))
	step_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	step_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	step_label.visible = false

	toast_box = VBoxContainer.new()
	# Above the minimap (ui/minimap.gd), which has the bottom-left corner.
	_anchor(toast_box, Control.PRESET_BOTTOM_LEFT, Vector2(16, -TOAST_BOTTOM - 240.0), Vector2(600, 240))
	toast_box.alignment = BoxContainer.ALIGNMENT_END
	toast_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(toast_box)

	center_label = _label(BANNER_SIZE if display else 44, Color(1, 0.9, 0.6))
	if display:
		center_label.add_theme_font_override("font", display)
	_anchor(center_label, Control.PRESET_CENTER_TOP, Vector2(0, MILESTONE_TOP), Vector2.ZERO)
	center_label.grow_horizontal = Control.GROW_DIRECTION_BOTH  # as wide as its words
	center_label.add_theme_stylebox_override("normal", _band())
	center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_label.visible = false

	_build_timing()
	_build_milestone_banner(display)

	var titles := Titles.new()
	titles.hud = self
	add_child(titles)
	_place_boxes()

	GameState.cash_changed.connect(_on_cash)
	GameState.rep_changed.connect(_on_rep)
	_on_rep(GameState.rep)
	GameState.rep_level_up.connect(func(level: int):
		Art.sfx(get_tree(), "goal")
		_flash("REP LEVEL %d" % level, 2.5))
	GameState.stash_changed.connect(_on_stash)
	_on_stash(GameState.stash)
	GameState.heat_changed.connect(_on_heat)
	GameState.toast.connect(show_toast)
	GameState.busted.connect(func(lost):
		Art.sfx(get_tree(), "bust")
		_screen_flash(Color(1.0, 0.15, 0.1, 0.55), 0.9)
		_waiting.clear()  # nothing that was still to be said matters now
		_end_milestone(_milestone_id)
		_flash_id += 1
		center_label.visible = false
		_flash(bust_text(lost), 3.0))
	GameState.player_downed.connect(func(_outcome):  # a bust too: the card game is over
		if _timing:
			_timing = false
			timing_panel.visible = false
			_timing_cb.call(false, false))
	GameState.milestone_reached.connect(show_milestone)  # "established" then opens results.gd's panel
	cash_label.text = "$%d" % GameState.cash  # a continued run starts with its cash
	_shown_cash = GameState.cash
	_last_cash = GameState.cash
	# A continued run starts with its heat: show it, without the level-up alert (#82).
	_last_level = GameState.heat_level()
	_on_heat(GameState.heat)

## Gives what depends on the width of the screen its room.
func _place_boxes() -> void:
	var w := get_viewport().get_visible_rect().size.x
	if w == _wide:
		return
	_wide = w
	var half := maxf(minf(PROMPT_W * 0.5, w * 0.5 - CORNERS), 200.0)
	prompt_label.offset_left = -half
	prompt_label.offset_right = half

## How wide the figures at the top right may get.
func column_width() -> float:
	return clampf(_wide * 0.5 - MIDDLE_W * 0.5 - 2.0 * EDGE, 240.0, COLUMN_W)

## The parts of the screen that are spoken for, for the titles in the street (ui/titles.gd).
func taken() -> Array:
	var out := [_back.get_global_rect()]
	for l: Label in [prompt_label, step_label]:
		if l.is_visible_in_tree() and l.text != "":
			var box := l.get_global_rect()
			var f := l.get_theme_font("font")
			var words := f.get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_CENTER, box.size.x if l.autowrap_mode != TextServer.AUTOWRAP_OFF else -1.0, l.get_theme_font_size("font_size"))
			out.append(Rect2(box.position.x + (box.size.x - words.x) * 0.5, box.position.y, words.x, words.y))
	# Bottom right: health and weapon, street rep, and at the wheel the speed and the car's condition.
	var corner := health_bar.get_global_rect()
	for c: Control in [weapon_label, rep_label, speed_label, car_bar]:
		if c.is_visible_in_tree():
			corner = corner.merge(c.get_global_rect())
	if health_bar.is_visible_in_tree():
		out.append(corner)
	for c: Control in [milestone_panel, center_label, timing_panel, spray_bar]:
		if c.is_visible_in_tree():
			out.append(c.get_global_rect())
	for c in toast_box.get_children():
		out.append((c as Control).get_global_rect())
	for n in get_tree().get_nodes_in_group("on_hud"):  # the arrow, the minimap
		if n is Control and n.is_visible_in_tree():
			out.append(n.words() if n.has_method("words") else n.get_global_rect())
	return out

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

## The banner after a bust (#67): what the cops took, with no "$0".
static func bust_text(lost: int) -> String:
	return "BUSTED\nThe cops took $%d" % lost if lost > 0 else "BUSTED\nYou had no cash on you"

var _cash_tween: Tween
var _shown_cash := 0

## The rep line above the health bar: level and progress to the next one.
func _on_rep(rep: int) -> void:
	rep_label.text = GameState.RepCatalog.readout(rep)

## The stash line under the cash, hidden at $0. The goal line counts it too.
func _on_stash(amount: int) -> void:
	stash_label.visible = amount > 0
	var down := STASH_ROW if amount > 0 else 0.0
	for c: Control in [heat_bar, heat_label]:
		var top: float = (HEAT_TOP if c == heat_bar else HEAT_LABEL_TOP) + down
		c.offset_bottom += top - c.offset_top
		c.offset_top = top
	_layout_column()
	stash_label.text = "STASH $%s" % _commas(amount)

## Cash changes count up or down to the new figure, with a pulse: green and a sound for
## money in, red for money out (#67).
func _on_cash(c: int) -> void:
	var gain := c > _last_cash
	if gain:
		Art.sfx(get_tree(), "cash")
	_last_cash = c
	if _cash_tween:
		_cash_tween.kill()
	cash_label.pivot_offset = cash_label.size * Vector2(1.0, 0.5)
	cash_label.add_theme_color_override("font_color", Color(0.75, 1.0, 0.6) if gain else Color(1.0, 0.4, 0.35))
	_cash_tween = create_tween()
	_cash_tween.tween_method(_show_cash, _shown_cash, c, 0.35)
	_cash_tween.parallel().tween_property(cash_label, "scale", Vector2(1.12, 1.12), 0.08)
	_cash_tween.tween_property(cash_label, "scale", Vector2.ONE, 0.2)
	_cash_tween.parallel().tween_callback(func(): cash_label.add_theme_color_override("font_color", CASH_COLOR)).set_delay(0.2)

func _show_cash(v: int) -> void:
	_shown_cash = v
	cash_label.text = "$%d" % v

const CASH_COLOR := Color(0.55, 0.95, 0.55)
var _flash_rect: ColorRect

## A full-screen colour that fades out over secs: a bust.
func _screen_flash(col: Color, secs: float) -> void:
	if _flash_rect == null:
		_flash_rect = ColorRect.new()
		_flash_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_flash_rect)
		move_child(_flash_rect, 0)
	_flash_rect.color = col
	var tw := create_tween()
	tw.tween_property(_flash_rect, "color:a", 0.0, secs).set_ease(Tween.EASE_OUT)

func _on_heat(h: float) -> void:
	heat_bar.value = h
	var lvl := GameState.heat_level()
	if lvl > _last_level:
		Art.sfx(get_tree(), "alert")
	elif lvl <= 1 and _last_level >= 2 and not GameState.just_busted() and not _player_down():
		show_toast("You lost them. Keep your head down and the heat fades.")  # #69
	_last_level = lvl
	_heat_fill.bg_color = HEAT_COLORS[lvl]
	heat_label.text = heat_text(lvl, GameState.heat_cooling())

func _player_down() -> bool:
	var who := get_tree().get_first_node_in_group("player") if is_inside_tree() else null
	return who != null and who.get("health") != null and who.health.is_down()

## The heat label: the level, and "cooling" once heat is fading on its own (#69).
static func heat_text(level: int, cooling: bool) -> String:
	return HEAT_NAMES[level] + ("  (cooling)" if cooling and level > 0 else "")

## No prompt while the game is paused: nothing in it can be done then, and it would show around the
## edge of the pause menu (#140).
func _notification(what: int) -> void:
	if prompt_label != null and what in [NOTIFICATION_PAUSED, NOTIFICATION_UNPAUSED]:
		prompt_label.visible = what == NOTIFICATION_UNPAUSED

func set_prompt(text: String) -> void:
	prompt_label.text = text

## The goal line: the next active milestone and its progress, in words (#68), such as
## "NEXT  Established: $1,540 / $2,000", or how many are done once they all are.
static func goal_text(reached: Array, snap: Dictionary) -> String:
	return MilestoneCatalog.hud_line(reached, snap)

## The milestone banner: a dark band edged in gold above the centre, with MILESTONE, the
## milestone's name in the display face and its line.
func _build_milestone_banner(display: Font) -> void:
	milestone_panel = PanelContainer.new()
	milestone_panel.add_theme_stylebox_override("panel", _band())
	milestone_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_anchor(milestone_panel, Control.PRESET_CENTER_TOP, Vector2(-MIDDLE_W * 0.5, MILESTONE_TOP), Vector2(MIDDLE_W, 0))
	add_child(milestone_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	milestone_panel.add_child(box)
	var kicker := Label.new()
	kicker.text = Strings.t("milestone_kicker")
	var bold := Art.font(true)
	if bold:
		kicker.add_theme_font_override("font", bold)
	kicker.add_theme_font_size_override("font_size", 15)
	kicker.add_theme_color_override("font_color", Color(1, 0.85, 0.45))
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(kicker)
	_milestone_title = Label.new()
	if display:
		_milestone_title.add_theme_font_override("font", display)
	_milestone_title.add_theme_font_size_override("font_size", 54 if display else 36)
	_milestone_title.add_theme_color_override("font_color", Color(0.96, 0.93, 0.86))
	_milestone_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_milestone_title)
	_milestone_desc = Label.new()
	_milestone_desc.add_theme_font_size_override("font_size", 19)
	_milestone_desc.add_theme_color_override("font_color", Color(0.9, 0.9, 0.85))
	_milestone_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_milestone_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_milestone_desc.custom_minimum_size = Vector2(MIDDLE_W - 80.0, 0)
	box.add_child(_milestone_desc)
	milestone_panel.visible = false

## The dark band edged in gold that the banners stand on.
static func _band() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.04, 0.05, 0.84)
	sb.border_color = Color(1, 0.85, 0.45)
	sb.border_width_top = 3
	sb.border_width_bottom = 3
	sb.content_margin_left = 40
	sb.content_margin_right = 40
	sb.content_margin_top = 8
	sb.content_margin_bottom = 10
	return sb

## Shows a milestone's banner for `secs`, with a toast and the goal sound. GameState
## fires milestone_reached once per milestone, and never for one a save already had.
func show_milestone(id: String, secs := MILESTONE_SECS) -> void:
	var m := MilestoneCatalog.by_id(id)
	if m.is_empty():
		return
	milestone_log.append(id)
	if is_inside_tree():
		Art.sfx(get_tree(), "goal")
	show_toast(Strings.t("milestone_toast") % m.title)
	_in_turn(_raise_milestone.bind(m, secs))

## One banner at a time: this one now, or after those before it.
func _in_turn(show_it: Callable) -> void:
	if milestone_panel.visible or center_label.visible:
		_waiting.append(show_it)
	else:
		show_it.call()

func _next_banner() -> void:
	if not _waiting.is_empty() and not milestone_panel.visible and not center_label.visible:
		_waiting.pop_front().call()

func _raise_milestone(m: Dictionary, secs: float) -> void:
	_milestone_title.text = String(m.title).to_upper()
	_milestone_desc.text = m.desc
	milestone_panel.visible = true
	step_label.visible = false
	_milestone_id += 1
	if is_inside_tree():
		get_tree().create_timer(secs, false).timeout.connect(_end_milestone.bind(_milestone_id))

func _end_milestone(id: int) -> void:
	if id == _milestone_id and milestone_panel.visible:
		milestone_panel.visible = false
		_next_banner()

static func _commas(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out

## The crew's gates, n = Vector2i(tagged, total). Hidden when the run has no gates.
func _show_tags(n: Vector2i) -> void:
	tags_label.visible = n.y > 0
	if tags_label.visible:
		tags_label.text = "%s TAGS  %d/%d" % [Graffiti.CREW, n.x, n.y]

## Stacks the right-hand column under the heat: the goal, the job's objective, then
## the tags, each only while it has something to say.
func _layout_column() -> void:
	var top := 128.0 + (STASH_ROW if stash_label.visible else 0.0)
	for l in [goal_label, job_label, tags_label]:
		if not l.visible:
			continue
		if l.offset_top != top:
			var h: float = l.offset_bottom - l.offset_top
			l.offset_top = top
			l.offset_bottom = top + h
		top += 30.0 if l == job_label else 26.0
	var wide := 260.0 - EDGE
	for l: Label in [heat_label, goal_label, job_label, tags_label]:
		if l.visible:
			wide = maxf(wide, l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x)
	_back.offset_left = -wide - EDGE - 10.0
	_back.offset_right = -EDGE + 10.0
	_back.offset_top = 10.0
	_back.offset_bottom = top + 4.0

## The job's line: its objective (from the runner), with the clock for a timed job.
func _show_job() -> void:
	var job: Dictionary = GameState.job
	job_label.visible = not job.is_empty()
	if not job_label.visible:
		return
	var runner = get_tree().get_first_node_in_group("job_runner") if is_inside_tree() else null
	var left := float(job.get("left", -1.0))
	Fit.say(job_label, job_text(runner.objective() if runner != null else "", left), 20, column_width())
	# Red for the last 10 seconds.
	job_label.add_theme_color_override("font_color", Color(1, 0.35, 0.25) if left >= 0.0 and left < 10.0 else Color(1, 0.85, 0.45))

## The objective line: "GET THE PACKAGE TO THE DROP-OFF  0:42", or with no clock just
## the objective (or "JOB" when there is none to show).
static func job_text(objective: String, left: float) -> String:
	var what := objective.to_upper() if objective != "" else "JOB"
	if left < 0.0:
		return what
	var secs := maxi(int(left), 0)
	return "%s  %d:%02d" % [what, secs / 60, secs % 60]

## Shows how far a tag has got, 0 to 1, or hides the bar for anything below 0.
func set_spray(frac: float) -> void:
	spray_bar.visible = frac >= 0.0
	spray_bar.value = clampf(frac, 0.0, 1.0)

const MAX_TOASTS := 4
const TOAST_SECS := 3.0
const TOAST_W := 500.0  # no message is wider: clear of whoever stands in the middle of the screen
const BANNER_END := 300.0  # nor do they reach up to the banners: from the top of the screen
var toast_log: Array[String] = []  # the last 20 toasts shown, for checks that a notice came up
var _last_toast := ""
var _last_toast_t := -10.0

## Shows a line for `secs`. One that stays longer than usual is there to be read, so a
## burst of others doesn't push it out.
func show_toast(text: String, secs := TOAST_SECS) -> void:
	# Don't stack the same message twice in a row (two cops arriving, say).
	var now := Time.get_ticks_msec() / 1000.0
	if text == _last_toast and now - _last_toast_t < 4.0:
		return
	_last_toast = text
	_last_toast_t = now
	toast_log.append(text)
	if toast_log.size() > 20:
		toast_log.pop_front()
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
	# A long one goes on in the next line instead of off the screen.
	if l.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 20.0 > TOAST_W:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = TOAST_W
	# At most MAX_TOASTS at once, so a burst never runs off the bottom of the screen
	# (#84): the oldest goes first.
	var live := toast_box.get_children().filter(func(c): return not c.is_queued_for_deletion())
	# A label knows how tall it is only once it is laid out: worked out here.
	l.set_meta("tall", l.get_theme_font("font").get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, TOAST_W - 20.0, 22).y + 16.0)
	var tall := func() -> float: return live.reduce(func(sum, c): return sum + c.get_meta("tall"), l.get_meta("tall"))
	var room := maxf((get_viewport().get_visible_rect().size.y if is_inside_tree() else 900.0) - TOAST_BOTTOM - BANNER_END, 100.0)
	while live.size() >= MAX_TOASTS or (not live.is_empty() and tall.call() > room):
		var short := live.filter(func(c): return not c.has_meta("long"))
		var oldest: Control = short[0] if not short.is_empty() else live[0]
		live.erase(oldest)
		oldest.queue_free()
	if secs > TOAST_SECS:
		l.set_meta("long", true)
	toast_box.add_child(l)
	var tw := create_tween()
	tw.tween_interval(secs)
	tw.tween_property(l, "modulate:a", 0.0, 0.8)
	tw.tween_callback(l.queue_free)

var _flash_id := 0  # the latest banner; an older banner's timer leaves a newer one up

## A centre-screen banner for a moment (a zone taken, say), as the rep level-up shows.
func banner(text: String, secs := 2.5) -> void:
	_flash(text, secs)

func _flash(text: String, secs: float) -> void:
	_in_turn(_raise.bind(text, secs))

func _raise(text: String, secs: float) -> void:
	_flash_id += 1
	if Art.display_font():  # two lines still end over the player's head
		center_label.add_theme_font_size_override("font_size", BANNER_SIZE if not "\n" in text else 54)
	step_label.visible = false
	var id := _flash_id
	center_label.text = text
	var wide := center_label.get_combined_minimum_size().x  # as wide as its words, in the middle
	center_label.offset_left = -wide * 0.5
	center_label.offset_right = wide * 0.5
	center_label.offset_bottom = center_label.offset_top
	center_label.visible = true
	# A connection, not an await: a New run frees the HUD while the timer still runs,
	# and a connection to a freed node simply goes away.
	get_tree().create_timer(secs, false).timeout.connect(_end_flash.bind(id))  # not while paused, unseen

func _end_flash(id: int) -> void:
	if id == _flash_id and center_label.visible:
		center_label.visible = false
		_next_banner()

func _build_timing() -> void:
	timing_panel = Panel.new()
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.05, 0.05, 0.06, 0.85)
	psb.set_corner_radius_all(4)
	timing_panel.add_theme_stylebox_override("panel", psb)
	_anchor(timing_panel, Control.PRESET_CENTER_BOTTOM, Vector2(-260, -130), Vector2(520, 70))  # below the player's feet; no prompt is up meanwhile
	add_child(timing_panel)
	var bg := ColorRect.new()
	bg.color = Color(0.1, 0.1, 0.1)
	bg.position = Vector2(10, 30)
	bg.size = Vector2(500, 28)
	timing_panel.add_child(bg)
	_zone = ColorRect.new()
	_zone.color = Color(0.2, 0.7, 0.3)
	_zone.size = Vector2(ZONE_WIDTH, 28)
	bg.add_child(_zone)
	_perfect = ColorRect.new()
	_perfect.color = Color(0.95, 0.85, 0.2)
	_perfect.size = Vector2(PERFECT_WIDTH, 28)
	_zone.add_child(_perfect)
	_perfect.position.x = (ZONE_WIDTH - PERFECT_WIDTH) / 2
	# Mark the perfect band by shape as well as colour: dark edges inside the bar
	# and white ticks under it, so it reads in greyscale and for colour-blind players.
	for x in [0.0, PERFECT_WIDTH - 2.0]:
		var edge := ColorRect.new()
		edge.color = Color(0.05, 0.05, 0.05)
		edge.position = Vector2(x, 0)
		edge.size = Vector2(2, 28)
		_perfect.add_child(edge)
	for x in [-1.0, PERFECT_WIDTH - 2.0]:
		var tick := ColorRect.new()
		tick.color = Color.WHITE
		tick.position = Vector2(x, 31)
		tick.size = Vector2(3, 8)
		_perfect.add_child(tick)
	_needle = ColorRect.new()
	_needle.color = Color.WHITE
	_needle.size = Vector2(4, 36)
	_needle.position.y = -4
	bg.add_child(_needle)
	var t := Label.new()
	_timing_label = t
	_set_timing_text()
	t.position = Vector2(10, 4)
	timing_panel.add_child(t)
	timing_panel.visible = false

func start_timing(cb: Callable) -> void:
	_timing_cb = cb
	Art.sfx(get_tree(), "click")
	_t = 0.0
	setup_round(Settings.get_value("card_assist"))
	_set_timing_text()
	timing_panel.visible = true
	_timing = true

## Picks the needle speed and the zone for one round; assist slows and widens them.
func setup_round(assist: bool) -> void:
	_speed = randf_range(1.1, 1.7) * (ASSIST_SPEED if assist else 1.0)
	var w := ZONE_WIDTH * (ASSIST_ZONE if assist else 1.0)
	_zone.size.x = w
	_perfect.position.x = (w - PERFECT_WIDTH) / 2
	_zone.position.x = randf_range(140, 480 - w)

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

## Points the health bar and weapon line at the player's Health and Inventory.
## The speed (MPH) and the car's condition while driving; hidden on foot (car null).
## The bar turns amber once the car smokes and red near a wreck.
func set_vehicle(car) -> void:
	var on: bool = car != null and is_instance_valid(car)
	speed_label.visible = on
	car_bar.visible = on
	if not on:
		return
	var body = car.get("body")
	var flats: int = body.flats() if body != null else 0
	speed_label.text = speed_text(car.speed) if flats == 0 else "%s   %s" % ["FLAT" if flats == 1 else "%d FLATS" % flats, speed_text(car.speed)]
	if flats != _flats_shown:
		_flats_shown = flats
		speed_label.add_theme_color_override("font_color", SPEED_INK if flats == 0 else FLAT_INK)
	car_bar.value = car.health
	_car_fill.bg_color = car_color(car.health, car.SMOKE_AT)

## "34 MPH" for a speed in m/s, either way round.
static func speed_text(mps: float) -> String:
	return "%d MPH" % roundi(absf(mps) * 2.23694)

## The car bar's colour: grey while sound, amber once smoking, red when nearly wrecked.
static func car_color(hp: float, smoke_at: float) -> Color:
	if hp < smoke_at * 0.4:
		return Color(0.9, 0.25, 0.15)
	if hp < smoke_at:
		return Color(0.95, 0.65, 0.15)
	return Color(0.75, 0.78, 0.82)

func bind_player(inv, hp_node) -> void:
	inventory = inv
	health = hp_node

func _process(delta: float) -> void:
	_place_boxes()
	if inventory != null:
		weapon_label.text = inventory.readout()
	if health != null and is_instance_valid(health):
		health_bar.max_value = health.max_hp
		health_bar.value = health.hp
	_show_job()
	_show_tags(Graffiti.tally(get_tree()))
	Fit.say(goal_label, goal_text(GameState.milestones, MilestoneCatalog.snapshot(GameState)), 17, column_width())
	goal_label.add_theme_color_override("font_color", Color(0.6, 0.95, 0.6) if MilestoneCatalog.next_active(GameState.milestones).is_empty() else Color(0.9, 0.9, 0.82))
	_layout_column()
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

## The goal and the controls, for the pause menu to show.
func set_info(text: String) -> void:
	_info_text = text

## The same, for the current input device.
func info_text() -> String:
	return _info_text.replace("{controls}", Controls.hint())

## The one line that says what to do next in the first minutes (ui/first_steps.gd), "" for none.
## A milestone's banner takes its place while it is up.
func show_step(text: String) -> void:
	step_label.text = text
	step_label.visible = text != "" and not milestone_panel.visible and not center_label.visible

func _set_timing_text() -> void:
	_timing_label.text = TIMING_TEXT % Controls.use_key()

## Follows the device in use, so hints name the buttons the player is holding.
func _input(event: InputEvent) -> void:
	if Controls.note(event):
		device_changed()

## Rewords the hints for the device now in use (the pause menu calls this while paused).
func device_changed() -> void:
	_set_timing_text()
