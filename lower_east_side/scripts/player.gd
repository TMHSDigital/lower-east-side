extends CharacterBody3D
## Third-person grey-box player: WASD to move, Shift to sprint, Space to jump,
## mouse to look. Esc pauses (pause_menu.gd); mouse sensitivity and invert Y
## come from settings.gd. The player speeds up and slows down over a moment, and the
## camera keeps a little room off walls and cars, pulling in at once and easing back out.
## The body moves in physics steps (60 a second); the drawn body and the camera are
## placed between the last two steps every frame, so motion is smooth at any frame rate.
## F (Y) gets into a car in reach (vehicles/enter_exit.gd) and out again: in a car the
## player sits in the seat, the car takes the move keys (drive_controls), the chase
## camera (vehicles/car_camera.gd) takes over, and there is no punching or shooting.

@export var walk_speed := 4.5
@export var sprint_speed := 8.0
@export var jump_velocity := 6.0  # with PULL: up 1.3 m, back down after 0.85 s
@export var stick_sensitivity := 2.6  # radians per second at full right-stick deflection
@export var ground_accel := 40.0  # m/s per second: full walking speed in about 0.1 s, a sprint in 0.2 s
const PULL := 1.45  # times the world's gravity: a jump is quick up and quick down
const TURN := 14.0  # how fast the body turns to where you go, per second
@export var ground_decel := 30.0  # a sprint stops in about a quarter of a second
@export var air_accel := 8.0  # a jump can be steered a little, but not turned around

const Thrown := preload("res://scripts/thrown.gd")
const Boarding := preload("res://scripts/vehicles/boarding.gd")
const Ground := preload("res://scripts/world/ground.gd")
const HEAD_ROOM := 0.42  # a camera closer than this to the middle of the figure is inside it
const TIGHT := [0.6, 2.8]  # meters the camera has behind you: all the way beside you, not at all
const WALL_VIEW := Vector3(0.8, 0.4, 0.22)  # with a wall right behind: how far to the side, up and back it is
const WALL_VIEW_FOV := 80.0
const OFF_WALL := 0.45  # there you are drawn this far off the wall, or it would have to turn in twice as far
const OFF_PACE := 1.8  # meters a second at which you take that step
const FREE_AHEAD := 0.95  # with something closer than this in front of you, you don't
const AT_SIDE := 0.52  # radians off the middle at which it still shows you; it turns in for the rest
const DOWN := 0.1  # and how much further down it looks, in radians
const TURNING := 2.0  # radians a second it turns in and out at the most
const TURN_EASE := 10.0  # how quickly it gets going and comes to rest
const SIDEWAYS := 0.4  # seconds it takes to the side
const LOOK_AHEAD := 0.7  # seconds it looks ahead on your way for a wall that will be behind you...
const GLIDE := 8.0  # ...and the meters a second at which it comes closer for that
const HOLDING := 0.5  # seconds a gap in the wall has to last before it goes back into it
const CLOSE_AIM := Vector3(0.46, 80.0, 86.0)  # aiming there: how far to the side, the field of view, and that with no room for the step
const CLOSE_AIM_UP := 0.21
const STICK_DEADZONE := 0.15
const LOOK_CURVE := 2.0  # right-stick push is raised to this power: fine aim near the middle
const ARM_LENGTH := 4.5
const CAMERA_RADIUS := 0.25  # the camera keeps this far off walls and cars
const ARM_RETURN := 5.0  # how fast the camera eases back out once the way is clear, per second
const TELEPORT := 2.0  # metres in one physics step that can only be a respawn or a move from outside
const Settings := preload("res://scripts/settings.gd")
const QuietRun := preload("res://scripts/quiet_run.gd")
const KeyBindings := preload("res://scripts/key_bindings.gd")
const Look := preload("res://scripts/look.gd")
const Cars := preload("res://scripts/cars.gd")
const Inventory := preload("res://scripts/combat/inventory.gd")
const Health := preload("res://scripts/combat/health.gd")
const Outcomes := preload("res://scripts/combat/outcomes.gd")
const Melee := preload("res://scripts/combat/melee.gd")
const WeaponCatalog := preload("res://scripts/catalog/weapons.gd")
const Gun := preload("res://scripts/combat/gun.gd")
const Targeting := preload("res://scripts/combat/targeting.gd")
const StreetRules := preload("res://scripts/street_rules.gd")
const SWING_ARC := 100.0  # degrees: how wide a swing reaches either side of where you face
const SNAP_EXTRA := 0.8  # metres past reach in which a swing turns you to face the nearest target
const BLOCK_SPEED := 0.4  # share of walking speed while the guard is up
const AIM_SPEED := 0.8  # share of walking speed while aiming (no sprint)
const AIM_FOV := 52.0  # the view narrows to this while aiming
const AIM_ARM := 2.1  # metres the camera sits behind the shoulder while aiming
const SHOULDER := 0.6  # metres the aiming camera moves to the right, over the shoulder
const AIM_BLEND := 10.0  # how fast the camera moves into and out of the aim, per second
const LOCK_ANGLE := 30.0  # degrees either side of the view a lock can snap to
const LOCK_BREAK := 90.0  # mouse pixels sideways in one go that pull off a lock into free aim
const LOCK_PULL_DECAY := 300.0  # pixels a second the pull forgets, so slow small corrections never add up to a break
const LOCK_TURN := 12.0  # how fast the view turns onto a locked target, per second
const MUZZLE := Vector3(0, 1.4, 0)  # where shots and lock sight lines start, above the feet
const EnterExit := preload("res://scripts/vehicles/enter_exit.gd")
const SeeThrough := preload("res://scripts/see_through.gd")
const SeePastCars := preload("res://scripts/see_past_cars.gd")
const CarCamera := preload("res://scripts/vehicles/car_camera.gd")
const CrashFx := preload("res://scripts/vehicles/crash_fx.gd")
const Tires := preload("res://scripts/vehicles/tires.gd")
const Garage := preload("res://scripts/world/garage.gd")
const VIEW_OUT := 0.7  # seconds the view takes from behind the car to behind them
const Outline := preload("res://scripts/world/outline.gd")
const Waterfront := preload("res://scripts/world/waterfront.gd")
const Placement := preload("res://scripts/placement.gd")
const Solid := preload("res://scripts/world/solid.gd")
const Controls := preload("res://scripts/controls.gd")
const GET_UP_TIME := 1.45  # seconds getting up off the ground takes
const FIGHT_STANCE := 4.0  # seconds after a swing or a shot the player still stands ready to fight
const Sway := preload("res://scripts/sway.gd")
const Errand := preload("res://scripts/errand.gd")
const Reach := preload("res://scripts/reach.gd")
const Held := preload("res://scripts/held.gd")
const Steps := preload("res://scripts/steps.gd")
const Carrying := preload("res://scripts/carrying.gd")
const CLOSE := 0.55  # of a weapon's reach: how near a swing steps up to its target...
const LUNGE := 6.0  # ...at this many m/s at most
const SWING_SLOW := 0.35  # share of the speed you keep while a swing is on its way back
const SWING_BACK := 0.28  # seconds after a swing began that this lasts
const SWING_EARLY := 0.25  # a press this long before the next swing can start is kept for it
## Jumping out of a car that goes faster than this, in m/s, you roll, and each m/s above it hurts.
const TUMBLE_FROM := 6.0
const TUMBLE_HURT := 3.6
const TUMBLE_LEAVES := 5.0  # health: a jump alone never knocks you out
const TUMBLE_TIME := 1.25
const TUMBLE_FAST := 9.0  # m/s along the street at the start of the roll, at most
const TUMBLE_ASIDE := 0.35  # share of that away from the car
const LEAN := 0.0036  # radians the body leans for each m/s² it speeds up, slows or turns
const LEAN_MOST := 0.15
const JUMP_EARLY := 0.12  # a jump pressed this long before landing still counts...
const JUMP_LATE := 0.1  # ...and this long after running off an edge
const SHAKE := Vector3(0.016, 0.013, 0.01)  # radians of tilt, turn and roll at the worst shake
const SHAKE_FADE := 3.2  # per second
const GUN_KICK := 0.022  # radians the view jumps up with a shot

## What the last swing did, when its blow lands: &"takedown", &"hit", &"car" or &"miss".
signal blow_landed(result: StringName)

var _tumble := 0.0  # seconds of the roll left
var _last_swing := &""
var _face_down := false  # how they went down
var _down_way := Vector3.ZERO  # and which way they turn as they fall, toward the blow or straight away from it
const LEAN_IN := 3.0  # meters from the camera, looking on at the dice
var errand: Errand = null  # what a hustle has them walk to, while it lasts
var lean_in := false  # the view comes closer, to something small on the ground
var _leaning := 0.0
var _rising := 0.0  # seconds of getting up left: no steps and no blows until then
var _tumble_way := Vector3.ZERO
var _blow := {}  # the swing on its way: weapon, step, facing, seconds left
var _lunge := Vector3.ZERO
var _swing_asked := 0.0
var _shove := Vector3.ZERO
var _shoved := Vector3.ZERO  # the part of the velocity that is the shove
var _shake := 0.0
var _kick := 0.0
var _steady := Transform3D()  # where the camera is but for the shaking: what aiming goes by
var _since_shot := 99.0
var _in_hand := ""
var _air_t := 0.0
var _leapt := false
var _jump_asked := 0.0
var _fall := 0.0

## Adds controller bindings to the keyboard actions in the input map: left stick to move,
## A to jump, X to use, left stick click to sprint. Safe to call more than once.
static func add_gamepad_bindings() -> void:
	KeyBindings.ensure_actions()
	var axes := {
		"move_left": [JOY_AXIS_LEFT_X, -1.0], "move_right": [JOY_AXIS_LEFT_X, 1.0],
		"move_forward": [JOY_AXIS_LEFT_Y, -1.0], "move_back": [JOY_AXIS_LEFT_Y, 1.0],
	}
	var buttons := {"jump": JOY_BUTTON_A, "interact": JOY_BUTTON_X, "sprint": JOY_BUTTON_LEFT_STICK,
		"attack": JOY_BUTTON_RIGHT_SHOULDER, "block": JOY_BUTTON_LEFT_SHOULDER, "reload": JOY_BUTTON_B,
		"weapon_next": JOY_BUTTON_DPAD_RIGHT, "weapon_prev": JOY_BUTTON_DPAD_LEFT,
		"lock_cycle": JOY_BUTTON_RIGHT_STICK, "enter_vehicle": JOY_BUTTON_Y, "handbrake": JOY_BUTTON_A,
		"stash": JOY_BUTTON_DPAD_DOWN, "map": JOY_BUTTON_BACK,
		"ui_accept": JOY_BUTTON_A}  # the engine binds the D-pad for menus, but not A
	axes["aim"] = [JOY_AXIS_TRIGGER_LEFT, 1.0]  # hold LT to aim, RT to fire
	axes["fire"] = [JOY_AXIS_TRIGGER_RIGHT, 1.0]
	for action in axes:
		var ev := InputEventJoypadMotion.new()
		ev.axis = axes[action][0]
		ev.axis_value = axes[action][1]
		_add_event(action, ev)
	for action in buttons:
		var ev := InputEventJoypadButton.new()
		ev.button_index = buttons[action]
		_add_event(action, ev)

