extends CanvasLayer
## The character creator a new run starts in: three real shops side by side on the map. The
## person stands on the sidewalk in front of them; each shop changes one group of things, and
## Start begins the run from any of them. main.gd opens it and holds the world still.
##
## This file has the look being made, the steps back, the keys, the figure and the camera.
## board.gd draws the screen, choices.gd knows what there is to choose.
##
## Nothing is written until Start: the saved run stays where it is, and Back to title goes back
## to it.
##
## The barbers and thrift shops of a run (`visit`) are the same screen: one shop, with prices.
## There Start is Buy, which asks first, and Back leaves as you came.

const Look := preload("res://scripts/look.gd")
const Choices := preload("res://scripts/creator/choices.gd")
const Board := preload("res://scripts/creator/board.gd")
const Controls := preload("res://scripts/controls.gd")
const Strings := preload("res://scripts/ui/strings.gd")
const Shops := preload("res://scripts/catalog/shops.gd")
const DayNight := preload("res://scripts/day_night.gd")

## Start (or Buy, or Done) was chosen. The one who listens tells the player when it can't be done: fail().
signal start_chosen(look: Dictionary)
signal title_chosen  # or a shop was left without buying

const STEPS_BACK := 60
const STAND := 3.9  # meters from the shop fronts to where the person stands
const EYE := 8.4  # and to the camera on the street
const STEP_ASIDE := 2.3  # meters the person walks toward the shop at either side
const WALK := 1.5  # m/s
const CLEAR := 14.0  # meters round the person kept free of other people and cars
const FIRST_REPEAT := 0.35
const REPEAT := 0.13
const NUDGE := 0.08  # one tap on a slider
const GLIDE := 0.8  # of a slider's half, a second, while the key is held
const SPIN := 2.6  # radians a second

var look: Dictionary = Look.DEFAULT.duplicate(true)
var visit := ""  # "" for a new run, "shop" in one of the run's shops, "free" for its one free visit
var first := {}  # the look we came in with, for a visit
var steps: Array[Dictionary] = []  # the looks before this one, for Undo
var last_time := {}  # the look of the run before, which is the first step back
var place := ""  # "" on the street, or the shop we are in
var at := 1  # the chosen shop on the street
var tab := 0
var row := 0
var spot := 2  # the place on the face, of spots()
var asking := false  # the small question on the street
var answer := 0  # its chosen button
var note := ""  # a line about something that went wrong
var fronts: Array[Dictionary] = []  # per shop: {xz, n}, from signs.gd's data
var camera: Camera3D
var figure: Node3D
var board: Board
var pictures := {}  # "base/part" -> Texture2D
var ready_to_use := false  # the city is there
var turned := 0.0  # radians the person is turned from facing the camera

var _rng := RandomNumberGenerator.new()
var _stage: Node3D
var _lamp: OmniLight3D
var _middle := Vector3.ZERO  # on the ground, where the person stands at first
var _n := Vector3.BACK  # out of the shops
var _side := Vector3.RIGHT  # to the right, seen from the street
var _held := {}  # what is held -> its direction
var _wait := 0.0
var _gesture := ""  # changes under the same name are one step back
var _shaping := Vector2.ZERO  # the right stick
var _hidden: Array[Node3D] = []
var _want: Array = []  # pictures still to be taken
var _rest := {}  # slider -> what is left of a pull too small to count yet
var _black := 1.0  # the fade
var _cut := true  # the camera jumps

func _init() -> void:
	layer = 9
	name = "Creator"
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()

func _ready() -> void:
	add_to_group("creator")
	board = Board.new()
	board.creator = self
	add_child(board)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

# ---------------------------------------------------------------- opening

