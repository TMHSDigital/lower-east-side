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

## One line of controls for the device in use.
static func hint() -> String:
	if using_pad:
		return "Left stick move, click it to sprint, A jump, X use, RB punch, hold LB block, right stick look, Start pause and settings"
	var k := func(action: String) -> String: return KeyBindings.key_name(action)
	var keys: Array = ["move_forward", "move_left", "move_back", "move_right"].map(k)
	# Single letters read as one word (WASD); longer names need separators.
	var move: String = "".join(keys) if keys.all(func(n): return n.length() == 1) else "/".join(keys)
	return "%s move, %s sprint, %s jump, %s use, left mouse punch, hold %s block, mouse look, Esc pause and settings" % [
		move, k.call("sprint"), k.call("jump"), k.call("interact"), k.call("block")]