static func _add_event(action: String, ev: InputEvent) -> void:
	if not InputMap.has_action(action):
		return
	for existing in InputMap.action_get_events(action):
		if existing.is_match(ev):
			return
	InputMap.action_add_event(action, ev)

var last_ground := Vector3(0, 3, 0)  # where the player last stood; a fall out of the world comes back here
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _pivot: Node3D
var _arm: SpringArm3D  # finds how far back the camera can go; the camera itself is placed in _process
var _cam: Camera3D  # placed in world space each frame, at the drawn position
var _visual: Node3D  # the body and the model, drawn between physics steps
var _tick_from := Vector3.ZERO  # where the body was at the last two physics steps
var _tick_to := Vector3.ZERO
var _tick_at := Vector3.INF  # where it really was at the last one, a landing goes a little too deep
var _flew := false  # off the floor at the last step
var _cam_dist := ARM_LENGTH
var _left := 0.0  # 1 when it looks over the left shoulder, for want of room on the right
var _to_left := false  # that shoulder is the one it wants
var _side := 0.0  # how far to the right the camera is
var _side_to := 0.0  # and is on its way to
var _turned := Vector2.ZERO  # how far it has turned in (left) and down with a wall behind
var _turn_speed := Vector2.ZERO
var _way_on := Vector3.ZERO  # how far you get in LOOK_AHEAD seconds, going on as you do
var _behind_soon := ARM_LENGTH  # and the room behind you a third of a second on
var _off_wall := 0.0  # how far in front of where you stand you are drawn
var _open := 0.0  # seconds there has been more room behind than the camera takes
var _tight := 0.0  # how far the camera has come beside you, 0 to 1
var _arm_ready := false  # the arm measures in the physics step, so wait for its first one
var _body: MeshInstance3D
var _load: SkeletonModifier3D  # what they carry, as it is seen (carrying.gd); null on a stand-in
var _look := {}  # what _model wears
var _dress_queued := false
var _model: Node3D
var _nearby: Array = []

var carrying := ""
const HOLD_TO_WITHDRAW := 0.6  # seconds the stash key is held to withdraw
var _stash_hold := 0.0  # > 0 while the stash key is down
var _stash_done := false  # the hold already withdrew, so letting go deposits nothing
const HOLD_TO_USE := 1.0  # seconds the use key is held for a thing's hold action (a business upgrade)
var _use_hold := 0.0  # > 0 while the use key is down on something with a hold action
var _use_target = null  # that thing
var _steps: AudioStreamPlayer
var frozen := false
var inventory := Inventory.new()  # fists, one melee slot, one gun slot; saved in GameState.weapons/ammo
var health: Node  # Health, max 100
var respawn_delay := Outcomes.RESPAWN_DELAY  # seconds on the ground after a knockout or death
var _down_handled := false  # the current downing already has its outcome coming; a second `downed` is ignored
var blocking := false  # the guard is up (block held): melee blows land at half, no swings
var _swing_cool := 0.0  # seconds until the next swing may start (the weapon's rate)
var _combo := -1  # the last swing's combo step, -1 before the first
var _since_swing := 99.0  # seconds since the last swing
var aiming := false  # aim is held with the gun in hand: over-the-shoulder view, crosshair or lock
var locked: Node3D = null  # the target a lock holds, or null for free aim
var _aim_blend := 0.0  # 0 (normal view) to 1 (aiming view), eased
var _fire_cool := 0.0  # seconds until the gun may fire again (its rate, or a reload)
var _trigger := false  # the pad's trigger is past the point where it fires
var _lock_pull := 0.0  # mouse travel sideways since the lock was taken, to pull off it
var vehicle: Node3D = null  # the drivable car being driven (vehicles/drivable_car.gd), or null on foot
var _shape: CollisionShape3D  # off while in a car
var _boarding = null  # getting into the car or out of it (vehicles/boarding.gd), while it lasts
var _out := 0.0  # how much is left of the view from behind the car, getting out
var _out_from := Transform3D()
var _car_cam: Camera3D  # vehicles/car_camera.gd, made on first getting in

func _ready() -> void:
	add_gamepad_bindings()
	health = Health.new()
	health.name = "Health"
	add_child(health)
	health.downed.connect(_on_downed)
	health.hurt.connect(_on_hurt)
	inventory.load_save(GameState.weapons, GameState.ammo)
	inventory.changed.connect(_sync_inventory)
	# Main reads the save after this _ready (a child is ready before its parent), so the
	# weapons and rounds are taken again once the save is in GameState.
	GameState.loaded.connect(_on_state_loaded)
	# With no save to read, main.gd resets instead, after this _ready may have taken the
	# weapons the run before left in GameState (quit to title, then a new run).
	GameState.was_reset.connect(inventory.strip_all)
	# The cops take any stolen goods along with the cash (#67).
	GameState.busted.connect(func(_lost):
		if vehicle != null:
			force_exit()  # out of the car first: the arrest happens on the street
		if carrying != "":
			GameState.toast.emit("They took the %s too." % carrying)
			carry(""))
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	shape.shape = capsule
	shape.position.y = 0.9
	add_child(shape)
	_shape = shape

	_visual = Node3D.new()
	add_child(_visual)
	_body = MeshInstance3D.new()
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.35
	mesh.height = 1.8
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.45, 0.2)
	mesh.material = mat
	_body.mesh = mesh
	_body.position.y = 0.9
	_visual.add_child(_body)
	# The look comes with the save, or with the reset for a new run, both of them after this
	# _ready: the figure is built once, when they are through.
	GameState.loaded.connect(_dress_soon)
	GameState.was_reset.connect(_dress_soon)
	_dress_soon()

	_pivot = Node3D.new()
	_pivot.position.y = 1.6
	add_child(_pivot)
	collision_mask = 1 | Waterfront.OVERHEAD | Waterfront.LOW_WALL | EnterExit.DrivableCar.DRESSED | EnterExit.DrivableCar.PARKED_LAYER | Solid.LAYER
	_arm = SpringArm3D.new()
	_arm.collision_mask = 1 | Waterfront.OVERHEAD
	_arm.spring_length = ARM_LENGTH
	# A ball, not a thin ray: a ray grazing a wall let the camera end up inside it.
	var probe := SphereShape3D.new()
	probe.radius = CAMERA_RADIUS
	_arm.shape = probe
	_arm.margin = 0.05
	_arm.rotation.x = -0.25
	_arm.add_excluded_object(get_rid())
	_pivot.add_child(_arm)
	_cam = Camera3D.new()
	_cam.fov = FOV
	_cam.far = 1500
	_pivot.add_child(_cam)  # beside the arm, not under it, so _place_camera can smooth it
	_cam.top_level = true  # placed in world space, at the drawn position, by _place_camera
	_cam.current = true
	_tick_from = global_position
	_tick_to = global_position
	_place_camera(0.0, global_position)
	add_child(SeeThrough.new())
	add_child(SeePastCars.new())

	add_to_group("player")

	if QuietRun.may_capture_mouse():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _dress_soon() -> void:
	if not _dress_queued:
		_dress_queued = true
		_dress_now.call_deferred()

func _dress_now() -> void:
	_dress_queued = false
	if _model == null or GameState.look != _look:
		dress(GameState.look)

## Puts the player in a look (look.gd), in place of the figure they had.
func dress(look: Dictionary) -> void:
	var figure := Art.player(look)
	if _model:
		figure.rotation = _model.rotation
		_model.free()
	_model = figure
	_look = look.duplicate(true)
	_visual.add_child(_model)
	_body.visible = false
	_in_hand = ""
	_load = Carrying.on(self, _model)
	if vehicle != null:
		Look.sit(_model, vehicle.seat().y, Cars.about(vehicle.model))

func _footsteps(hs: float) -> void:
	if _steps == null:
		var s: AudioStream = Art.res(Art.SFX + "walking.ogg")
		if s == null:
			return
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		_steps = AudioStreamPlayer.new()
		_steps.stream = s
		_steps.volume_db = -10.0
		add_child(_steps)
	var moving := hs > 0.5 and is_on_floor() and not frozen
	if moving:
		_steps.pitch_scale = clamp(hs / walk_speed, 0.9, 1.5)
		if not _steps.playing:
			_steps.play()
	elif _steps.playing:
		_steps.stop()

func set_nearby(thing, inside: bool) -> void:
	if inside and not _nearby.has(thing):
		_nearby.append(thing)
	elif not inside:
		_nearby.erase(thing)

const FOV := 70.0
const SPRINT_FOV := 76.0

## The camera's field of view for a ground speed: the base FOV up to walking pace, up to
## SPRINT_FOV at a full sprint.
static func sprint_fov(speed: float, walk: float, sprint: float) -> float:
	return lerpf(FOV, SPRINT_FOV, clampf((speed - walk) / maxf(sprint - walk, 0.01), 0.0, 1.0))

## Goods in hand, or none with "". `other` is where they come from (a place) or who gets them (a
## person), for the move to be seen.
func carry(item: String, other: Variant = null) -> void:
	carrying = item
	if _load and item != "" and other is Vector3:
		_load.take_goods(other)
	elif _load and item == "" and other is Node3D:
		_load.give_goods(other)

## The nearest thing in reach where cash can be stashed (a business you own, the
## lockup), or null.
func nearest_stash_point():
	var best = null
	var best_d := INF
	for t in _nearby:
		if not is_instance_valid(t) or not t.has_method("can_stash") or not t.can_stash():
			continue
		var d := global_position.distance_to(t.global_position)
		if d < best_d:
			best_d = d
			best = t
	return best

