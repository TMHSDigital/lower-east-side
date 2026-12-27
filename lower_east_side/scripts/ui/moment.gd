extends CanvasLayer
## The moment a business becomes yours: the street holds its breath, the camera drifts in on the
## storefront, and the name goes up in big letters. It lasts a few seconds and any key or button
## ends it. main.gd plays it on a normal launch only; tests and benchmarks go straight on.

const Strings := preload("res://scripts/ui/strings.gd")
const SECS := 5.0
const SKIP_AFTER := 0.6  # the press that bought the place mustn't end it
const FROM := Vector3(-3.4, 1.5, 8.4)  # from the storefront: across, up, out to the street...
const TO := Vector3(-1.6, 1.7, 6.6)  # ...and where the drift ends
const LOOK := Vector3(-0.6, 2.0, -0.4)
const BAR := 0.11  # the black bands, as a share of the height
const GOLD := Color(1, 0.85, 0.45)

var _cam: Camera3D
var _front: Node3D
var _before: Camera3D
var _t := 0.0
var _away := false  # the window lost the focus meanwhile
var _hud: CanvasLayer
var _shown := true
var _labels: Array[Label3D] = []

static func play(host: Node3D, front: Node3D, hud: CanvasLayer) -> CanvasLayer:
	var m: CanvasLayer = load("res://scripts/ui/moment.gd").new()
	m._front = front
	m._hud = hud
	host.add_child(m)
	return m

func _ready() -> void:
	layer = 8
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("moment")
	_before = get_viewport().get_camera_3d()
	_cam = Camera3D.new()
	_cam.fov = 52.0
	_cam.far = 1500.0
	_cam.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_cam)
	_cam.current = true
	for n in get_tree().get_nodes_in_group("businesses"):  # its floating words would hang in the picture
		if n.label != null and n.label.visible:
			n.label.visible = false
			_labels.append(n.label)
	_shown = _hud.visible
	_hud.visible = false
	get_tree().paused = true
	for bottom in [false, true]:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.anchor_right = 1.0
		bar.anchor_top = 1.0 - BAR if bottom else 0.0
		bar.anchor_bottom = 1.0 if bottom else BAR
		add_child(bar)
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	col.anchor_top = 1.0 - BAR
	col.anchor_bottom = 1.0 - BAR
	col.offset_left = 96
	col.offset_bottom = -24
	col.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(col)
	for l in [[String(_front.business_name).to_upper(), 104, Color(0.96, 0.93, 0.86), Art.display_font()],
			[Strings.t("moment_yours") % _front.income_per_minute(), 26, GOLD, Art.font(true)]]:
		var line := Label.new()
		line.text = l[0]
		line.add_theme_font_size_override("font_size", l[1])
		line.add_theme_color_override("font_color", l[2])
		line.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
		line.add_theme_constant_override("outline_size", 8)
		if l[3]:
			line.add_theme_font_override("font", l[3])
		col.add_child(line)
	Art.sfx(get_tree(), "goal")
	_place()

func _place() -> void:
	var k := smoothstep(0.0, 1.0, _t / SECS)
	_cam.look_at_from_position(_front.to_global(FROM.lerp(TO, k)), _front.to_global(LOOK), Vector3.UP)

func _process(delta: float) -> void:
	if is_queued_for_deletion():
		return
	_t += delta
	_place()
	if _t >= SECS:
		finish()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_away = true
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_away = false

func finish() -> void:
	if is_queued_for_deletion():
		return
	get_tree().paused = false
	_hud.visible = _shown
	for l in _labels:
		if is_instance_valid(l):
			l.visible = true
	if is_instance_valid(_before):
		_before.current = true
	queue_free()
	if _away:  # nobody is there to play on: the pause menu couldn't open while this was up
		get_tree().call_group("pause_menu", "left_alone")

func _input(event: InputEvent) -> void:
	if (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton) and event.pressed:
		get_viewport().set_input_as_handled()
		if _t > SKIP_AFTER:
			finish()
