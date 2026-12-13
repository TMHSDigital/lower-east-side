extends Interactable
## Street dice: a crew shooting craps against a wall. Pick a stake, roll the come-out,
## then keep rolling for the point. Rules live in dice_rules.gd.

const Controls := preload("res://scripts/controls.gd")
const Rules := preload("res://scripts/dice_rules.gd")
const COOLDOWN := 4.0
const HEAT_ROUND := 4.0  # a crowd shouting over dice draws some attention either way
const HEAT_BIG_WIN := 6.0  # on top, for taking $100 off the crew
const HEAT_STREAK := 8.0  # on top, for a third win in a row
const BET_TIMEOUT := 20.0  # walk away if nothing is picked

var roller := Rules.Roller.new()
var tumble_secs := 0.6  # how long the dice tumble before they land (the autotest shortens it)

var _cooldown := 0.0
var _state := "off"  # off, bet, rolling, point
var _stake_i := 0
var _point := 0
var _streak := 0
var _player
var _opened_frame := -1
var _idle := 0.0

var _dice3d: Array = []  # two Node3D dice on the cardboard
var _ui: CanvasLayer
var _faces: Array = []  # two DieFace controls
var _stake_label: Label
var _status_label: Label
var _hint_label: Label

func _ready() -> void:
	setup("STREET DICE", Color(0.6, 0.45, 0.25), Vector3(1.2, 0.3, 1.2))
	marker.visible = false
	var scene := Art.dice_spot()
	add_child(scene)
	_dice3d = scene.get_meta("dice")
	var crew := [
		[{"Azul": Color(0.12, 0.12, 0.13), "Blanco": Color(0.7, 0.15, 0.12), "Negro": Color(0.08, 0.08, 0.09)}, Vector3(-0.9, 0, -0.35), 0.9],
		[{"Azul": Color(0.25, 0.3, 0.45), "Blanco": Color(0.85, 0.85, 0.8), "Negro": Color(0.15, 0.1, 0.08)}, Vector3(0.95, 0, -0.25), -0.8],
		[{"Azul": Color(0.35, 0.28, 0.18), "Blanco": Color(0.2, 0.45, 0.3), "Negro": Color(0.05, 0.05, 0.05)}, Vector3(0.1, 0, -1.0), 0.0],
	]
	for c in crew:
		var guy := Art.person(c[0], randf_range(1.72, 1.86))
		if guy:
			guy.position = c[1]
			guy.rotation.y = c[2]  # facing in toward the dice
			add_child(guy)
			Art.animate(guy, false, randf_range(0.8, 1.1))
	_build_ui()
	GameState.busted.connect(_on_bust)

func prompt(_player_node) -> String:
	if _state != "off":
		return ""
	if _cooldown > 0.0:
		return "The crew is passing the dice..."
	if GameState.heat_level() >= 2:
		return "Too hot to shoot dice with cops around"
	if Rules.affordable(GameState.cash).is_empty():
		return "Need $%d to get in the game" % Rules.STAKES[0]
	return "%s: Shoot dice" % Controls.use_key()

func can_start() -> bool:
	return _state == "off" and _cooldown <= 0.0 and GameState.heat_level() < 2 \
		and not Rules.affordable(GameState.cash).is_empty()

func use(player) -> void:
	if not can_start():
		return
	_player = player
	player.frozen = true
	_state = "bet"
	_point = 0
	_idle = 0.0
	_opened_frame = Engine.get_process_frames()  # the press that opened the game isn't a roll
	var can := Rules.affordable(GameState.cash)
	_stake_i = clampi(_stake_i, 0, can.size() - 1)
	for f in _faces:
		f.value = 0
	_status_label.text = "Come-out roll. 7 or 11 wins, 2, 3 or 12 loses."
	_refresh()
	_ui.visible = true
	Art.play(get_tree(), "click")

func stake() -> int:
	return Rules.STAKES[_stake_i]

func state() -> String:
	return _state

func choose_stake(step: int) -> void:
	if _state != "bet":
		return
	var can := Rules.affordable(GameState.cash)
	_stake_i = clampi(_stake_i + step, 0, can.size() - 1)
	_refresh()

func walk_away() -> void:
	if _state != "bet":
		return  # once the point is on, you shoot it out
	_close()

## Rolls once. Awaitable: returns after the dice land and the roll is settled.
func roll() -> void:
	if _state != "bet" and _state != "point":
		return
	if _state == "bet" and GameState.cash < stake():
		return
	var before := _point
	_state = "rolling"
	_idle = 0.0
	Art.play(get_tree(), "click")
	var r: Array = roller.roll()
	await _tumble(r)
	if _state != "rolling":
		return  # a bust ended the round while the dice were in the air
	var total: int = r[0] + r[1]
	var out := Rules.resolve(before, total)
	_point = out.point
	_status_label.text = Rules.describe(before, total, out)
	if out.result == Rules.WIN or out.result == Rules.LOSE:
		_settle(out.result)
	else:
		_state = "point"
		_refresh()

func _settle(result: String) -> void:
	var amount := Rules.payout(stake(), result)
	var heat := HEAT_ROUND
	if result == Rules.WIN:
		_streak += 1
		if stake() >= 100:
			heat += HEAT_BIG_WIN
		if _streak >= 3:
			heat += HEAT_STREAK
			GameState.toast.emit("The crew is getting loud about your streak.")
		GameState.add_cash(amount, "won at dice")
	else:
		_streak = 0
		Art.play(get_tree(), "alert")
		GameState.add_cash(amount, "lost at dice")
	GameState.add_heat(heat)
	_cooldown = COOLDOWN
	_state = "off"
	_hint_label.text = ""
	_stake_label.text = ""
	get_tree().create_timer(1.6).timeout.connect(func():
		if _state == "off":
			_ui.visible = false)
	_unfreeze()