## The stash key goes down: it deposits when let go, or withdraws when held 0.6 s.
## Returns false when no stash point is in reach.
func stash_press() -> bool:
	if _use_blocked() or nearest_stash_point() == null:
		return false
	_stash_hold = 0.0001
	_stash_done = false
	return true

## The stash key comes up: a short press puts all the cash on you in the stash.
func stash_release() -> void:
	if _stash_hold > 0.0 and not _stash_done and not _use_blocked() and nearest_stash_point() != null:
		var n := GameState.cash
		GameState.deposit(n)
		if n > 0:
			GameState.toast.emit("Stashed $%d. It's safe from busts." % n)
	_stash_hold = 0.0
	_stash_done = false

## Counts the hold; at the hold time everything in the stash comes back to you. Going down in the
## middle of it drops the hold (#137), as with the use key.
func stash_tick(delta: float) -> void:
	if _stash_hold <= 0.0 or _stash_done:
		return
	if _use_blocked():
		_stash_hold = 0.0
		return
	_stash_hold += delta
	if _stash_hold >= HOLD_TO_WITHDRAW:
		_stash_done = true
		if nearest_stash_point() != null and GameState.stash > 0:
			var n := GameState.stash
			GameState.withdraw(n)
			GameState.toast.emit("Took $%d out of the stash." % n)

## The use key went down on `t`. With no hold action (can_hold_use, asked now, so buying
## a business doesn't roll on into upgrading it) the tap uses it at once. With one, the
## tap waits for the release: let go before HOLD_TO_USE and it's a tap (use_release), keep
## it down and only the hold action runs (use_tick), so a hold that buys from a contact
## never also takes the job they offered.
func use_press(t) -> void:
	var can_hold: bool = t.has_method("can_hold_use") and t.can_hold_use()
	if not can_hold:
		t.use(self)
	_use_hold = 0.0001 if can_hold else 0.0
	_use_target = t if can_hold else null

## The use key came up: a hold that hasn't fired yet was a tap, so the thing is used now,
## but only if it is still in reach and the player can still act (walking off a contact
## mid-hold and letting go must not take their job).
func use_release() -> void:
	if _use_hold <= 0.0:
		return
	_use_hold = 0.0
	var t = _use_target
	_use_target = null
	if t != null and is_instance_valid(t) and _nearby.has(t) and not _use_blocked():
		t.use(self)

## Drops a use hold without using anything: the key came up where the game didn't see
## it (paused, or the window lost focus), which is not a deliberate tap.
func cancel_use_hold() -> void:
	_use_hold = 0.0
	_use_target = null

## True while the player can't use things: frozen (downed, at a minigame), down, or in
## a car.
func _use_blocked() -> bool:
	return frozen or vehicle != null or (health != null and health.is_down())

## Counts the use hold; at HOLD_TO_USE the thing's hold action runs once, if it is
## still in reach. Going down, freezing or getting into a car mid-hold drops the hold.
func use_tick(delta: float) -> void:
	if _use_hold <= 0.0:
		return
	if _use_blocked():
		cancel_use_hold()
		return
	_use_hold += delta
	if _use_hold >= HOLD_TO_USE:
		_use_hold = 0.0
		var t = _use_target
		_use_target = null
		if t != null and is_instance_valid(t) and _nearby.has(t):
			t.hold_use(self)

## What E is for here: the nearest thing with something to say, but whatever comes_first()
## goes before anything nearer (Curtis Boone with a wrench to hand over, beside his hydrant).
func nearest_interactable():
	var best = null
	var best_d := INF
	var best_first := false
	for t in _nearby:
		if not is_instance_valid(t) or t.prompt(self) == "":
			continue
		var first: bool = t.has_method("comes_first") and t.comes_first()
		if best_first and not first:
			continue
		var d := global_position.distance_to(t.global_position)
		if d < best_d or (first and not best_first):
			best_d = d
			best = t
			best_first = first
	return best

## Moves the horizontal velocity toward the target: by accel while moving, by decel
## when there's no input. Never overshoots.
static func approach_velocity(v: Vector2, target: Vector2, accel: float, decel: float, delta: float) -> Vector2:
	var rate := decel if target == Vector2.ZERO else accel
	return v.move_toward(target, rate * delta)

## The right stick's turn amount from its raw position: nothing inside the dead zone,
## then from 0 at its edge up to 1 at the rim, along LOOK_CURVE.
static func stick_look(raw: Vector2) -> Vector2:
	var m := raw.length()
	if m <= STICK_DEADZONE:
		return Vector2.ZERO
	var t := clampf((m - STICK_DEADZONE) / (1.0 - STICK_DEADZONE), 0.0, 1.0)
	return raw / m * pow(t, LOOK_CURVE)

## How far back the camera sits this frame: straight in to the arm's hit, so it never
## shows the inside of a wall, then gently back out once the way is clear.
static func arm_distance(current: float, hit: float, delta: float) -> float:
	if hit <= current:
		return hit
	return lerpf(current, hit, 1.0 - exp(-ARM_RETURN * delta))

## Where to draw the body this frame: frac of the way (0 to 1) from the last physics
## step's position to this one's. Something that moved the player from outside the
## physics step (a respawn, a bust, a debug pose) shows at once, not slid to.
func drawn_position(frac: float) -> Vector3:
	if not global_position.is_equal_approx(_tick_to) and not global_position.is_equal_approx(_tick_at):
		_tick_from = global_position
		_tick_to = global_position
	return _tick_from.lerp(_tick_to, clampf(frac, 0.0, 1.0))

## Called at the end of each physics step, once the body has moved.
func _end_tick() -> void:
	var now := global_position
	_tick_at = now
	if (_flew or not is_on_floor()) and velocity.y <= 0.0 and is_inside_tree():
		# The physics lets a fast fall into the floor for a step or two before it pushes back.
		var ray := PhysicsRayQueryParameters3D.create(now + Vector3(0, 0.6, 0), now, collision_mask, [get_rid()])
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty() and hit.normal.y > 0.7:
			now.y = hit.position.y
	_flew = not is_on_floor()
	_tick_from = _tick_to if now.distance_to(_tick_to) <= TELEPORT else now
	_tick_to = now

## Draws the body and puts the camera at drawn, the position between physics steps.
func _place_camera(delta: float, drawn: Vector3) -> void:
	var pivot := Transform3D(global_transform.basis, drawn) * _pivot.transform
	_way_on = _find_way_on(pivot)
	_behind_soon = ARM_LENGTH
	if _arm_ready:
		# Round a corner the wall is there all at once: the camera comes closer before that.
		var soon := _room_soon(pivot)
		var room := _arm.get_hit_length()
		if soon < _cam_dist:
			_cam_dist = maxf(_cam_dist - GLIDE * delta, soon)
		room = minf(room, maxf(soon, _cam_dist))
		_open = _open + delta if room > _cam_dist + 0.05 else 0.0
		if room <= _cam_dist or _tight < 0.5 or _open > HOLDING:  # not into every doorway you pass
			_cam_dist = arm_distance(_cam_dist, room, delta)
	# Aiming moves the camera in, over the right shoulder (as far as a wall there allows).
	var dist := lerpf(_cam_dist, minf(_cam_dist, AIM_ARM), _aim_blend)
	_leaning = move_toward(_leaning, 1.0 if lean_in else 0.0, delta * 1.6)
	dist = lerpf(dist, minf(dist, LEAN_IN), smoothstep(0.0, 1.0, _leaning))
	# With a wall right behind, it comes beside you and turns in a little: you see the street
	# and yourself.
	_tight = move_toward(_tight, tightness(_cam_dist), delta / SIDEWAYS)
	var tight := 1.0 - (1.0 - _tight) * (1.0 - _tight)  # quickly out of the head, then gently
	_off_wall = move_toward(_off_wall, _step_off(pivot) * tight, OFF_PACE * delta)
	var step := -(pivot.basis.z * Vector3(1, 0, 1)).normalized() * _off_wall
	_visual.position = global_transform.basis.inverse() * (drawn + step - global_position)
	_move_aside(pivot, lerpf(WALL_VIEW.x * tight, lerpf(SHOULDER, CLOSE_AIM.x, tight), _aim_blend), WALL_VIEW.x if tight > 0.0 else SHOULDER, delta)
	var up := 0.0
	if tight > 0.0:
		up = _room_above(pivot * Vector3(_side, 0, 0), lerpf(WALL_VIEW.y, CLOSE_AIM_UP, _aim_blend)) * tight
		# Passing behind you it stays low, or all it would see is your back.
		up *= lerpf(1.0, lerpf(0.3, 1.0, clampf(absf(_side) / WALL_VIEW.x, 0.0, 1.0)), _off_wall / OFF_WALL * (1.0 - _aim_blend))
		dist = maxf(dist, WALL_VIEW.z * tight)
	if absf(_side) > 0.01:  # in a corner there is less room behind the shoulder than behind the head
		var way := (pivot.basis * _arm.transform.basis).z
		var from := pivot * Vector3(_side, up, 0)
		dist = _way_back(from, way, dist, tight)
		if tight > 0.0 and dist < 1.0 and _hidden(pivot.translated(step), from + way * dist):  # a pier or the edge of a house
			dist = 0.05
	# It turns for where it will be in a moment, or you would be at the edge until it has caught up.
	if not is_inside_tree() or _arm.get_hit_length() < ARM_LENGTH - 0.05:
		_behind_soon = minf(_behind_soon, maxf(dist - maxf(velocity.dot(pivot.basis.z), 0.0) * 0.35, 0.0))
	var tight_soon := maxf(tight, tightness(_behind_soon))
	var still := tight_soon * (1.0 - _aim_blend)
	var beside := move_toward(_side, clampf(_side_to * tight_soon / maxf(tight, 0.2), -WALL_VIEW.x, WALL_VIEW.x), 0.75)
	var turn := Vector2(maxf(0.0, atan2(absf(beside), maxf(minf(dist, _behind_soon), minf(dist, WALL_VIEW.z)) + _off_wall) - AT_SIDE) * signf(beside), minf(DOWN, maxf(0.0, _arm.rotation.x + 1.2))) * still
	_turn_speed = (_turn_speed + ((turn - _turned) * TURN_EASE - _turn_speed * 2.0) * TURN_EASE * delta).limit_length(TURNING)
	_turned += _turn_speed * delta
	_cam.global_transform = Transform3D(pivot.basis * Basis(Vector3.UP, _turned.x) * _arm.transform.basis * Basis(Vector3.RIGHT, -_turned.y),
		pivot * (Vector3(_side, up, 0) + _arm.transform.basis.z * dist))
	if _out > 0.0:
		_out = maxf(0.0, _out - delta / VIEW_OUT)
		_cam.global_transform = _cam.global_transform.interpolate_with(_out_from, smoothstep(0.0, 1.0, _out))
	_steady = _cam.global_transform
	_shake = move_toward(_shake, 0.0, SHAKE_FADE * delta)
	_kick *= exp(-13.0 * delta)
	if _shake > 0.0 or _kick > 0.0005:
		var at := Time.get_ticks_msec() * 0.001
		var much := _shake * _shake
		_cam.global_transform = _steady * Transform3D(Basis.from_euler(Vector3(sin(at * 83.0) * SHAKE.x * much + _kick,
			sin(at * 71.0 + 1.0) * SHAKE.y * much, sin(at * 59.0 + 2.0) * SHAKE.z * much)), Vector3.ZERO)
	# Where it has no room to go up either, it ends up in the head: better to see past it.
	var from_me := _steady.origin - drawn - step
	_visual.visible = from_me.distance_to(Vector3(0, clampf(from_me.y, 0.3, 1.65), 0)) > HEAD_ROOM
	# A slight widening of the view at a sprint, for a sense of speed (#67), and with a wall at
	# your back; narrower to aim, but not there, or all you see of yourself is a hand.
	var hs := Vector2(velocity.x, velocity.z).length()
	var want := lerpf(lerpf(sprint_fov(hs, walk_speed, sprint_speed), WALL_VIEW_FOV, tight), lerpf(AIM_FOV, lerpf(CLOSE_AIM.z, CLOSE_AIM.y, _off_wall / OFF_WALL), tight), _aim_blend)
	_cam.fov = lerpf(_cam.fov, want, clampf(delta * 6.0, 0.0, 1.0)) if _aim_blend < 0.01 else want