## Finds the block's three shops among the signs (signs.gd's shop_fronts). A shop whose sign
## isn't there gets a place beside the others, so a change to the map can't lock anyone out.
static func find_fronts(signs: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var names := {"barber": "BARBER", "pharmacy": "PHARMACY", "thrift": "THRIFT"}
	var best := []
	for p in signs:
		if p.text != names.pharmacy:
			continue
		var right := Vector2(p.n.y, -p.n.x)
		var trio := [null, p, null]
		for s in signs:
			var off: Vector2 = s.xz - p.xz
			if s.n.dot(p.n) > 0.99 and absf(off.dot(p.n)) < 0.5 and absf(off.length() - 6.0) < 0.5:
				var i := 2 if off.dot(right) > 0.0 else 0
				if s.text == names[Choices.SHOPS[i]]:
					trio[i] = s
		if best.is_empty() or trio.count(null) < best.count(null) or trio.count(null) == best.count(null) and p.has("keeps") and not best[1].has("keeps"):
			best = trio
	if best.is_empty():
		best = [null, {"xz": Vector2.ZERO, "n": Vector2.DOWN}, null] if signs.is_empty() else [null, signs[0], null]
	var mid: Dictionary = best[1]
	var right := Vector2(mid.n.y, -mid.n.x)
	for i in 3:
		out.append({"xz": best[i].xz if best[i] != null else mid.xz + right * 6.0 * (i - 1), "n": mid.n})
	return out

## Sets the scene in front of the shops, on ground `ground` high, and shows it.
func open(stage: Node3D, shops: Array[Dictionary], ground: float) -> void:
	_stage = stage
	if visit != "":
		first = look.duplicate(true)
	fronts = shops
	_n = Vector3(shops[1].n.x, 0, shops[1].n.y)
	_side = Vector3(_n.z, 0, -_n.x)
	_middle = Vector3(shops[1].xz.x, ground, shops[1].xz.y) + _n * STAND
	camera = Camera3D.new()
	camera.name = "CreatorCamera"
	camera.far = 600.0
	stage.add_child(camera)
	var dark := DayNight.darkness(GameState.elapsed) if visit != "" else 0.0
	if dark > 0.0:  # the shop's own light, or nobody could tell the colors
		_lamp = OmniLight3D.new()
		_lamp.light_color = Color(1.0, 0.95, 0.86)
		_lamp.light_energy = 3.2 * dark
		_lamp.omni_range = 7.0
		_lamp.position = _middle + _n * 2.4 + _side * 0.9 + Vector3(0, 2.7, 0)
		stage.add_child(_lamp)
	_rebuild()
	figure.position = _middle
	_aim(1.0)
	camera.make_current()
	ready_to_use = true
	_ask_pictures()

## The same for one shop of the run, `kind` "barber" or "thrift": straight in, and it is the only one.
func open_shop(stage: Node3D, kind: String, front: Dictionary, ground: float) -> void:
	place = kind
	turned = 0.25 if in_mirror() else 0.0
	open(stage, [front, front, front] as Array[Dictionary], ground)

## What the look would cost now: catalog/shops.gd's bill().
func bill() -> Array[Dictionary]:
	return Shops.bill(first, look, GameState.closet) if visit == "shop" else ([] as Array[Dictionary])

func close() -> void:
	for n in _hidden:
		if is_instance_valid(n):
			n.visible = true
	_hidden.clear()
	if figure != null:
		figure.queue_free()
	if camera != null:
		camera.queue_free()
	if _lamp != null:
		_lamp.queue_free()
	queue_free()

## Something went wrong with Start: say it and stay.
func fail(why: String) -> void:
	note = why

# ---------------------------------------------------------------- the look

## Takes a new look on. Changes with the same `gesture` in a row are one step back.
func change(to: Dictionary, gesture := "") -> void:
	if to == look:
		return
	note = ""
	if gesture == "" or gesture != _gesture:
		steps.append(look)
		if steps.size() > STEPS_BACK:
			steps.pop_front()
	_gesture = gesture
	_wear(to)

func undo() -> void:
	_gesture = ""
	if not steps.is_empty():
		_wear(steps.pop_back())
	elif not last_time.is_empty() and look != last_time:
		var to := last_time
		last_time = {}
		_wear(to)

func roll() -> void:
	var rolled := Choices.random(look, place, _rng)
	change(Shops.only(place, look, rolled) if visit == "shop" else rolled)

func _wear(to: Dictionary) -> void:
	look = to.duplicate(true)
	if figure != null and not Look.restyle(figure, look):
		_rebuild()
	_ask_pictures()

func _rebuild() -> void:
	var was := figure
	figure = Look.person(look, true)
	if figure == null:
		figure = Art.player(look)
	figure.process_mode = Node.PROCESS_MODE_ALWAYS  # a shop's world stands still
	_stage.add_child(figure)
	if was != null:
		figure.transform = was.transform
		var from := Art.anim_player(was)
		var to := Art.anim_player(figure)
		if from != null and to != null and to.has_animation(from.current_animation):
			to.play(from.current_animation)
			to.seek(from.current_animation_position, true)
		was.free()

# ---------------------------------------------------------------- where we are

func tabs() -> Array:
	return ["hair"] if visit == "shop" and place == "barber" else Choices.TABS.get(place, [])

func rows() -> Array:
	return Choices.rows(place, tabs()[tab], look, spots()[spot] if not spots().is_empty() else "") if place != "" else []

func spots() -> Array:
	return Choices.FACE.keys() if place == "barber" and tabs()[tab] == "face" else []

## Whether this place shows the person in the mirror.
func in_mirror() -> bool:
	return place in ["barber", "pharmacy"]

func enter(shop: int) -> void:
	at = shop
	if not Choices.TABS.has(Choices.SHOPS[shop]):
		return
	place = Choices.SHOPS[shop]
	tab = 0
	row = 0
	turned = 0.25 if in_mirror() else 0.0
	_gesture = ""
	_let_go()
	_black = 1.0
	_cut = true
	_ask_pictures()

func leave() -> void:
	place = ""
	turned = 0.0
	_gesture = ""
	_let_go()
	_black = 1.0
	_cut = true

func show_tab(i: int) -> void:
	tab = posmod(i, tabs().size())
	row = 0
	_gesture = ""
	_ask_pictures()

func walk_to(shop: int) -> void:
	at = clampi(shop, 0, 2)
	turned = 0.0

func choose(r: int, i: int) -> void:
	row = r
	var line: Dictionary = rows()[r]
	change(Choices.pick(line, look, i, GameState.closet if visit == "shop" else {}))

func start() -> void:
	note = ""
	asking = false
	if visit == "shop":
		var costs := Shops.total(bill())
		if look == first:
			title_chosen.emit()
			return
		if costs > GameState.cash:
			note = Strings.t("shop_short") % [costs, GameState.cash]
			return
		if costs > 0:
			asking = true
			answer = 0
			return
	start_chosen.emit(look)

func answers() -> Array[String]:
	match visit:
		"free": return ["make_done", "make_ask_stay", "shop_leave"]
		"shop": return ["shop_buy" if not bill().is_empty() else "shop_wear", "make_ask_stay", "shop_leave"]
	return ["make_ask_start", "make_ask_stay", "make_ask_title"]

func reply(i: int) -> void:
	asking = false
	match i:
		0:
			if visit == "shop" and Shops.total(bill()) <= GameState.cash:
				start_chosen.emit(look)  # asked already
			else:
				start()
		2: title_chosen.emit()

# ---------------------------------------------------------------- keys

## A key let go in another window never says so here.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_held.clear()
		_shaping = Vector2.ZERO

func _input(event: InputEvent) -> void:
	Controls.note(event)
	if not ready_to_use or get_tree().paused and visit == "":
		return
	if not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion or event is InputEventMouse):
		return
	if event is InputEventKey and event.keycode == KEY_F11:
		return  # fullscreen still toggles (pause_menu.gd)
	get_viewport().set_input_as_handled()  # first: Start and Title take this screen away
	if event is InputEventKey:
		_key(event)
	elif event is InputEventJoypadButton:
		_button(event)
	elif event is InputEventJoypadMotion:
		_stick(event)
	else:
		board.mouse(event)

