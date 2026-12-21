extends CanvasLayer
## Results screen shown a moment after the goal: time, cash, busts, the best
## time and how the run was played (cars, goods, card hands, deliveries, wallets, tags), with "Keep playing" and "New run". Pauses the game while it is up.

const BusinessCatalog := preload("res://scripts/catalog/businesses.gd")
const Settings := preload("res://scripts/settings.gd")
const QuietRun := preload("res://scripts/quiet_run.gd")
const DELAY := 2.5  # seconds of the goal banner before this opens

var record := true  # false in the autotest and screenshot runs, so they don't set best times
var body: Label
var _keep: Button

func _ready() -> void:
	layer = 11
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("results")
	_build()
	visible = false
	# A connection rather than an await, so a New run that frees this screen during
	# the delay drops it cleanly.
	GameState.goal_reached.connect(func(): get_tree().create_timer(DELAY, false).timeout.connect(open))

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.06, 0.92)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(480, 0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	var title := Label.new()
	title.text = "YOU'RE ESTABLISHED"
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color(1, 0.9, 0.6))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var display := Art.display_font()
	if display:
		title.add_theme_font_override("font", display)
	box.add_child(title)
	body = Label.new()
	body.add_theme_font_size_override("font_size", 24)
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(body)
	_keep = _button(box, "Keep playing", close)
	_button(box, "New run", func():
		visible = false
		GameState.new_run())

func _button(box: Container, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(action)
	box.add_child(b)
	return b

static func clock(secs: float) -> String:
	var s := int(secs)
	return "%d:%02d" % [s / 60, s % 60]

## Builds the results text; records a new best time when allowed.
func summary() -> String:
	var secs := GameState.elapsed
	var best: float = Settings.best_time()
	var new_best := best <= 0.0 or secs < best
	if new_best and record:
		Settings.set_best_time(secs)
	var best_text := "%s  (new best!)" % clock(secs) if new_best else clock(best)
	var owned: Array = GameState.owned.keys().map(func(n: String): return BusinessCatalog.by_id(n).get("name", n).capitalize())
	return "Time  %s\nBest  %s\nCash  $%d\nBusts  %d\nRep  level %d\nOwned  %s\n\nCars hit  %d\nGoods sold  %d\nCard hands  %d won, %d lost\nDeliveries  %d\nWallets lifted  %d\nTags sprayed  %s" % [
		clock(secs), best_text, GameState.cash, GameState.busts, GameState.rep_level(), ", ".join(owned) if not owned.is_empty() else "none",
		GameState.cars_hit, GameState.goods_sold, GameState.hands_won, GameState.hands_lost, GameState.deliveries, GameState.wallets,
		tags_text()]

## "3 of 10" while the run has tag spots, or just the count without them.
func tags_text() -> String:
	var total := get_tree().get_nodes_in_group("tag_spots").size() if is_inside_tree() else 0
	return "%d of %d" % [GameState.tags.size(), total] if total > 0 else str(GameState.tags.size())

func open() -> void:
	# The pause menu may be up; take over from it.
	for menu in get_tree().get_nodes_in_group("pause_menu"):
		menu.visible = false
	body.text = summary()
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_keep.grab_focus.call_deferred()

func close() -> void:
	visible = false
	get_tree().paused = false
	if QuietRun.may_capture_mouse():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
