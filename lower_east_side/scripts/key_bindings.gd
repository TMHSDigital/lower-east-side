extends RefCounted
## Keyboard bindings the player can change in the pause menu. They are saved in
## the [keys] section of settings.cfg and pushed into the InputMap at startup.
## Only keyboard keys are rebound; controller buttons and the mouse buttons stay as they are.

const Settings := preload("res://scripts/settings.gd")

## Rebindable actions, in the order the pause menu lists them.
const ACTIONS := ["move_forward", "move_back", "move_left", "move_right", "sprint", "jump", "interact",
	"reload", "weapon_next", "weapon_prev", "block", "lock_cycle", "enter_vehicle", "handbrake", "stash", "map"]
const NAMES := {"move_forward": "Forward", "move_back": "Back", "move_left": "Left", "move_right": "Right",
	"sprint": "Sprint", "jump": "Jump", "interact": "Use", "reload": "Reload", "weapon_next": "Next weapon",
	"weapon_prev": "Previous weapon", "block": "Block", "lock_cycle": "Switch target",
	"enter_vehicle": "Get in/out of car", "handbrake": "Handbrake", "stash": "Stash", "map": "Map"}
## Physical keys, as project.godot binds them (the first seven) or ensure_actions adds them.
const DEFAULTS := {"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A, "move_right": KEY_D,
	"sprint": KEY_SHIFT, "jump": KEY_SPACE, "interact": KEY_E, "reload": KEY_R, "weapon_next": KEY_Q,
	"weapon_prev": KEY_Z, "block": KEY_C, "lock_cycle": KEY_TAB, "enter_vehicle": KEY_F,
	"handbrake": KEY_SPACE, "stash": KEY_G, "map": KEY_M}
## Mouse-only actions: shown in the Keys tab, not rebindable. attack and fire share the left
## button; whether the player is aiming decides which one a click is.
const MOUSE_ACTIONS := {"attack": MOUSE_BUTTON_LEFT, "aim": MOUSE_BUTTON_RIGHT, "fire": MOUSE_BUTTON_LEFT}
const MOUSE_NAMES := {"attack": "Attack: left mouse", "aim": "Aim (hold): right mouse", "fire": "Fire (gun in hand): left mouse"}

## The input contexts: "foot" (walking, not aiming), "aiming" (on foot, aim held) and "vehicle"
## (driving). Two actions may share a key only if they never share a context, which is how
## Space is jump on foot and the handbrake in a car, and the left mouse is attack or fire.
const CONTEXTS := {
	"move_forward": ["foot", "aiming", "vehicle"], "move_back": ["foot", "aiming", "vehicle"],
	"move_left": ["foot", "aiming", "vehicle"], "move_right": ["foot", "aiming", "vehicle"],
	"sprint": ["foot", "aiming"], "jump": ["foot", "aiming"],
	"interact": ["foot", "aiming", "vehicle"],  # at the wheel it buys new tires at the body shop (world/garage.gd)
	"reload": ["foot", "aiming"], "weapon_next": ["foot", "aiming"], "weapon_prev": ["foot", "aiming"],
	"block": ["foot"], "lock_cycle": ["foot", "aiming"], "enter_vehicle": ["foot", "aiming", "vehicle"],
	"handbrake": ["vehicle"], "stash": ["foot"], "map": ["foot", "aiming", "vehicle"],
	"attack": ["foot"], "aim": ["foot"], "fire": ["aiming"],
}
## Keys the game uses for itself: Esc pauses, F11 is fullscreen.
const RESERVED := [KEY_ESCAPE, KEY_F11]

## The physical key bound to an action, or 0 if it has none.
static func key_for(action: String) -> int:
	if not InputMap.has_action(action):
		return 0
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			return e.physical_keycode if e.physical_keycode != 0 else e.keycode
	return 0

## What the player sees for an action's key, in their keyboard layout (Z for the
## W key on AZERTY).
static func key_name(action: String) -> String:
	var key := key_for(action)
	return shown(key) if key != 0 else "?"