## 1 with a wall right behind the player, 0 with room for the camera there.
static func tightness(behind: float) -> float:
	return 1.0 - smoothstep(TIGHT[0], TIGHT[1], behind)

func _find_way_on(pivot: Transform3D) -> Vector3:
	var way := Vector3(velocity.x, 0, velocity.z) * LOOK_AHEAD
	if way.length() < 0.2 or not is_inside_tree():
		return Vector3.ZERO
	var hit := _in_the_way(pivot.origin, pivot.origin + way + way.normalized() * 0.35)
	return way if hit.is_empty() else way.normalized() * maxf(pivot.origin.distance_to(hit.position) - 0.35, 0.0)

## How long the arm may be now for what will be behind you in a moment.
func _room_soon(pivot: Transform3D) -> float:
	var room := ARM_LENGTH
	if _way_on == Vector3.ZERO:
		return room
	var back := (pivot.basis * _arm.transform.basis).z
	for i: int in [1, 2, 3, 4]:  # the wall may begin right after the one before
		var from: Vector3 = pivot.origin + _way_on * i / 4.0
		var hit := _in_the_way(from, from + back * (ARM_LENGTH + CAMERA_RADIUS))
		if not hit.is_empty():
			var there := maxf(from.distance_to(hit.position) - CAMERA_RADIUS, 0.0)
			if i <= 2:
				_behind_soon = minf(_behind_soon, there)
			room = minf(room, there + GLIDE * LOOK_AHEAD * (i - 1) / 4.0)
	return room

