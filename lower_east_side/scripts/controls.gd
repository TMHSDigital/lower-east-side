extends RefCounted
## Which input device the player is using right now, so prompts can name the right
## button: E on the keyboard, X on a controller. hud.gd feeds it every input event.

const KeyBindings := preload("res://scripts/key_bindings.gd")
const STICK_DEADZONE := 0.5  # a resting or drifting stick doesn't count as switching

static var using_pad := false

## Updates the device from one input event. Returns true if it changed.
static func note(event: InputEvent) -> bool:
	var pad := using_pad
	if event is InputEventJoypadButton and event.pressed:
		pad = true
	elif event is InputEventJoypadMotion and absf(event.axis_value) > STICK_DEADZONE:
		pad = true
	elif (event is InputEventKey and event.pressed) or event is InputEventMouseButton \
			or (event is InputEventMouseMotion and event.relative.length() > 2.0):
		pad = false
	var changed := pad != using_pad
	using_pad = pad
	return changed

## The button for "use", as the prompts show it: the bound key on a keyboard.
static func use_key() -> String:
	return "X" if using_pad else KeyBindings.key_name("interact")

## The button for the stash: the bound key on a keyboard, the d-pad down on a controller.
static func stash_key() -> String:
	return "D-pad down" if using_pad else KeyBindings.key_name("stash")

## The buttons for cycling weapons: the bound keys on a keyboard, the d-pad sides on a controller.
static func weapon_keys() -> String:
	return "D-pad left/right" if using_pad else "%s/%s" % [KeyBindings.key_name("weapon_prev"), KeyBindings.key_name("weapon_next")]

## The button for a melee swing: the left mouse button, or RB on a controller.
static func attack_key() -> String:
	return "RB" if using_pad else "Left mouse"

## The button for holding a guard: the bound key on a keyboard, LB on a controller.
static func block_key() -> String:
	return "LB" if using_pad else KeyBindings.key_name("block")

## The button for aiming the gun (held): the right mouse button, or LT.
static func aim_key() -> String:
	return "LT" if using_pad else "Right mouse"

## The button for firing: the left mouse button with the gun out, or RT.
static func fire_key() -> String:
	return "RT" if using_pad else "Left mouse"

## The button for reloading: the bound key on a keyboard, B on a controller.
static func reload_key() -> String:
	return "B" if using_pad else KeyBindings.key_name("reload")

## The button for switching the locked target: the bound key, or a right stick click.
static func lock_key() -> String:
	return "R3" if using_pad else KeyBindings.key_name("lock_cycle")

## The button for getting into and out of a car: the bound key, or Y on a controller.
static func drive_key() -> String:
	return "Y" if using_pad else KeyBindings.key_name("enter_vehicle")

## The handbrake in a car: the bound key (Space, shared with jump on foot), or A.
static func handbrake_key() -> String:
	return "A" if using_pad else KeyBindings.key_name("handbrake")

## The button for the map: the bound key on a keyboard, Back on a controller.
static func map_key() -> String:
	return "Back" if using_pad else KeyBindings.key_name("map")

## A contact's prompt before talking: use to hear what they have.
static func talk_prompt(who: String) -> String:
	return "%s: Talk to %s" % [use_key(), who]

## A contact's prompt with a job on offer: use again to take it; walking off passes.
static func take_job_prompt(title: String, pay: String) -> String:
	return "%s: Take the job: %s (%s). Walk away to pass." % [use_key(), title, pay]

## A contact's second line when they sell something: hold use to buy it.
static func buy_prompt(what: String, price: int) -> String:
	return "Hold %s: Buy %s ($%d)" % [use_key(), what, price]

## The keys to walk with, as one word if they are single letters (WASD), else with separators.
static func move_keys() -> String:
	var keys: Array = ["move_forward", "move_left", "move_back", "move_right"].map(func(a): return KeyBindings.key_name(a))
	return "".join(keys) if keys.all(func(n): return n.length() == 1) else "/".join(keys)

## One line of controls for the device in use.
static func hint() -> String:
	if using_pad:
		return "Left stick move, click it to sprint, A jump, X use, RB punch, hold LB block, hold LT aim, RT fire, B reload, R3 switch target, Y get in or out of a car, right stick look, Back map, Start pause and settings"
	var k := func(action: String) -> String: return KeyBindings.key_name(action)
	return "%s move, %s sprint, %s jump, %s use, left mouse punch or fire, hold %s block, hold right mouse aim, %s reload, %s switch target, %s get in or out of a car (%s handbrake), mouse look, %s map, Esc pause and settings" % [
		move_keys(), k.call("sprint"), k.call("jump"), k.call("interact"), k.call("block"), k.call("reload"), k.call("lock_cycle"),
		k.call("enter_vehicle"), k.call("handbrake"), k.call("map")]
