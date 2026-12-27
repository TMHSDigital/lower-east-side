extends RefCounted
## Playtest polish of round 3: traffic only stops and honks for a player out on the
## road, not on the sidewalk past a T-junction; lingering by a walker with no wallet
## to lift says why; and the HUD, waypoint, toast and results say how many tag gates
## are left.

const GROUP := "playtest"
const Car := preload("res://scripts/traffic_car.gd")
const Ped := preload("res://scripts/pedestrian.gd")
const Pick := preload("res://scripts/pickpocket.gd")
const Graffiti := preload("res://scripts/graffiti.gd")

static func run(t: SceneTree) -> void:
	_horn_sidewalk(t)
	_pickpocket_hints(t)
	_gates_left(t)
	_spray_hiss(t)
	t._finished.append(GROUP)

## Spraying hisses: a looping second of bright noise, made in code, silent headless.
static func _spray_hiss(t: SceneTree) -> void:
	var w: AudioStreamWAV = Graffiti.hiss_stream()
	var secs := w.data.size() / 2.0 / w.mix_rate
	t._check(is_equal_approx(secs, 1.0) and w.loop_mode == AudioStreamWAV.LOOP_FORWARD and w.loop_end == w.data.size() / 2,
		"the hiss is a one-second loop (%.2f s)" % secs)
	var peak := 0
	var loud := 0
	var flips := 0
	var last := 0
	for i in range(0, w.data.size(), 2):
		var v := w.data.decode_s16(i)
		peak = maxi(peak, absi(v))
		if absi(v) > 2000:
			loud += 1
		if (v > 0) != (last > 0):
			flips += 1
		last = v
	var n := w.data.size() / 2
	t._check(peak > 8000 and peak < 32767 and loud > n / 2, "the hiss is clearly heard and doesn't clip (peak %d)" % peak)
	t._check(flips > n / 3, "and it's a hiss, bright noise, not a tone (%d sign flips in %d samples)" % [flips, n])
	t._check(Graffiti.hiss_stream() == w, "made once and shared")
	var spot: Node3D = Graffiti.new()
	t.root.add_child(spot)
	var player := Node3D.new()
	t.root.add_child(player)
	player.global_position = spot.global_position
	spot.use(player)
	t._check(spot.spraying() and spot._hiss_player == null, "headless, spraying makes no sound player")
	spot._stop("")
	spot.free()
	player.free()

## How many gates are left shows on the HUD, in the toast after a tag and on the results.
static func _gates_left(t: SceneTree) -> void:
	var state: Node = t.root.get_node("GameState")
	var saved := [state.cash, state.heat, state.tags.duplicate()]
	state.tags.clear()
	t._check(Graffiti.left_text(1) == "1 gate left" and Graffiti.left_text(7) == "7 gates left", "gates left reads right")
	var spots := []
	for i in 3:
		var s: Node3D = Graffiti.new()
		t.root.add_child(s)
		s.global_position = Vector3(700 + i * 60, 0, 700)
		s.apply_saved()
		spots.append(s)
	t._check(Graffiti.tally(t) == Vector2i(0, 3), "the tally counts the gates (got %s)" % Graffiti.tally(t))
	var toasts := []
	var on_toast := func(s: String): toasts.append(s)
	state.toast.connect(on_toast)
	spots[0].finish()
	t._check(Graffiti.tally(t) == Vector2i(1, 3), "a finished tag counts")
	t._check(toasts.size() == 1 and "2 gates left" in toasts[0], "the toast after a tag says how many gates are left (got %s)" % str(toasts))
	spots[1].finish()
	t._check(toasts.size() == 2 and "1 gate left" in toasts[1], "down to the last gate (got %s)" % str(toasts))
	spots[2].finish()
	t._check(toasts.size() >= 3 and not ("left" in toasts[2]), "the last tag doesn't count down, the bonus says it all (got %s)" % str(toasts))
	state.toast.disconnect(on_toast)
	var results: CanvasLayer = load("res://scripts/results.gd").new()
	results._build()
	results.record = false
	t.root.add_child(results)
	t._check("Tags sprayed  3 of 3" in results.summary(), "the results screen shows tags out of the gates")
	results.free()
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	t.root.add_child(hud)
	hud._show_tags(Vector2i(3, 10))
	t._check(hud.tags_label.visible and hud.tags_label.text == "KRUMB TAGS  3/10", "the HUD shows the crew's gates (got '%s')" % hud.tags_label.text)
	hud._show_tags(Vector2i(0, 0))
	t._check(not hud.tags_label.visible, "and nothing when the run has no gates")
	hud.free()
	for s in spots:
		s.free()
	state.cash = saved[0]
	state.heat = saved[1]
	state.tags.assign(saved[2])