## A physical key's name in the player's layout.
static func shown(key: int) -> String:
	var code := key
	if DisplayServer.get_name() != "headless":
		var label := DisplayServer.keyboard_get_label_from_physical(key)
		if label != 0:
			code = label
	return OS.get_keycode_string(code)

## True if the key can be bound to an action.
static func can_bind(key: int) -> bool:
	return key != 0 and not key in RESERVED

## Binds a key to an action and saves it. An action that already had the key
## takes this action's old key, so no key does two things and none is lost. If that one
## then meets a third on the old key (Use meets the handbrake on Space), the third takes the new key.
static func bind(action: String, key: int) -> bool:
	if not action in ACTIONS or not can_bind(key):
		return false
	ensure_actions()
	var before := current()
	var old := key_for(action)
	for other in ACTIONS:
		if other != action and key_for(other) == key and shares_context(action, other):
			_set_key(other, old)
			for third in ACTIONS:
				if not third in [action, other] and key_for(third) == old and shares_context(other, third):
					_set_key(third, key)
	_set_key(action, key)
	if not conflicts(current()).is_empty():
		# The swap would put two actions on one key in the same context: leave things as they were.
		for a in before:
			_set_key(a, before[a])
		return false
	save()
	return true

## Puts every action back on its default key and saves.
static func reset() -> void:
	ensure_actions()
	for action in ACTIONS:
		_set_key(action, DEFAULTS[action])
	save()

static func save() -> void:
	var keys := {}
	for action in ACTIONS:
		keys[action] = key_for(action)
	Settings.set_section("keys", keys)

## Applies the saved bindings. A saved set with a bad, reserved or repeated key is
## ignored as a whole, so a damaged file can't leave two actions on one key.
static func apply_saved() -> void:
	ensure_actions()
	var saved := Settings.section("keys")
	var chosen := {}
	for action in ACTIONS:
		var key = saved.get(action, DEFAULTS[action])
		if typeof(key) != TYPE_INT or not can_bind(key):
			chosen = DEFAULTS.duplicate()
			break
		chosen[action] = key
	# Use and the handbrake could share a key until #136. Only the handbrake moves then, to the jump key,
	# and the rest of the player's keys stay as they are.
	if chosen.interact == chosen.handbrake:
		chosen.handbrake = chosen.jump
	if not conflicts(chosen).is_empty():
		chosen = DEFAULTS.duplicate()
	for action in ACTIONS:
		_set_key(action, chosen[action])

## True if two actions can be pressed in the same context (foot, aiming, vehicle).
static func shares_context(a: String, b: String) -> bool:
	for c in CONTEXTS.get(a, []):
		if c in CONTEXTS.get(b, []):
			return true
	return false

## Every action's key right now.
static func current() -> Dictionary:
	var keys := {}
	for action in ACTIONS:
		keys[action] = key_for(action)
	return keys

## The pairs of actions in a {action: key} set that share a key and a context.
static func conflicts(keys: Dictionary) -> Array:
	var found := []
	for i in ACTIONS.size():
		for j in range(i + 1, ACTIONS.size()):
			var a: String = ACTIONS[i]
			var b: String = ACTIONS[j]
			if keys.get(a, 0) == keys.get(b, 0) and shares_context(a, b):
				found.append([a, b])
	return found

## Makes sure every action exists with its default keyboard and mouse events. The first seven
## come from project.godot; the fighting, driving and map actions are made here so the input
## map stays one file's worth of edits. Safe to call again.
static func ensure_actions() -> void:
	for action in ACTIONS:
		if not InputMap.has_action(action):
			_set_key(action, DEFAULTS[action])
	for action in MOUSE_ACTIONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var has_mouse := InputMap.action_get_events(action).any(func(e): return e is InputEventMouseButton)
		if not has_mouse:
			var ev := InputEventMouseButton.new()
			ev.button_index = MOUSE_ACTIONS[action]
			InputMap.action_add_event(action, ev)

## Replaces the action's keyboard events with one key, keeping controller events.
static func _set_key(action: String, key: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			InputMap.action_erase_event(action, e)
	if key != 0:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		InputMap.action_add_event(action, ev)