## How far you can be drawn in front of where you stand: not into somebody or something there, and
## not while you are busy with your hands.
func _step_off(pivot: Transform3D) -> float:
	if not is_inside_tree() or _tight <= 0.0 or frozen or errand != null or _boarding != null or _rising > 0.0:
		return 0.0
	var from := pivot.origin - Vector3(0, 0.9, 0)
	var way := -(pivot.basis.z * Vector3(1, 0, 1)).normalized()
	var q := PhysicsRayQueryParameters3D.create(from, from + way * (FREE_AHEAD + OFF_WALL), collision_mask | Gun.SHOT_MASK, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return OFF_WALL if hit.is_empty() else clampf(from.distance_to(hit.position) - FREE_AHEAD, 0.0, OFF_WALL)

## `dist`, or less with something in the way back from the shoulder. With a wall right behind the
## camera goes nearer to it.
func _way_back(from: Vector3, way: Vector3, dist: float, tight: float) -> float:
	if not is_inside_tree():
		return dist
	var hit := _in_the_way(from, from + way * (dist + CAMERA_RADIUS))
	if hit.is_empty():
		return dist
	var off := lerpf(CAMERA_RADIUS, 0.13 / maxf(-way.dot(hit.normal), 0.3), tight)
	return clampf(from.distance_to(hit.position) - off, 0.05, dist)

## Whether something stands between the camera at `at` and the player's head or chest.
func _hidden(pivot: Transform3D, at: Vector3) -> bool:
	return is_inside_tree() and not (_in_the_way(at, pivot.origin).is_empty() and _in_the_way(at, pivot * Vector3(0, -0.5, 0)).is_empty())

func _room_above(from: Vector3, want: float) -> float:
	var hit := _in_the_way(from, from + Vector3(0, want + CAMERA_RADIUS, 0)) if is_inside_tree() else {}
	return want if hit.is_empty() else clampf(from.distance_to(hit.position) - CAMERA_RADIUS, 0.0, want)

func _in_the_way(from: Vector3, to: Vector3) -> Dictionary:
	return SeePastCars.wall_between(get_world_3d().direct_space_state, from, to, _arm.collision_mask, [get_rid()])

## Takes the camera `want` to the right of the pivot: less with a wall there, and over the left
## shoulder (below 0) where that has more room. `most` is how far it may come to go.
func _move_aside(pivot: Transform3D, want: float, most: float, delta: float) -> void:
	if want < 0.01 and absf(_side) < 0.01:
		_left = 0.0
		_to_left = false
		_side = 0.0
		_side_to = 0.0
		return
	var right := _shoulder_room(pivot, 1.0, most)
	# It changes shoulders before you are in the corner, while there is room to pass behind you.
	var soon := pivot.translated(_way_on)
	var right_soon := right if _way_on == Vector3.ZERO else minf(right, _shoulder_room(soon, 1.0, most))
	var left := _shoulder_room(pivot, -1.0, most) if right_soon < most or _left > 0.0 or _to_left else 0.0
	var left_soon := left if _way_on == Vector3.ZERO or left == 0.0 else minf(left, _shoulder_room(soon, -1.0, most))
	# Beside a wall it stays on the side it has chosen, but to aim it would rather be on the right.
	if _to_left:
		_to_left = left_soon >= most * 0.5 or left_soon > right_soon if _aim_blend < 0.5 else right_soon < most * 0.9 and left_soon > right_soon
	else:
		_to_left = right_soon < most * 0.5 and left_soon > right_soon
	var over := 1.0 if _to_left else 0.0
	_left = over if absf(_side) < 0.05 else move_toward(_left, over, delta * (6.0 if _aim_blend > 0.5 else 2.5))
	var to := lerpf(minf(right, want), -minf(left, want), smoothstep(0.0, 1.0, _left))
	_side_to = -minf(left, want) if over > 0.5 else minf(right, want)
	# At once out of the way of something, but gently back.
	_side = to if absf(to) < absf(_side) or _aim_blend > 0.01 else move_toward(_side, to, delta * 3.0)

## How much room there is to the right (way 1) or left (-1) of the pivot: `most`, or less when
## a wall is closer than that.
func _shoulder_room(pivot: Transform3D, way: float, most: float) -> float:
	if not is_inside_tree():
		return most
	var there := pivot.origin + pivot.basis.x.normalized() * way * (most + CAMERA_RADIUS)
	var hit := _in_the_way(pivot.origin, there)
	if hit.is_empty():
		hit = _in_the_way(there, pivot.origin)  # some walls stop nothing that comes from behind them
	return most if hit.is_empty() else maxf(pivot.origin.distance_to(hit.position) - CAMERA_RADIUS, 0.0)

## The player's Health ran out. Rival blows knock you out or kill you where you stand
## (you lie there `respawn_delay` seconds, then the outcome applies); a cop's knockout
## while Wanted or worse is an arrest at once. Only the first call per downing counts,
## so two hits in one frame can't take the cash twice.
func _on_downed(_kind: int, source: Node) -> void:
	if _down_handled:
		return
	_down_handled = true
	if vehicle != null:
		force_exit()  # a driver who goes down falls out of the car
	var outcome: StringName = health.outcome()
	var by: StringName = &"cop" if source != null and source.is_in_group("cops") else &"rival"
	# The cost lands now, not after the fall, so nothing during the fall (a cop's catch,
	# a save) can take a second one or skip it.
	var cost := Outcomes.apply(outcome, by)
	if cost.kind == &"busted" and cost.applied:
		# Became an arrest: today's banner and flow, back on your feet at once.
		health.revive(0.5)
		_down_handled = false
		return
	if cost.applied:
		GameState.toast.emit(Outcomes.banner(outcome, cost))
	frozen = true
	set_blocking(false)
	set_aiming(false)
	_down_way = Vector3.ZERO
	_face_down = false
	if source is Node3D and source.is_inside_tree() and is_inside_tree():
		_down_way = (source.global_position - global_position) * Vector3(1, 0, 1)
		_face_down = _down_way != Vector3.ZERO and Thrown.from_behind(_body, _down_way)
		if _face_down:
			_down_way = -_down_way  # from behind: on the face, away from whoever it was
	if _model:
		Art.play(_model, &"fall_dead" if outcome == &"killed" else &"fall_front" if _face_down else &"fall_ko", 1.0, 0.1)
	get_tree().create_timer(respawn_delay, false).timeout.connect(_finish_down.bind(outcome, cost))

## After the fall: move a dead player to the nearest owned business (or the lockup),
## and get back up. The cost was applied when they went down.
func _finish_down(outcome: StringName, cost: Dictionary) -> void:
	if not is_inside_tree():
		return
	if cost.respawn == &"nearest_owned_or_safe":
		global_position = respawn_point()
		velocity = Vector3.ZERO
		last_ground = global_position
		get_tree().call_group("tiles", "focus", Vector2(global_position.x, global_position.z))
	health.revive(1.0 if outcome == &"killed" else 0.5)
	frozen = false
	_down_handled = false
	if _model:
		Art.play(_model, &"get_up_front" if _face_down and outcome != &"killed" else &"get_up", 1.0, 0.0 if outcome == &"killed" else 0.1)
		_rising = GET_UP_TIME
		health.rising = GET_UP_TIME

## Where a killed player wakes: in front of the nearest business you own, else the
## lockup, else where you last stood.
func respawn_point() -> Vector3:
	var best: Node3D = null
	var best_d := INF
	for group in ["businesses", "safe_spots"]:
		for n in get_tree().get_nodes_in_group(group):
			if group == "businesses" and not n.owned:
				continue
			var d := global_position.distance_to(n.global_position)
			if d < best_d:
				best_d = d
				best = n
		if best != null:
			return best.global_position + best.global_transform.basis.z * 2.0 + Vector3(0, 0.6, 0)
	return last_ground + Vector3(0, 0.5, 0)

## Where a save made now should put the player back. A killed player lying in the 4 s
## fall has already paid the cost; they wake at respawn_point(), so a save (or a quit)
## in that window keeps that spot, not the place they died.
func save_spot() -> Vector3:
	if health != null and health.is_down() and health.outcome() == &"killed":
		return respawn_point()
	return global_position

## The health a save made now should bring back. Someone lying on the ground has paid for it already
## and comes back as they get up from it (_finish_down).
func save_health() -> float:
	if not health.is_down():
		return health.hp
	return health.max_hp * (1.0 if health.outcome() == &"killed" else 0.5)

## A save was read into GameState: the inventory follows it, so a cold Continue keeps
## the weapons and rounds that were saved instead of the launch defaults.
func _on_state_loaded() -> void:
	inventory.load_save(GameState.weapons, GameState.ammo)
	health.hp = minf(GameState.hp, health.max_hp)

## Mirrors the inventory into GameState, which is what the save writes.
func _sync_inventory() -> void:
	var d := inventory.to_save()
	GameState.weapons = d.weapons
	GameState.ammo = d.ammo

## Swings the weapon in hand (fists if the gun is out or the slot is empty) at whoever
## is in front: turns to face the nearest fightable in reach, steps up to them, and plays the
## combo's punch or swing. The blow itself lands when the fist arrives (_land_blow), a tenth
## of a second later; blow_landed then says what it did. Returns &"swing", or &"" if no swing
## could start (down, blocking, aiming, or the last swing isn't over).
func attack() -> StringName:
	if frozen or blocking or aiming or _rising > 0.0 or vehicle != null or _swing_cool > 0.0 or not _blow.is_empty():
		return &""
	var w := WeaponCatalog.by_id(inventory.current)
	if w.is_empty() or w.kind != "melee":
		w = WeaponCatalog.by_id("fists")
	var step := Melee.combo_step(_combo, _since_swing, float(w.rate))
	_combo = step
	_since_swing = 0.0
	_swing_cool = float(w.rate)
	_swing_asked = 0.0
	var facing := _swing_facing()
	# Turn to the nearest target just out of reach in front, so a swing near someone lands.
	var near := Targeting.prefer_fighters(Melee.hit_targets(global_position, facing, float(w.range) + SNAP_EXTRA, 150.0, _fightables()))
	var anim := Melee.swing_anim(w.id, step, _last_swing)
	_last_swing = anim
	var after := Melee.contact_after(anim)
	_lunge = Vector3.ZERO
	if not near.is_empty():
		var to: Vector3 = near[0].global_position - global_position
		to.y = 0.0
		if to.length() > 0.05:
			facing = to.normalized()
			_lunge = facing * clampf((to.length() - float(w.range) * CLOSE) / after, 0.0, LUNGE)
	_body.rotation.y = atan2(facing.x, facing.z)
	if _model:
		_model.rotation.y = _body.rotation.y
		Melee.swing(_model, anim, after)
	Melee.play_sound(self, "whoosh", -10.0)
	_blow = {"weapon": w, "step": step, "facing": facing, "anim": anim, "left": after}
	return &"swing"

## Counts down to the moment a swing lands, and swings again if that was asked for during the last one.
func _swing_tick(delta: float) -> void:
	if not _blow.is_empty():
		_blow.left -= delta
		if _blow.left <= 0.001:
			_land_blow()
	_swing_asked = maxf(0.0, _swing_asked - delta)
	if _swing_asked > 0.0 and _swing_cool <= 0.0:
		attack()

## The fist or the bat arrives: the nearest target in the arc with a clear line of sight takes
## it, feels it and is heard, all in this moment. A staggered one is taken down at once.
func _land_blow() -> void:
	var blow := _blow
	_blow = {}
	_lunge = Vector3.ZERO
	var result: StringName = &"miss"
	if not frozen and vehicle == null:
		# A walker in the way never takes a blow meant for a fighter.
		var hits := Targeting.prefer_fighters(Melee.hit_targets(global_position, blow.facing, float(blow.weapon.range), SWING_ARC,
			_fightables(), get_world_3d().direct_space_state, [get_rid()]))
		if not hits.is_empty():
			result = Melee.strike(hits[0], blow.weapon, blow.step, self)
			var hard: bool = result == &"takedown" or blow.step == Melee.COMBO_STEPS - 1 or blow.weapon.get("knockdown", false)
			if result == &"":
				result = &"miss"
			else:
				if result != &"car":
					Melee.impact(self, hits[0], blow.anim, hard)
				Melee.play_sound(self, "hit", -1.0 if hard else -5.0, 0.8 if hard else 1.0)
				jolt(0.5 if hard else 0.32)
	blow_landed.emit(result)

## Shakes the view a little: 0.3 for a punch, 1 for the worst.
func jolt(amount: float) -> void:
	_shake = clampf(maxf(_shake, amount), 0.0, 1.0)

## A blow pushes the player back, `way` in m/s; it dies away in a step or two.
func shove(way: Vector3) -> void:
	if not frozen and vehicle == null:
		_shove = Vector3(way.x, 0.0, way.z)

## Hurt: the body and the view show it. What it costs is the Health's business.
func _on_hurt(_amount: float, kind: int, source: Node) -> void:
	if vehicle != null or health.is_down():
		return
	jolt(0.45)
	if kind != Health.DamageKinds.MELEE and source is Node3D:
		var sway := Sway.of(_model)
		if sway:
			sway.hit((global_position - (source as Node3D).global_position) * Vector3(1, 0, 1), 1.0)
	if _model and _blow.is_empty() and not blocking and not aiming:
		Art.play(_model, &"hit_head" if kind == Health.DamageKinds.MELEE and randf() < 0.5 else &"hit", 1.2, 0.05)

## Where a swing goes before turning to a target: the way you're pushing the stick or
## keys, else the way the camera looks.
func _swing_facing() -> Vector3:
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := _pivot.global_transform.basis * Vector3(input.x, 0, input.y)
	if input == Vector2.ZERO:
		dir = -_pivot.global_transform.basis.z
	dir.y = 0
	return dir.normalized() if dir.length() > 0.01 else Vector3(sin(_body.rotation.y), 0, cos(_body.rotation.y))

## Raises or drops the guard. While it is up, melee blows land at half and you move
## slowly and can't swing; the block pose holds until you let go.
func set_blocking(on: bool) -> void:
	if on and (frozen or aiming or _rising > 0.0 or vehicle != null):
		return
	if on == blocking:
		return
	blocking = on
	health.blocking = on
	if _model:
		if on:
			Art.play(_model, &"block", 1.0, 0.08)
		else:
			Art.animate(_model, false)

## True with the gun as the weapon in hand.
func gun_in_hand() -> bool:
	return inventory.gun != "" and inventory.current == inventory.gun

## Raises or lowers the gun. Aiming needs the gun in hand and the player on their feet;
## raising it drops a guard and snaps a lock to the nearest target in view
## (Targeting.best), or leaves free aim with the crosshair if there is none.
func set_aiming(on: bool) -> void:
	on = on and not frozen and _rising <= 0.0 and vehicle == null and gun_in_hand()
	if on == aiming:
		return
	aiming = on
	if on:
		set_blocking(false)
		lock_on(_acquire())
		if _model:
			Art.play(_model, &"pistol_aim", 1.0, 0.1)
	else:
		locked = null
		if _model:
			Art.animate(_model, false)

## Sideways mouse travel (pixels) while locked. A firm pull, over LOCK_BREAK in about one
## go, lets go into free aim; the tally drains at LOCK_PULL_DECAY a second, so small
## corrections spread over time keep the lock.
func pull_lock(dx: float) -> void:
	if locked == null:
		return
	_lock_pull += absf(dx)
	if _lock_pull > LOCK_BREAK:
		lock_on(null)

## Takes a lock on `target` (null for free aim).
func lock_on(target: Node3D) -> void:
	locked = target
	_lock_pull = 0.0

## The target a fresh lock would take: the nearest fightable in the view cone, in the
## gun's range, with a clear line. Null if there is none.
func _acquire() -> Node3D:
	return Targeting.best(global_position + MUZZLE, _view_dir(), _fightables(), _gun_range(), LOCK_ANGLE,
		get_world_3d().direct_space_state, [get_rid()])

## Switch target: the next one along, left to right across the view, round to the
## first; a lone target stays locked.
func cycle_target() -> void:
	if not aiming:
		return
	var ordered := Targeting.visible_targets(global_position + MUZZLE, _view_dir(), _fightables(), _gun_range(),
		LOCK_ANGLE * 1.5, get_world_3d().direct_space_state, [get_rid()])
	ordered = Targeting.prefer_fighters(ordered)
	if locked != null and not ordered.has(locked) and Targeting.still_valid(global_position + MUZZLE, locked, _gun_range()):
		ordered.append(locked)  # a lock you've circled out of the cone still counts
	var next := Targeting.cycle(locked, ordered)
	if next != null:
		lock_on(next)

func _fightables() -> Array:
	return get_tree().get_nodes_in_group("fightable").filter(func(n): return n != self)

func _gun_range() -> float:
	return float(WeaponCatalog.by_id(inventory.gun).get("range", 0.0)) if inventory.gun != "" else 0.0

## Where the camera looks, flat or not.
func _view_dir() -> Vector3:
	return -_steady.basis.z

## Which way a shot goes: at a locked target's chest; else at whatever is in the middle
## of the screen (the crosshair), found by a ray from the camera, so the over-the-shoulder
## view and the shot agree.
func aim_direction() -> Vector3:
	var muzzle := global_position + MUZZLE
	if locked != null and is_instance_valid(locked):
		return (Targeting.aim_point(locked) - muzzle).normalized()
	var fwd := _view_dir()
	var cam := _steady.origin
	var far := cam + fwd * (_gun_range() + ARM_LENGTH)
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(cam, far, Gun.SHOT_MASK, [get_rid()]))
	var point: Vector3 = far if hit.is_empty() else hit.position
	var tire := Tires.in_line(get_tree(), cam, point, hit.get("collider"))
	if not tire.is_empty():
		point = tire.point
	var dir := point - muzzle
	if dir.length() < 0.5 or dir.dot(fwd) <= 0.0:
		return fwd
	return dir.normalized()