const KEY_DIRS := {KEY_A: Vector2i.LEFT, KEY_LEFT: Vector2i.LEFT, KEY_D: Vector2i.RIGHT, KEY_RIGHT: Vector2i.RIGHT,
	KEY_W: Vector2i.UP, KEY_UP: Vector2i.UP, KEY_S: Vector2i.DOWN, KEY_DOWN: Vector2i.DOWN}
const PAD_DIRS := {JOY_BUTTON_DPAD_LEFT: Vector2i.LEFT, JOY_BUTTON_DPAD_RIGHT: Vector2i.RIGHT,
	JOY_BUTTON_DPAD_UP: Vector2i.UP, JOY_BUTTON_DPAD_DOWN: Vector2i.DOWN}

func _key(event: InputEventKey) -> void:
	if event.echo:
		return
	# Use is the one key that follows the player's own; the rest are the creator's.
	if event.pressed and (place == "" or asking) and event.is_action("interact"):
		_go()
		return
	if KEY_DIRS.has(event.keycode):
		_hold("key%d" % event.keycode, KEY_DIRS[event.keycode] if event.pressed else Vector2i.ZERO)
		return
	if event.keycode in [KEY_Q, KEY_E, KEY_T]:
		if place != "" and event.keycode != KEY_T:
			if event.pressed and not asking:
				show_tab(tab + (1 if event.keycode == KEY_E else -1))
		elif event.keycode == KEY_T:
			if event.pressed:
				turned = wrapf(turned + PI * 0.25, -PI, PI)
		elif event.keycode == KEY_Q:
			_shaping.x = -1.0 if event.pressed else 0.0
		return
	if not event.pressed:
		return
	match event.keycode:
		KEY_ENTER, KEY_KP_ENTER: _go() if asking else start()
		KEY_ESCAPE: _back()
		KEY_R:
			if not asking:
				roll()
		KEY_Z:
			if not asking:
				undo()

