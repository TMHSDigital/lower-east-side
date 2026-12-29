extends RefCounted
## Task 6: the input actions for fighting, guns, driving, the stash and the map.

const GROUP := "input_actions"
const KeyBindings := preload("res://scripts/key_bindings.gd")
const Settings := preload("res://scripts/settings.gd")
const PlayerScript := preload("res://scripts/player.gd")

static func run(t: SceneTree) -> void:
	KeyBindings.reset()
	PlayerScript.add_gamepad_bindings()
	var all: Array = ["attack", "aim", "fire", "reload", "weapon_next", "weapon_prev", "block",
		"lock_cycle", "enter_vehicle", "handbrake", "stash", "map"]
	for action in all:
		t._check(InputMap.has_action(action), "%s exists in the input map" % action)
		var events: Array = InputMap.action_get_events(action) if InputMap.has_action(action) else []
		var kbm := events.any(func(e): return e is InputEventKey or e is InputEventMouseButton)
		var pad := events.any(func(e): return e is InputEventJoypadButton or e is InputEventJoypadMotion)
		t._check(kbm, "%s has a keyboard or mouse event" % action)
		t._check(pad, "%s has a controller event" % action)
		t._check(action in KeyBindings.ACTIONS or action in KeyBindings.MOUSE_NAMES, "%s is in the Keys list" % action)
	t._check(KeyBindings.conflicts(KeyBindings.current()).is_empty(), "no two actions share a key in one context")
	t._check(KeyBindings.key_for("handbrake") == KEY_SPACE and KeyBindings.key_for("jump") == KEY_SPACE,
		"Space is jump on foot and the handbrake in a car")
	t._check(not KeyBindings.shares_context("attack", "fire") and not KeyBindings.shares_context("jump", "handbrake"),
		"attack/fire and jump/handbrake are in different contexts")
	t._check(KeyBindings.shares_context("jump", "interact"), "jump and use share a context")
	# Use works at the wheel too: it buys tires at the body shop (#136).
	t._check(KeyBindings.shares_context("interact", "handbrake"), "use and the handbrake share one, at the wheel")
	t._check(KeyBindings.bind("interact", KEY_SPACE) and KeyBindings.key_for("interact") == KEY_SPACE and KeyBindings.key_for("jump") == KEY_E and KeyBindings.key_for("handbrake") == KEY_E,
		"use on Space moves both jump and the handbrake to E")
	KeyBindings.reset()
	t._check(KeyBindings.bind("handbrake", KEY_E) and KeyBindings.key_for("interact") == KEY_SPACE and KeyBindings.key_for("jump") == KEY_E and KeyBindings.conflicts(KeyBindings.current()).is_empty(),
		"the handbrake on E: use goes to Space and jump out of its way")
	KeyBindings.reset()
	# Settings from before, with both on one key and other keys of the player's own.
	var old := KeyBindings.DEFAULTS.duplicate()
	old.merge({"interact": KEY_SPACE, "jump": KEY_E, "handbrake": KEY_SPACE, "map": KEY_N, "move_forward": KEY_UP}, true)
	Settings.set_section("keys", old)
	KeyBindings.apply_saved()
	t._check(KeyBindings.key_for("handbrake") == KEY_E and KeyBindings.key_for("interact") == KEY_SPACE and KeyBindings.key_for("map") == KEY_N and KeyBindings.key_for("move_forward") == KEY_UP
		and KeyBindings.conflicts(KeyBindings.current()).is_empty(), "old settings with both on Space: only the handbrake moves, the rest stays")
	KeyBindings.reset()
	# A bind that would double up a key in one context is refused and changes nothing.
	t._check(KeyBindings.bind("reload", KEY_G) and KeyBindings.key_for("stash") == KEY_R
		and KeyBindings.conflicts(KeyBindings.current()).is_empty(), "binding onto a used key swaps, with no conflict")
	KeyBindings.reset()
	t._check(KeyBindings.key_for("reload") == KEY_R and KeyBindings.key_for("stash") == KEY_G, "reset restores the new keys")
	t._finished.append(GROUP)