## Lingering by a walker with no prompt says why: in front of them, or already lifted.
static func _pickpocket_hints(t: SceneTree) -> void:
	var state: Node = t.root.get_node("GameState")
	var saved := [state.cash, state.heat, state.wallets]
	var victim: Node3D = Ped.new()
	t.root.add_child(victim)
	victim.start(PackedVector2Array([Vector2(-100, 0), Vector2(100, 0)]), 5.0, 0, 1.0, 1, 100.0)
	var pick: Area3D = victim.pickpocket
	pick.notice_chance = 0.0
	var src := GDScript.new()
	src.source_code = "extends Node3D\nvar _nearby := []\n"
	src.reload()
	var player: Node3D = src.new()
	t.root.add_child(player)
	var f := Vector3(1, 0, 0)
	player.global_position = victim.global_position + f
	t._check(pick.prompt(player) == "" and "behind" in pick.hint(player), "from the front, no prompt but a hint to come up from behind (got '%s')" % pick.hint(player))
	player.global_position = victim.global_position - f
	t._check(pick.hint(player) == "", "no hint from behind, where the prompt offers the lift")
	pick.use(player)
	t._check(pick.prompt(player) == "" and "lifted" in pick.hint(player).to_lower(), "a walker already lifted says so (got '%s')" % pick.hint(player))
	player.global_position = victim.global_position - f * 3.0
	t._check(pick.hint(player) == "", "no hint out of reach")
	player.global_position = victim.global_position + f
	var stub := GDScript.new()
	stub.source_code = "extends Node3D\nfunc prompt(_p) -> String:\n\treturn \"E: Break in\"\n"
	stub.reload()
	var car: Node3D = stub.new()
	player._nearby.append(car)
	t._check(pick.hint(player) == "", "no hint over something else's prompt close by")
	player._nearby.clear()
	car.free()
	var neighbor := (func() -> Node3D:
		var g := GDScript.new()
		g.source_code = "extends Node3D\nfunc in_place() -> bool:\n\treturn true\n"
		g.reload()
		return g.new()).call() as Node3D
	t.root.add_child(neighbor)
	neighbor.add_to_group("regulars")
	neighbor.global_position = player.global_position + Vector3(0, 0, 3)
	pick.cooldown = 0.0
	t._check(pick.hint(player) == "", "no hint while the player is with the people on a stoop")
	neighbor.free()
	t._check(pick.hint(player) != "", "but there is one elsewhere")
	Pick._hint_at = 100.0
	t._check(not Pick.hint_due(400.0) and Pick.hint_due(701.0), "one hint in ten minutes at most")
	# The hint comes as a toast once you linger, and not again straight away.
	var toasts := []
	var on_toast := func(s: String): toasts.append(s)
	state.toast.connect(on_toast)
	Pick._hint_at = -1000.0
	pick.cooldown = 0.0
	pick._player = player
	pick._linger = 0.0
	pick._process(0.5)
	t._check(toasts.is_empty(), "no hint the moment a walker passes")
	pick._process(0.5)
	t._check(toasts.size() == 1 and "behind" in toasts[0], "lingering in front of a walker gives the hint (got %s)" % str(toasts))
	pick._process(1.0)
	var other: Node3D = Ped.new()
	t.root.add_child(other)
	other.start(PackedVector2Array([Vector2(-100, 0), Vector2(100, 0)]), 5.0, 0, 1.0, 1, 100.0)
	other.pickpocket._player = player
	other.pickpocket._process(1.0)
	t._check(toasts.size() == 1, "and not again for a while, from anyone")
	state.toast.disconnect(on_toast)
	Pick._hint_at = -1000.0
	victim.free()
	other.free()
	player.free()
	state.cash = saved[0]
	state.heat = saved[1]
	state.wallets = saved[2]

## A street along x ending at a T-junction with a street along z at x = 50, both 10 m wide.
static func _horn_sidewalk(t: SceneTree) -> void:
	var a := {"pts": PackedVector2Array([Vector2(-50, 0), Vector2(50, 0)]), "w": 10.0}
	var b := {"pts": PackedVector2Array([Vector2(50, -50), Vector2(50, 50)]), "w": 10.0}
	var net := [a, b]
	t._check(Car.on_roadway(Vector2(0, 2), net) and Car.on_roadway(Vector2(52, 20), net), "the middle of a street is roadway")
	t._check(not Car.on_roadway(Vector2(0, 6.2), net) and not Car.on_roadway(Vector2(56.2, 1.4), net), "the sidewalk is not roadway")
	var car: Node3D = Car.new()
	t.root.add_child(car)
	car.set_physics_process(false)
	car.network = net
	car.start(a.pts, 5.0, 0, 1)
	car._t = 98.0  # x = 48, in the right-hand lane, 2 m short of the corner
	car._apply()
	var p := Node3D.new()
	t.root.add_child(p)
	car.player = p
	var lane_z: float = car.global_position.z
	p.global_position = Vector3(56.2, 0.0, lane_z)  # far sidewalk of the T, straight ahead
	t._check(car._blocker() == Car.BLOCK_NONE, "a player on the far sidewalk of a T-junction doesn't hold a car up (and so isn't honked at)")
	p.global_position = Vector3(53.0, 0.0, lane_z)  # out on the cross street
	t._check(car._blocker() == Car.BLOCK_PLAYER, "a player out on the road ahead still holds the car up")
	p.global_position = Vector3(44.0, 0.0, lane_z)  # behind the car
	t._check(car._blocker() == Car.BLOCK_NONE, "crossing behind a car doesn't hold it up")
	car.free()
	p.free()