func _button(event: InputEventJoypadButton) -> void:
	if PAD_DIRS.has(event.button_index):
		_hold("pad%d" % event.button_index, PAD_DIRS[event.button_index] if event.pressed else Vector2i.ZERO)
		return
	if not event.pressed:
		return
	match event.button_index:
		JOY_BUTTON_A: _go()
		JOY_BUTTON_B: _back()
		JOY_BUTTON_START: start()
		JOY_BUTTON_Y:
			if not asking:
				roll()
		JOY_BUTTON_X:
			if not asking:
				undo()
		JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
			var way := 1 if event.button_index == JOY_BUTTON_RIGHT_SHOULDER else -1
			if asking:
				return
			if place == "":
				walk_to(at + way)
			else:
				show_tab(tab + way)

var _left_stick := Vector2.ZERO

func _stick(event: InputEventJoypadMotion) -> void:
	match event.axis:
		JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y:
			_left_stick["x" if event.axis == JOY_AXIS_LEFT_X else "y"] = event.axis_value
			var dir := Vector2i.ZERO
			# Let go at less than it takes to push, so a stick held near the edge doesn't chatter.
			var need := 0.35 if _held.has("stick") else 0.6
			if _left_stick.length() > need:
				dir = Vector2i(int(signf(_left_stick.x)), 0) if absf(_left_stick.x) > absf(_left_stick.y) else Vector2i(0, int(signf(_left_stick.y)))
			_hold("stick", dir)
		JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y:
			var v := event.axis_value if absf(event.axis_value) > 0.2 else 0.0
			_shaping["x" if event.axis == JOY_AXIS_RIGHT_X else "y"] = v
			if _shaping == Vector2.ZERO:
				_gesture = ""

## A direction is pressed, or let go with zero.
func _hold(what: String, dir: Vector2i) -> void:
	if dir == Vector2i.ZERO:
		if _held.erase(what):
			_gesture = ""
		return
	if _held.get(what) == dir:
		return
	_held[what] = dir
	_wait = FIRST_REPEAT
	_gesture = ""
	_move(dir, true)

func _let_go() -> void:
	_held.clear()
	_shaping = Vector2.ZERO