## Fires the gun in hand: aimed, at the lock or the crosshair; from the hip (not aiming),
## level and straight ahead where the camera looks. Spends a round (an empty magazine reloads
## instead), turns the body to the shot, and the shot is heard: heat, walkers run,
## fighters within 60 m come (StreetRules.gunfire). Shooting at a locked-on cop is a
## Manhunt. Returns Gun.fire's result, or {}
## if no shot went off (no gun, down, the guard up, empty, or the last shot or reload isn't done).
func shoot() -> Dictionary:
	if frozen or blocking or vehicle != null or not gun_in_hand() or _fire_cool > 0.0:
		return {}
	if inventory.in_mag() <= 0:
		reload()
		return {}
	var w := WeaponCatalog.by_id(inventory.gun)
	inventory.fire_round()
	_fire_cool = float(w.rate)
	_since_shot = 0.0
	var dir := aim_direction() if aiming else _hip_dir()
	var muzzle := global_position + MUZZLE
	var res := Gun.fire(muzzle, dir, get_world_3d().direct_space_state, [get_rid()], w, self)
	_face(dir)
	if _model:
		Art.play(_model, &"pistol_fire", 1.0, 0.0)
	Gun.effects(get_parent(), Held.muzzle(_model, muzzle + Vector3(dir.x, 0, dir.z).normalized() * 0.45), res.point)
	_kick = GUN_KICK
	jolt(0.3)
	Gun.play_shot(self)
	StreetRules.gunfire(get_tree(), global_position)
	# Shooting at a locked-on cop is assaulting an officer even when it misses; a hit
	# is counted by the cop itself (cop.gd), like a punch.
	if aiming and locked != null and is_instance_valid(locked) and locked.is_in_group("cops"):
		GameState.add_heat_event(&"assault_cop")
	return res

## Fills the magazine from the spare rounds; the gun can't fire until it's done.
## False if there was nothing to reload (or no gun in hand).
func reload() -> bool:
	if frozen or blocking or vehicle != null or not gun_in_hand() or not inventory.reload():
		return false
	_fire_cool = Gun.RELOAD_TIME
	if _model:
		Art.play(_model, &"pistol_reload", 1.66 / Gun.RELOAD_TIME, 0.1)
	return true

## A shot from the hip: level, the way the camera faces (the resting camera tilts down,
## and a hip shot shouldn't go into the pavement).
func _hip_dir() -> Vector3:
	var v := _view_dir()
	v.y = 0.0
	return v.normalized() if v.length() > 0.01 else Vector3(sin(_body.rotation.y), 0, cos(_body.rotation.y))

## For a hustle the player goes to `place` by themselves and turns to `work` there (both
## Callables that give a spot in the world). The errand returned says when they are there.
func send(place: Callable, work: Callable, speed := 3.0) -> Errand:
	let_go()
	errand = Errand.new(place, work, speed)
	return errand

## The errand is over, and the hand comes back.
func let_go() -> void:
	if errand != null:
		errand.over = true
		errand = null
	var arm := Reach.of(_model, false)
	if arm:
		arm.back()

## The right hand goes out to `where`, a Callable that gives a spot in the world.
func reach(where: Callable, grip := false) -> SkeletonModifier3D:
	var arm := Reach.of(_model)
	if arm:
		arm.to(where, grip)
	return arm

## One of the moves for a hustle, with the feet staying put for `hold` seconds after it began.
func play_move(clip: StringName, hold := 0.0) -> void:
	_rising = maxf(_rising, hold)
	if _model:
		Art.play(_model, clip)

func figure() -> Node3D:
	return _model

func _on_errand(delta: float) -> Vector2:
	errand.secs += delta
	var go: Vector2 = errand.way(global_position)
	var to: Vector3 = errand.facing(global_position) if errand.close(global_position) else Vector3(go.x, 0, go.y)
	if to.length() > 0.05:
		_body.rotation.y = lerp_angle(_body.rotation.y, atan2(to.x, to.z), 1.0 - exp(-TURN * delta))
		if _model:
			_model.rotation.y = _body.rotation.y
	return go

## Walking there like anybody, then small steps beside the work (steps.gd).
func _errand_feet(delta: float) -> void:
	var hs := Vector2(velocity.x, velocity.z).length()
	Look.move(_model, 0.0 if errand.close(global_position) else hs)
	Ground.follow(_model, global_position, delta)
	Steps.walk(_model, hs)

## Turns the body (and model) to face along dir on the ground.
func _face(dir: Vector3) -> void:
	if Vector2(dir.x, dir.z).length() < 0.01:
		return
	_body.rotation.y = atan2(dir.x, dir.z)
	if _model:
		_model.rotation.y = _body.rotation.y

## Brings held actions in line with what is actually held, every frame. A key let go
## while the game was paused or the window was out of focus never sends its release
## here, and the guard, the aim or a stash hold would stay stuck on.
func sync_held_actions() -> void:
	set_blocking(Input.is_action_pressed("block") and not frozen)
	set_aiming(Input.is_action_pressed("aim") and not frozen)
	if _stash_hold > 0.0 and not Input.is_action_pressed("stash"):
		_stash_hold = 0.0
		_stash_done = false
	if _use_hold > 0.0 and not Input.is_action_pressed("interact"):
		# The release came while paused or unfocused (it would have reached
		# _unhandled_input otherwise): cancel, never a tap on resume.
		cancel_use_hold()

## Keeps a lock honest each frame (a target that went down, ran out of range or behind
## a wall is let go for the next nearest), turns the view onto it, and keeps the gun up
## in the aiming pose between shots.
func _update_aim(delta: float) -> void:
	_aim_blend = move_toward(_aim_blend, 1.0 if aiming else 0.0, AIM_BLEND * delta)
	_lock_pull = move_toward(_lock_pull, 0.0, LOCK_PULL_DECAY * delta)
	if not aiming:
		return
	if locked != null and not Targeting.still_valid(global_position + MUZZLE, locked, _gun_range(),
			get_world_3d().direct_space_state, [get_rid()]):
		# A lock that drops (the target went down) moves on to another fighter only: it
		# never swings onto a walker nearby, which a fresh aim may (when no fighter is in view).
		var next := _acquire()
		lock_on(null if next != null and (next.is_in_group("pedestrians") or next.is_in_group("regulars")) else next)
	if locked != null:
		var to := Targeting.aim_point(locked) - global_position
		if Vector2(to.x, to.z).length() > 0.3:
			_pivot.rotation.y = lerp_angle(_pivot.rotation.y, atan2(-to.x, -to.z), clampf(delta * LOCK_TURN, 0.0, 1.0))
	if _model:
		var ap := Art.anim_player(_model)
		if ap != null and not ap.is_playing():
			Art.play(_model, &"pistol_aim", 1.0, 0.1)

func _process(delta: float) -> void:
	sync_held_actions()
	stash_tick(delta)
	use_tick(delta)
	_swing_cool = maxf(0.0, _swing_cool - delta)
	_fire_cool = maxf(0.0, _fire_cool - delta)
	_since_swing += delta
	_since_shot += delta
	_swing_tick(delta)
	if errand != null and (aiming or blocking or vehicle != null or not _blow.is_empty() or health.is_down()):
		let_go()  # something else came up
	_show_weapon()
	_update_aim(delta)
	var hud = get_tree().get_first_node_in_group("hud")
	if vehicle != null:
		_climb_in(delta)
		_seat_visual()
		if hud:
			if hud.inventory != inventory:
				hud.bind_player(inventory, health)
			hud.set_vehicle(vehicle)
			hud.set_prompt(prompt_lines([Garage.offer(vehicle), "%s: Get out%s" % [Controls.drive_key(), " (wrecked)" if vehicle.is_wrecked() else ""]]))
		return
	_place_camera(delta, drawn_position(Engine.get_physics_interpolation_fraction()))
	if _boarding != null:
		_step_out(delta, drawn_position(Engine.get_physics_interpolation_fraction()))
	if hud:
		if hud.inventory != inventory:
			hud.bind_player(inventory, health)
		hud.set_vehicle(null)
		hud.set_prompt(_foot_prompt())

## The weapon in hand is there to see, but for at the wheel.
func _show_weapon() -> void:
	var want: String = "" if vehicle != null or _boarding != null or errand != null else inventory.current
	if want != _in_hand and _model:
		_in_hand = want
		Held.show(_model, want)

## The prompt on foot: the nearest thing to use, and a car in reach to get into.
func _foot_prompt() -> String:
	if frozen:
		return ""
	var t = nearest_interactable()
	var parts: Array[String] = []
	if t != null:
		parts.append(t.prompt(self))
	var car := nearest_car()
	if car != null:
		parts.append(EnterExit.prompt(car))
	return prompt_lines(parts)

const PROMPT_LINES := 3
const BESIDE := 44  # letters: a line this short has room for the car beside it

## What there is to do here and the car in reach, in no more than PROMPT_LINES lines.
static func prompt_lines(parts: Array[String]) -> String:
	var lines: PackedStringArray = "\n".join(parts.filter(func(s): return s != "")).split("\n")
	if parts.size() > 1 and lines.size() > 1:
		var car := lines[-1]
		for i in lines.size() - 1:
			if lines[i].length() <= BESIDE:
				lines[i] += "    " + car
				lines.remove_at(lines.size() - 1)
				break
	return "\n".join(lines)

# ---------------------------------------------------------------- cars

## The outline the player stays inside (world/outline.gd; main.gd sets it); empty for no edge.
static var edge := PackedVector2Array()

## True if nobody and nothing stands at p, a parked car included.
func _room_to_stand(p: Vector2, _along: Vector2) -> bool:
	var body := CapsuleShape3D.new()
	body.radius = 0.45
	body.height = 1.6
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = body
	q.transform = Transform3D(Basis(), Vector3(p.x, 1.1, p.y))
	q.collision_mask = collision_mask | 2
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()