func _close() -> void:
	_state = "off"
	_ui.visible = false
	_unfreeze()

func _unfreeze() -> void:
	if _player:
		_player.frozen = false

func _on_bust(_lost: int) -> void:
	# The bust already took its cut; the round on the ground is simply over.
	if _state != "off":
		_streak = 0
		_cooldown = COOLDOWN
		_close()

func _tumble(r: Array) -> void:
	var t := 0.0
	while t < tumble_secs:
		for i in 2:
			_faces[i].value = randi_range(1, 6)
			if i < _dice3d.size():
				_dice3d[i].rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		await get_tree().create_timer(0.07).timeout
		t += 0.07
	for i in 2:
		_faces[i].value = r[i]
		if i < _dice3d.size():
			Art.show_die(_dice3d[i], r[i])

func _refresh() -> void:
	var can := Rules.affordable(GameState.cash)
	if _state == "bet":
		var parts := []
		for i in Rules.STAKES.size():
			var s: int = Rules.STAKES[i]
			if i >= can.size():
				parts.append("  ($%d)  " % s)  # can't cover it
			elif i == _stake_i:
				parts.append("[ $%d ]" % s)
			else:
				parts.append("  $%d  " % s)
		_stake_label.text = " ".join(parts)
		if Controls.using_pad:
			_hint_label.text = "D-pad left/right stake   X roll   B walk away"
		else:
			_hint_label.text = "A/D stake   E roll   S walk away"
	elif _state == "point":
		_stake_label.text = "$%d riding on it" % stake()
		_hint_label.text = "%s roll for the %d. A 7 loses." % [Controls.use_key(), _point]

func _unhandled_input(event: InputEvent) -> void:
	if _state == "off" or _state == "rolling":
		return
	if Engine.get_process_frames() == _opened_frame:
		return
	var handled := true
	if event.is_action_pressed("interact"):
		roll()
	elif _state == "bet" and event.is_action_pressed("move_left"):
		choose_stake(-1)
	elif _state == "bet" and event.is_action_pressed("move_right"):
		choose_stake(1)
	elif _state == "bet" and (event.is_action_pressed("move_back") or _is_pad_back(event)):
		walk_away()
	else:
		handled = false
	if handled:
		_idle = 0.0
		get_viewport().set_input_as_handled()

func _is_pad_back(event: InputEvent) -> bool:
	return event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B

func _process(delta: float) -> void:
	_cooldown = max(_cooldown - delta, 0.0)
	if _state == "bet":
		_idle += delta
		if _idle > BET_TIMEOUT:
			walk_away()

# ---------------------------------------------------------------- HUD panel

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 5
	_ui.visible = false
	add_child(_ui)
	var panel := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.06, 0.88)
	sb.set_corner_radius_all(4)
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	panel.offset_left = -260
	panel.offset_right = 260
	panel.offset_top = -330
	panel.offset_bottom = -150
	_ui.add_child(panel)
	var title := Label.new()
	title.text = "STREET DICE"
	var display := Art.display_font()
	if display:
		title.add_theme_font_override("font", display)
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color(1, 0.9, 0.6))
	title.position = Vector2(16, 6)
	panel.add_child(title)
	for i in 2:
		var f := DieFace.new()
		f.position = Vector2(330 + i * 84, 14)
		f.size = Vector2(70, 70)
		panel.add_child(f)
		_faces.append(f)
	_status_label = _line(panel, Vector2(16, 92), 20, Color.WHITE)
	_stake_label = _line(panel, Vector2(16, 122), 20, Color(0.6, 0.95, 0.6))
	_hint_label = _line(panel, Vector2(16, 150), 16, Color(0.8, 0.8, 0.78))

func _line(parent: Control, pos: Vector2, size: int, color: Color) -> Label:
	var l := Label.new()
	l.position = pos
	l.size = Vector2(490, 26)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.clip_text = true
	parent.add_child(l)
	return l


## One die face drawn with pips. value 0 shows a blank die.
class DieFace:
	extends Control
	var value := 0:
		set(v):
			value = v
			queue_redraw()

	const SPOTS := {
		1: [Vector2(0.5, 0.5)],
		2: [Vector2(0.25, 0.25), Vector2(0.75, 0.75)],
		3: [Vector2(0.25, 0.25), Vector2(0.5, 0.5), Vector2(0.75, 0.75)],
		4: [Vector2(0.25, 0.25), Vector2(0.75, 0.25), Vector2(0.25, 0.75), Vector2(0.75, 0.75)],
		5: [Vector2(0.25, 0.25), Vector2(0.75, 0.25), Vector2(0.5, 0.5), Vector2(0.25, 0.75), Vector2(0.75, 0.75)],
		6: [Vector2(0.25, 0.22), Vector2(0.75, 0.22), Vector2(0.25, 0.5), Vector2(0.75, 0.5), Vector2(0.25, 0.78), Vector2(0.75, 0.78)],
	}

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.94, 0.93, 0.9))
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.2, 0.2, 0.2), false, 2.0)
		for p in SPOTS.get(value, []):
			draw_circle(p * size, size.x * 0.085, Color(0.08, 0.08, 0.1))