func _move(dir: Vector2i, first: bool) -> void:
	if asking:
		answer = clampi(answer + dir.x + dir.y, 0, 2)
		return
	if place == "":
		if dir.x != 0 and first:
			walk_to(at + dir.x)
		return
	var lines := rows()
	if dir.y != 0:
		var to := row + dir.y
		while to >= 0 and to < lines.size() and _empty(lines[to]):  # no colors for this garment
			to += dir.y
		if to >= 0 and to < lines.size():
			row = to
		return
	var line: Dictionary = lines[row]
	if line.has("slide"):
		if first:
			_push(line, dir.x * NUDGE)
		return
	if line.pick == "spot":
		spot = posmod(spot + dir.x, spots().size())
		return
	var many := Choices.options(line, look).size()
	if many > 0:
		var now := Choices.chosen(line, look)
		choose(row, clampi(now + dir.x, 0, many - 1) if now >= 0 else 0)

func _empty(line: Dictionary) -> bool:
	return line.has("pick") and line.pick != "spot" and Choices.options(line, look).is_empty()

func _push(line: Dictionary, by: float) -> void:
	change(Choices.slide(line, look, _finer(line, by)), "held %s" % [line.slide])

## Pulls at the chosen place of the face, in halves of a slider: right and down are positive.
func pull(by: Vector2) -> void:
	var lines := rows().filter(func(line): return line.has("slide"))
	var side: Dictionary = lines[0]
	var up: Dictionary = lines[1] if lines.size() > 1 else {}
	if spots()[spot] == "brows":  # brows go up and down
		up = side
		side = {}
	var to := look
	if not side.is_empty() and by.x != 0.0:
		to = Choices.slide(side, to, _finer(side, by.x))
	if not up.is_empty() and by.y != 0.0:
		# Pulling down makes a nose or a chin longer; pulling up raises and fills the rest.
		to = Choices.slide(up, to, _finer(up, by.y if spots()[spot] in ["nose", "jaw"] else -by.y))
	change(to, "pull")

## Where a slider pulled by a little goes. Sliders keep whole hundredths; what is less than one
## is kept for the next time.
func _finer(line: Dictionary, by: float) -> float:
	var key := str(line.slide)
	var sum: float = by + _rest.get(key, 0.0)
	var step := Look.hundredth(sum)
	_rest[key] = sum - step
	return Choices.value(line, look) + step

func choose_spot(i: int) -> void:
	spot = i
	row = 0
	_gesture = ""

## How high the middle of the head is over the ground.
func head_up() -> float:
	var sk: Skeleton3D = figure.get_child(0).find_children("*", "Skeleton3D", true, false)[0]
	return (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("head"))).origin.y - figure.global_position.y + 0.075

## Where a place of the face is on screen.
func dot(which: String) -> Vector2:
	return camera.unproject_position(Look.point_of(figure, look, Choices.DOTS[look.base][which]))

## E, or A on a controller.
func _go() -> void:
	if asking:
		reply(answer)
	elif place == "":
		enter(at)

## Esc, or B.
func _back() -> void:
	if asking:
		asking = false
	elif visit == "shop" and look == first:
		title_chosen.emit()
	elif visit == "shop":
		asking = true
		answer = 2
		note = ""
	elif place != "":
		leave()
	else:
		asking = true
		answer = 0
		note = ""

# ---------------------------------------------------------------- every frame

func _process(delta: float) -> void:
	if not ready_to_use:
		return
	_black = move_toward(_black, 0.0, delta * 4.0)
	if not _held.is_empty():
		var dir: Vector2i = _held.values()[-1]
		var line: Dictionary = rows()[row] if place != "" and not asking else {}
		_wait -= delta
		if _wait <= 0.0:
			if line.has("slide") and dir.x != 0:
				_push(line, dir.x * GLIDE * delta)
			else:
				_wait = REPEAT
				_move(dir, false)
	if _shaping != Vector2.ZERO and not asking:
		_right_stick(delta)
	_walk(delta)
	_aim(delta)
	_keep_clear()
	_take_pictures()
	board.queue_redraw()

func _right_stick(delta: float) -> void:
	if not spots().is_empty():
		pull(Vector2(_shaping.x, _shaping.y) * GLIDE * delta)
		return
	turned = wrapf(turned + _shaping.x * SPIN * delta, -PI, PI)