func _stay_in() -> void:
	var xz := Vector2(global_position.x, global_position.z)
	if not edge.is_empty() and Waterfront.is_wet(xz):
		# Over the railing somehow, or put there: back on the promenade, none the worse.
		var dry := Waterfront.dry_spot(xz, Placement.new(get_world_3d(), null, []), _room_to_stand)
		global_position = Vector3(dry.x, 0.3, dry.y)
		velocity = Vector3.ZERO
		return
	var held := keep_in(global_position, velocity, edge)
	if held[0] != global_position:
		global_position = held[0]
		velocity = held[1]

## [position, velocity] of someone at `at` going at `vel`, kept inside `area`: at its line,
## with nothing left of the speed outwards, so they slide along it.
static func keep_in(at: Vector3, vel: Vector3, area: PackedVector2Array) -> Array:
	var xz := Vector2(at.x, at.z)
	var kept := Outline.nearest_within(area, xz)
	if kept == xz:
		return [at, vel]
	var out := (xz - kept).normalized()
	var going := maxf(Vector2(vel.x, vel.z).dot(out), 0.0)
	return [Vector3(kept.x, at.y, kept.y), vel - Vector3(out.x, 0, out.y) * going]

## True while driving.
func in_vehicle() -> bool:
	return vehicle != null

## The car in reach that F would get into, or null.
func nearest_car() -> Node3D:
	if vehicle != null or not is_inside_tree():
		return null
	return EnterExit.nearest(get_tree(), global_position)

## Gets into `car` (a parked car, a traffic car, or a drivable one): steals or carjacks it
## as needed (enter_exit.gd), sits in it and hands the view to the chase camera.
## False if it can't be done now (down, busy, already driving, or the car can't be taken).
func enter_car(car: Node3D) -> bool:
	if frozen or vehicle != null or health.is_down() or car == null:
		return false
	set_blocking(false)
	set_aiming(false)
	_stash_hold = 0.0
	_use_hold = 0.0
	var d := EnterExit.take(car, self)
	if d == null:
		return false
	vehicle = d
	_shape.set_deferred("disabled", true)
	# The body's shape only goes off at the end of the frame; until then it sits in the
	# seat inside the car's box, and the car's first step would push itself off it,
	# down through the street. The car never collides with its own driver.
	if d is PhysicsBody3D:
		(d as PhysicsBody3D).add_collision_exception_with(self)
	velocity = Vector3.ZERO
	var from := d.global_transform.affine_inverse() * global_position
	var facing := angle_difference(d.global_rotation.y, _model.global_rotation.y if _model else 0.0)
	_nearby.clear()
	_footsteps(0.0)
	global_transform = d.global_transform * Transform3D(Basis(), d.seat())
	if _car_cam == null:
		_car_cam = CarCamera.new()
		_car_cam.name = "CarCamera"
		add_child(_car_cam)
	_body.rotation.y = 0.0
	if _model:
		_model.rotation.y = 0.0
		var sway := Sway.of(_model)
		if sway:
			sway.lean(Vector2.ZERO)
		_model.position.y = 0.0
		_boarding = Boarding.into(d, _model, from, facing)
		if d.has_meta("driver_out"):  # they come out of this door first
			_boarding.wait = d.get_meta("driver_out")
			d.remove_meta("driver_out")
	_car_cam.follow(d, _cam.global_transform, _boarding.total() if _boarding else 0.01)
	_car_cam.current = true
	_seat_visual()
	return true

## Gets out of the car onto open ground beside it (drivable_car.gd's vacate). With
## `force` (a bust or a knockout) a spot is always found. False if there is no room
## (still in the car) or not in one.
func exit_car(force := false, show := true) -> bool:
	if vehicle == null:
		return false
	var car := vehicle
	var spot: Vector3 = car.vacate(force)
	if spot == car.NO_SPOT:
		GameState.toast.emit("No room to get out here.")
		return false
	var seated := _boarding == null
	var going: Vector3 = car.global_basis.z * float(car.speed) if not force and "speed" in car else Vector3.ZERO
	vehicle = null
	if car is PhysicsBody3D:
		(car as PhysicsBody3D).remove_collision_exception_with(self)
	var fwd := car.global_basis.z
	_forget_floor()
	global_transform = Transform3D(Basis(), spot + Vector3(0, 0.05, 0))
	velocity = Vector3.ZERO
	last_ground = global_position
	_tick_from = global_position
	_tick_to = global_position
	_shape.set_deferred("disabled", false)
	_visual.transform = Transform3D()
	face_yaw(atan2(-fwd.x, -fwd.z))  # the view keeps looking the way the car faced
	_body.rotation.y = atan2(fwd.x, fwd.z)
	_cam.current = true
	if _car_cam:
		_car_cam.current = false
	if _model:
		Look.stand(_model)
		_model.rotation.y = _body.rotation.y
		_model.position.y = Ground.height_at(Vector2(spot.x, spot.z))
		Look.move(_model, 0.0)
		_climb_out(car, spot, seated and show, going.length() > TUMBLE_FROM)
	if _car_cam:
		_out = 1.0
		_out_from = _car_cam.global_transform
	_place_camera(0.0, global_position)
	if going.length() > TUMBLE_FROM:
		_roll(going, (spot - car.global_position) * Vector3(1, 0, 1))
	return true

## Out by the door they now stand beside, if there is one; the feet are theirs once they are out.
func _climb_out(car: Node3D, spot: Vector3, show: bool, leaping: bool) -> void:
	if _boarding != null:  # still on the way in
		car.body.open_door(_boarding.side, false)
		_boarding = null
	var at := car.global_transform.affine_inverse() * spot
	if not show or health.is_down() or absf(at.z) > 2.0 or absf(at.x) > car.EXIT_SIDE + 0.1:
		return
	_boarding = Boarding.out_of(car, _model, signf(at.x), leaping)
	_model.position.y = 0.0
	_rising = _boarding.total()

## Where the body is seen on the way out of `car`, between its seat and where they stand.
func _step_out(delta: float, drawn: Vector3) -> void:
	var car = _boarding.car  # untyped: it may be gone
	if not is_instance_valid(car) or car.is_queued_for_deletion() or health.is_down() or _rising <= 0.0 and not _boarding.leap:
		_boarding.t = INF
	else:
		_boarding.step(delta)
	if _boarding.done():
		if is_instance_valid(car):
			car.body.open_door(_boarding.side, false)
		_boarding = null
		_visual.transform = Transform3D(Basis(), _visual.position)
		Look.stand(_model)
		_model.position.y = Ground.height_at(Vector2(global_position.x, global_position.z))
		return
	var there := Transform3D(_model.basis.orthonormalized(), drawn + Vector3(0, Ground.height_at(Vector2(drawn.x, drawn.z)), 0))
	var at: Transform3D = car.seen_transform() * car.body.lean() * _boarding.pose()
	_visual.global_transform = at.interpolate_with(there, _boarding.landed()) * Transform3D(_model.basis.orthonormalized().inverse(), Vector3.ZERO)

## What jumping out at `speed` m/s costs, in health.
static func tumble_hurt(speed: float) -> float:
	return maxf(absf(speed) - TUMBLE_FROM, 0.0) * TUMBLE_HURT

## Out of a car that was still going: over the shoulder along the street, away from the car, and
## hurt by how fast it went.
func _roll(going: Vector3, off: Vector3) -> void:
	var fast := going.length()
	_tumble = TUMBLE_TIME
	_tumble_way = (going.normalized() + off.normalized() * TUMBLE_ASIDE).normalized() * minf(fast, TUMBLE_FAST)
	frozen = true
	health.take(minf(tumble_hurt(fast), health.hp - TUMBLE_LEAVES), Health.DamageKinds.MELEE, null)
	jolt(clampf(fast / 20.0, 0.4, 1.0))
	Melee.play_sound(self, "hit", -4.0, 0.7)
	_face(_tumble_way)
	if _model:
		Art.play(_model, &"roll", 1.46 / TUMBLE_TIME, 0.05)

## One step of the roll. The feet are theirs again once it is over, unless they went down in it.
func _tumble_step(delta: float) -> void:
	_tumble -= delta
	if health.is_down():
		_tumble = 0.0
	var left := clampf(_tumble / TUMBLE_TIME, 0.0, 1.0)
	velocity.x = _tumble_way.x * left
	velocity.z = _tumble_way.z * left
	if _tumble <= 0.0 and not health.is_down():
		frozen = false

## Forgets what the player last stood on. They don't move by themselves while driving, so that
## is still whatever they got in from; if it was another car's roof, their first step on foot
## would throw them off at the speed that car has by now, wherever it is.
func _forget_floor() -> void:
	var layers := platform_floor_layers
	platform_floor_layers = 0  # a floor on no layer hands on no speed
	velocity = Vector3.ZERO
	move_and_slide()
	platform_floor_layers = layers
	velocity = Vector3.ZERO

## Out of the car whatever happens: for a bust, a knockout or a death in the driving seat.
func force_exit() -> void:
	exit_car(true, false)

## F: out of the car if in one, else into the car in reach. A wreck always lets you
## out (forced), even with no clear spot beside it: it won't drive you anywhere else.
func toggle_car() -> bool:
	if vehicle != null:
		return exit_car(vehicle.is_wrecked())
	var car := nearest_car()
	return car != null and enter_car(car)

## The driving controls this physics step, for drivable_car.gd: [throttle, steer,
## handbrake]. Forward/back keys or the left stick, plus the triggers on a controller
## (RT gas, LT brake), and the handbrake key.
func drive_controls() -> Array:
	if _boarding != null:
		return [0.0, 0.0, true]
	var throttle := Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
	throttle += Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)
	var steer := Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
	return [clampf(throttle, -1.0, 1.0), clampf(steer, -1.0, 1.0), Input.is_action_pressed("handbrake")]

## Draws the body in the driving seat, at the car's drawn position this frame.
func _seat_visual() -> void:
	_visual.visible = true
	if vehicle == null or not is_instance_valid(vehicle):
		return
	var at: Transform3D = _boarding.pose() if _boarding else Transform3D(Basis(), vehicle.seat())
	_visual.global_transform = vehicle.seen_transform() * vehicle.body.lean() * at

## Getting in: from beside the car into the seat.
func _climb_in(delta: float) -> void:
	if _boarding == null:
		return
	_boarding.step(delta)
	if _boarding.done():
		_boarding = null

