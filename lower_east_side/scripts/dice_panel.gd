extends PanelContainer
## The street dice panel on the HUD: pick a stake, roll, and watch the game play
## out one roll at a time. street_dice.gd opens it and gets the result back:
## {"stake": n, "win": bool}, or {} if the player walked away, was busted or went down.

const Controls := preload("res://scripts/controls.gd")
const KeyBindings := preload("res://scripts/key_bindings.gd")
const DiceRules := preload("res://scripts/dice_rules.gd")

signal rolled(pair: Array)  # a throw begins, and this is how it will land

const TUMBLE_SECS := 1.15  # picked up, thrown, tumbling (street_dice.gd shows it)...
const ROLL_SECS := 2.0     # ...then there to see until the next roll
const DONE_SECS := 1.6     # the result stays up this long
const WIDE := 330.0

var stakes: Array = []
var stake_i := 0
var game := {}  # the decided game, once rolled
var state := "stake"  # stake, rolling, done, closed
var roll := func() -> int: return randi_range(1, 6)  # tests swap in fixed dice
var hold := Callable()  # true while the player isn't down at the dice yet: the throw waits
var _told := false
var _cb: Callable
var _i := 0  # the roll being shown
var _t := 0.0
var _opened_frame := -1
var _faces: Array[Label] = []
var _line: Label
var _help: Label

func start(stake_options: Array, cb: Callable) -> void:
	stakes = stake_options
	stake_i = 0
	_cb = cb
	_opened_frame = Engine.get_process_frames()
	_build()
	_refresh()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	GameState.player_downed.connect(_on_downed)  # a bust too

func _build() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.06, 0.88)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(14)
	add_theme_stylebox_override("panel", sb)
	# At the right edge, half way up: the player and the dice are in the middle.
	set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	offset_left = -16 - WIDE
	offset_right = -16
	offset_top = -100
	offset_bottom = 90
	add_to_group("on_hud")
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	var title := Label.new()
	title.text = "STREET DICE"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(1, 0.9, 0.6))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	for i in 2:
		var die := PanelContainer.new()
		var dsb := StyleBoxFlat.new()
		dsb.bg_color = Color(0.93, 0.92, 0.88)
		dsb.set_corner_radius_all(6)
		die.add_theme_stylebox_override("panel", dsb)
		die.custom_minimum_size = Vector2(52, 52)
		var face := Label.new()
		face.add_theme_font_size_override("font_size", 32)
		face.add_theme_color_override("font_color", Color(0.08, 0.08, 0.08))
		face.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		face.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		die.add_child(face)
		row.add_child(die)
		_faces.append(face)
	_line = Label.new()
	_line.add_theme_font_size_override("font_size", 20)
	_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_line.custom_minimum_size.y = 58  # two lines: the panel doesn't jump
	_line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_child(_line)
	_help = Label.new()
	_help.add_theme_font_size_override("font_size", 15)
	_help.add_theme_color_override("font_color", Color(0.75, 0.75, 0.72))
	_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_help)

func stake() -> int:
	return stakes[stake_i]

## Steps the stake up or down through what the player can cover.
func change(step: int) -> void:
	if state != "stake":
		return
	stake_i = clampi(stake_i + step, 0, stakes.size() - 1)
	_refresh()

func roll_dice() -> void:
	if state != "stake":
		return
	game = DiceRules.shoot(roll)
	state = "rolling"
	_i = 0
	_t = 0.0
	if is_inside_tree():
		Art.sfx(get_tree(), "click")
	_refresh()

func walk_away() -> void:
	if state == "stake":
		_finish({})

func _refresh() -> void:
	if state == "stake":
		for f in _faces:
			f.text = "?"
		var lower := "<  " if stake_i > 0 else "   "
		var higher := "  >" if stake_i < stakes.size() - 1 else "   "
		_line.text = "%sStake $%d%s" % [lower, stake(), higher]
		_help.text = help_text()
	else:
		_help.text = "7 or 11 wins. 2, 3 or 12 loses. Anything else is the point."

## The keys for the stake screen, for the device in use.
static func help_text() -> String:
	if Controls.using_pad:
		return "D-pad left/right: stake   X: roll   D-pad down: walk away"
	return "%s/%s: stake   %s: roll   %s: walk away" % [KeyBindings.key_name("move_left"),
		KeyBindings.key_name("move_right"), KeyBindings.key_name("interact"), KeyBindings.key_name("move_back")]

func _process(delta: float) -> void:
	if state == "stake":
		# Not on the frame that opened the panel: that frame's Use press opened it.
		if Engine.get_process_frames() == _opened_frame:
			return
		if Input.is_action_just_pressed("interact"):
			roll_dice()
		elif Input.is_action_just_pressed("move_left") or Input.is_action_just_pressed("ui_left"):
			change(-1)
		elif Input.is_action_just_pressed("move_right") or Input.is_action_just_pressed("ui_right"):
			change(1)
		elif Input.is_action_just_pressed("move_back") or Input.is_action_just_pressed("ui_down"):
			walk_away()
		return
	advance(delta)

## Plays the decided game forward by delta seconds.
func advance(delta: float) -> void:
	if state == "rolling" and not _told:
		if hold.is_valid() and hold.call():
			return
		_told = true
		rolled.emit(game.rolls[_i])
	_t += delta
	if state == "rolling":
		var pair: Array = game.rolls[_i]
		if _t < TUMBLE_SECS:
			for f in _faces:
				f.text = str(randi_range(1, 6))
			return
		_faces[0].text = str(pair[0])
		_faces[1].text = str(pair[1])
		_line.text = DiceRules.roll_text(game, _i, stake())
		if _t < ROLL_SECS:
			return
		_t = 0.0
		if _i < game.rolls.size() - 1:
			_i += 1
			_told = false
		else:
			state = "done"
	elif state == "done" and _t >= DONE_SECS:
		_finish({"stake": stake(), "win": game.win})

func _on_downed(_outcome: StringName) -> void:
	_finish({})  # that ends the game; no stake changes hands

func _finish(result: Dictionary) -> void:
	if state == "closed":
		return
	state = "closed"
	if is_inside_tree():
		queue_free()
	_cb.call(result)