func _walk(delta: float) -> void:
	var goal := _middle + _side * STEP_ASIDE * (at - 1)
	var off := goal - figure.position
	var facing := atan2(_n.x, _n.z) + turned
	var walking := off.length() > 0.02
	if walking:
		if place != "" or _cut:
			figure.position = goal  # behind the fade
			walking = false
		else:
			figure.position += off.limit_length(WALK * delta)
			facing = atan2(off.x, off.z)
	Look.move(figure, WALK if walking else 0.0)
	figure.rotation.y = rotate_toward(figure.rotation.y, facing, (100.0 if _cut else 9.0) * delta)

## The camera's view: across the street at all three shops, or at the person, who then stands
## in the middle of board.gd's picture.
func _aim(delta: float) -> void:
	var size := board.size if board != null and board.size.y > 0.0 else Vector2(1600, 900)
	var fov := 55.0
	var goal := _middle + _n * (EYE - STAND) + Vector3(0, 1.55, 0)
	var shift := Vector2(0, -0.32)
	if place != "":
		fov = 30.0
		var shot := board.shot()  # {rect: where on screen, tall: meters it is high, up: height of its middle}
		var seen: float = shot.tall * size.y / shot.rect.size.y
		var away := seen / (2.0 * tan(deg_to_rad(fov * 0.5)))
		goal = figure.position + Vector3(0, shot.up, 0) + _n * away
		var off: Vector2 = (size * 0.5 - shot.rect.get_center()) * seen / size.y
		shift = Vector2(off.x, -off.y)
	var t := 1.0 if _cut else 1.0 - exp(-9.0 * delta)
	_cut = false
	camera.fov = lerpf(camera.fov, fov, t)
	camera.h_offset = lerpf(camera.h_offset, shift.x, t)
	camera.v_offset = lerpf(camera.v_offset, shift.y, t)
	camera.position = camera.position.lerp(goal, t)
	camera.rotation = Vector3(0, atan2(_n.x, _n.z), 0)

## Nobody walks or drives through the picture.
func _keep_clear() -> void:
	for group in ["pedestrians", "traffic"]:
		for n: Node3D in get_tree().get_nodes_in_group(group):
			var near := n.global_position.distance_to(_middle) < CLEAR
			if near and n.visible:
				n.visible = false
				_hidden.append(n)
			elif not near and n in _hidden:
				n.visible = true
				_hidden.erase(n)

# ---------------------------------------------------------------- pictures of the things

const PICTURE := 192

## Has a picture taken of every part this page shows and has none of yet. Each is the part on
## its own in a small world of its own, drawn once.
func _ask_pictures() -> void:
	if place == "" or DisplayServer.get_name() == "headless":
		return
	for line in rows():
		if not line.has("pick") or not (line.pick.begins_with("wear:") or line.pick in ["hair", "brow"]):
			continue
		for name in Choices.options(line, look):
			var part: String = "%s_%s" % [line.pick.trim_prefix("wear:"), name]
			var key := "%s/%s" % [look.base, part]
			if name != "" and not pictures.has(key) and not key in _want:
				_want.append(key)

func picture(part: String) -> Texture2D:
	return pictures.get("%s/%s" % [look.base, part])

func _take_pictures() -> void:
	if _want.is_empty():
		return
	var key: String = _want.pop_front()  # one a frame, so that nothing stutters
	var part := key.get_slice("/", 1)
	var mi := Look.alone(key.get_slice("/", 0), part, Choices.FIRST.get(part, ""))
	if mi == null:
		return
	var view := SubViewport.new()
	view.size = Vector2i(PICTURE, PICTURE)
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	view.add_child(mi)
	var box := mi.get_aabb()
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(box.size.x, box.size.y) * 1.08
	cam.look_at_from_position(box.get_center() + Vector3(0, 0.25, 1.0).normalized() * 3.0, box.get_center())
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.55
	cam.environment = env
	view.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.7, 0.5, 0)
	view.add_child(sun)
	add_child(view)
	pictures[key] = view.get_texture()