## Where the camera looks, in radians.
func look_yaw() -> float:
	return _pivot.rotation.y

func face_yaw(yaw: float) -> void:
	# Turn the camera (and so the walking direction) to this yaw, in radians.
	_pivot.rotation.y = yaw

func _unhandled_input(event: InputEvent) -> void:
	# A trigger tells every millimetre it moves, each past the middle as a press: one pull, one
	# shot. Noted in a car too, where it is the gas, so getting out with it down doesn't fire.
	var fires := event.is_action_pressed("fire")
	if event is InputEventJoypadMotion and event.is_action("fire"):
		var was := _trigger
		_trigger = fires
		fires = fires and not was
	if event.is_action_pressed("enter_vehicle") and not frozen:
		if _boarding == null:  # one thing at a time
			toggle_car()
		return
	if vehicle != null:
		if event.is_action_pressed("interact") and not frozen:
			Garage.serve(vehicle)
			return
		# Driving: the car reads the move keys itself; the mouse looks around.
		if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and _car_cam:
			var sens: float = Settings.get_value("mouse_sensitivity")
			_car_cam.look(-event.relative.x * sens, (-1.0 if Settings.get_value("invert_y") else 1.0) * event.relative.y * sens)
		elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED \
				and QuietRun.may_capture_mouse():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if event.is_action_pressed("stash"):
		stash_press()
		return
	if event.is_action_released("stash"):
		stash_release()
		return
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED \
			and QuietRun.may_capture_mouse():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED  # the click that takes the mouse back isn't a punch
		return
	# The left mouse is both attack and fire: with the gun in hand it fires.
	if fires and gun_in_hand() and not frozen:
		shoot()
		return
	if event.is_action_pressed("attack") and not frozen:
		if attack() == &"" and _swing_cool <= SWING_EARLY:
			_swing_asked = SWING_EARLY + 0.05
		return
	if event.is_action_pressed("reload") and not frozen:
		reload()
		return
	if event.is_action_pressed("lock_cycle") and aiming:
		cycle_target()
		return
	if event.is_action_pressed("aim"):
		set_aiming(true)
		return
	if event.is_action_pressed("block"):
		set_blocking(true)
		return
	if event.is_action_released("block"):
		set_blocking(false)
		return
	if event.is_action_pressed("weapon_next") and not frozen:
		inventory.next()
		return
	if event.is_action_pressed("weapon_prev") and not frozen:
		inventory.prev()
		return
	if event.is_action_released("interact"):
		use_release()
		return
	if event.is_action_pressed("interact") and not frozen:
		var t = nearest_interactable()
		if t:
			use_press(t)
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens: float = Settings.get_value("mouse_sensitivity")
		if locked != null:
			# The lock holds the view; a firm sideways pull lets go into free aim.
			pull_lock(event.relative.x)
		else:
			_pivot.rotation.y -= event.relative.x * sens
		_tilt(event.relative.y * sens)
	elif event is InputEventMouseButton and event.pressed and QuietRun.may_capture_mouse():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

## Tilts the camera up or down; positive amounts look down unless invert Y is on.
func _tilt(amount: float) -> void:
	if Settings.get_value("invert_y"):
		amount = -amount
	_arm.rotation.x = clamp(_arm.rotation.x - amount, -1.2, 0.4)

## Gravity and jumping. A jump pressed a moment before landing or just after an edge still counts.
func _leap(delta: float) -> void:
	_jump_asked = JUMP_EARLY if Input.is_action_just_pressed("jump") else maxf(0.0, _jump_asked - delta)
	if is_on_floor():
		_air_t = 0.0
		_leapt = false
	else:
		_air_t += delta
		velocity.y -= _gravity * PULL * delta
	if _jump_asked > 0.0 and not frozen and _rising <= 0.0 and not _leapt and _air_t <= JUMP_LATE:
		_jump_asked = 0.0
		_leapt = true
		velocity.y = jump_velocity
		if _model and not blocking and not aiming and _blow.is_empty():
			Art.play(_model, &"jump", 1.0, 0.06)

## The moves of a jump or a fall, after this step's movement. True while they are the ones to show.
func _in_air(hs: float) -> bool:
	var ap := Art.anim_player(_model)
	if ap == null or not ap.has_animation(&"jump_air"):
		return false
	if not is_on_floor():
		_fall = velocity.y
		if (_leapt or _air_t > 0.25) and (not ap.is_playing() or not ap.current_animation in ["jump", "jump_air", "punch_1", "punch_2", "punch_3", "swing_1", "swing_2", "baton_1", "baton_2", "hit", "hit_head"]):
			ap.play(&"jump_air", 0.25)
			ap.speed_scale = 1.0
		return _leapt or _air_t > 0.25
	if _fall < -2.5:
		var sway := Sway.of(_model)
		if hs <= Look.STILL and ap.current_animation in ["jump", "jump_air", ""]:
			Art.play(_model, &"jump_land", 1.0, 0.05)
		elif sway:
			sway.land(-_fall)
	_fall = 0.0
	return false

func _physics_process(delta: float) -> void:
	if vehicle != null:
		# The car carries the player along (drivable_car.gd places them in the seat).
		if not is_instance_valid(vehicle):
			vehicle = null
			_forget_floor()
			_shape.set_deferred("disabled", false)
			_cam.current = true
		else:
			var look := stick_look(Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)))
			if look != Vector2.ZERO and _car_cam:
				_car_cam.look(-look.x * stick_sensitivity * delta, look.y * stick_sensitivity * delta)
			_footsteps(0.0)
			_end_tick()
			return
	_leap(delta)

	_arm_ready = true
	# Right stick looks around, like the mouse.
	var look := stick_look(Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)))
	if look != Vector2.ZERO:
		if locked != null and absf(look.x) > 0.6:
			lock_on(null)  # a firm push on the stick lets go of a lock into free aim
		if locked == null:
			_pivot.rotation.y -= look.x * stick_sensitivity * delta
		_tilt(look.y * stick_sensitivity * delta)

	if frozen:
		velocity.x = 0
		velocity.z = 0
		if errand != null:
			var go := _on_errand(delta)
			velocity.x = go.x
			velocity.z = go.y
		if health.is_down() and _down_way != Vector3.ZERO:
			_face(Vector3(sin(_body.rotation.y), 0, cos(_body.rotation.y)).slerp(_down_way.normalized(), 1.0 - exp(-10.0 * delta)))
		if _tumble > 0.0:
			_tumble_step(delta)
			if _model and _boarding == null:
				Ground.follow(_model, global_position, delta)
		move_and_slide()
		if errand != null and _model:
			_errand_feet(delta)
		_stay_in()
		_footsteps(0.0)
		_end_tick()
		return
	_rising = maxf(0.0, _rising - delta)
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back") if _rising <= 0.0 else Vector2.ZERO
	var dir := (_pivot.global_transform.basis * Vector3(input.x, 0, input.y))
	dir.y = 0
	# Keep how far the stick is pushed: a slight tilt walks slowly (#67). Keys give 1.
	dir = dir.normalized() * minf(input.length(), 1.0)
	var speed := sprint_speed if Input.is_action_pressed("sprint") else walk_speed
	if blocking:
		speed = walk_speed * BLOCK_SPEED
	elif aiming:
		speed = walk_speed * AIM_SPEED
	var target := Vector2(dir.x, dir.z) * speed
	if _since_swing < SWING_BACK:
		target *= SWING_SLOW
	var on_errand := errand != null and input == Vector2.ZERO
	if on_errand:
		target = _on_errand(delta)
	var flat := Vector2(velocity.x - _shoved.x, velocity.z - _shoved.z)
	var was := flat
	if _lunge != Vector3.ZERO:
		flat = Vector2(_lunge.x, _lunge.z)
	elif is_on_floor():
		flat = approach_velocity(flat, target, ground_accel, ground_decel, delta)
	elif target != Vector2.ZERO:
		flat = approach_velocity(flat, target, air_accel, 0.0, delta)  # no input in the air: keep the jump's speed
	var sway := Sway.of(_model)
	if sway:
		if sway.holding():
			flat = Vector2.ZERO
		var over := (flat - was) / delta * LEAN if is_on_floor() and _lunge == Vector3.ZERO else Vector2.ZERO
		var at := _model.global_basis.inverse() * Vector3(over.x, 0, over.y)
		sway.lean(Vector2(at.x, at.z).limit_length(LEAN_MOST))
	_shove *= exp(-Melee.PUSH_FADE * delta)
	_shoved = _shove if _shove.length() > 0.1 else Vector3.ZERO
	velocity.x = flat.x + _shoved.x
	velocity.z = flat.y + _shoved.z
	if aiming:
		_face(aim_direction())  # face the shot, strafing while you move
	elif dir != Vector3.ZERO and _since_swing >= SWING_BACK:
		_body.rotation.y = lerp_angle(_body.rotation.y, atan2(dir.x, dir.z), 1.0 - exp(-TURN * delta))
		if _model:
			_model.rotation.y = _body.rotation.y
	elif _load and _load.turning() and dir == Vector3.ZERO and _since_swing >= SWING_BACK:
		var to: Vector3 = _load.face - global_position
		_face(Vector3(sin(_body.rotation.y), 0, cos(_body.rotation.y)).slerp((to * Vector3(1, 0, 1)).normalized(), 1.0 - exp(-TURN * delta)))
	move_and_slide()
	_stay_in()
	var hs := Vector2(velocity.x - _shoved.x, velocity.z - _shoved.z).length()
	if on_errand and _model:
		_errand_feet(delta)
	elif _model and _boarding == null and not blocking and not aiming and not _in_air(hs):
		var gun := gun_in_hand()
		Look.move(_model, hs, minf(_since_shot, 99.0) < FIGHT_STANCE if gun else _since_swing < FIGHT_STANCE, &"pistol_idle" if gun else Melee.stance(inventory.current))
	if _model and _boarding == null and not on_errand:  # who is still getting out is seen in the car
		Ground.follow(_model, global_position, delta)
		if is_on_floor():
			Steps.walk(_model, Vector2(velocity.x, velocity.z).length())
	_footsteps(hs)

	if is_on_floor():
		last_ground = global_position
	if global_position.y < -20:
		# Back to the last place we stood, not the map origin, which can be inside a
		# building (#84).
		global_position = last_ground + Vector3(0, 0.5, 0)
		velocity = Vector3.ZERO
	_end_tick()
