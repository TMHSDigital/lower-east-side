extends RefCounted
## Traffic life (scripts/traffic_car.gd): a car held up by the player honks a double
## beep after about a second, waits out a cooldown, then gives a long blast; a car
## stuck in a jam honks only now and then; brake lights show while a car slows or
## waits, by day a little and at night clearly; and an amber blinker shows the side a
## car turns to, for the couple of seconds before the corner. No audio hardware needed.

const GROUP := "traffic_life"
const TrafficNet := preload("res://scripts/traffic_net.gd")
const Car := preload("res://scripts/traffic_car.gd")

static func _steps(s: Dictionary, blocker: int, seconds: float, roll := 1.0) -> Array:
	# Honks (with the time they came) over `seconds` of 0.1 s steps, standing still.
	var out := []
	var n := int(round(seconds / 0.1))
	for i in n:
		var h := Car.horn_step(s, blocker, 0.0, 0.1, roll)
		if h != Car.HONK_NONE:
			out.append([h, snappedf((i + 1) * 0.1, 0.01)])
	return out

static func _car(t: SceneTree, network: Array, from: Dictionary, seg: int, dir: int) -> Node3D:
	var car: Node3D = Car.new()
	t.root.add_child(car)
	car.set_physics_process(false)
	car.network = network
	car.start(from.pts, from.w * 0.5, seg, dir)
	car._speed = Car.CRUISE
	return car

static func run(t: SceneTree) -> void:
	# ---- the horn, as plain timing
	var s := {}
	var h := _steps(s, Car.BLOCK_PLAYER, 0.9)
	t._check(h.is_empty(), "no honk in the first moment of being held up (got %s)" % str(h))
	h = _steps(s, Car.BLOCK_PLAYER, 0.2)
	t._check(h.size() == 1 and h[0][0] == Car.HONK_DOUBLE, "held up by the player for a second, the car gives a double beep (got %s)" % str(h))
	h = _steps(s, Car.BLOCK_PLAYER, Car.HONK_GAP - 0.2)
	t._check(h.is_empty(), "then waits out a cooldown (got %s)" % str(h))
	h = _steps(s, Car.BLOCK_PLAYER, 0.4)
	t._check(h.size() == 1 and h[0][0] == Car.HONK_LONG, "standing put earns a long honk next (got %s)" % str(h))
	h = _steps(s, Car.BLOCK_PLAYER, Car.LONG_COOLDOWN - 0.2)
	t._check(h.is_empty(), "with a longer cooldown after it (got %s)" % str(h))
	var again := {}
	h = _steps(again, Car.BLOCK_PLAYER, 1.1)
	_steps(again, Car.BLOCK_NONE, 0.5)
	h = _steps(again, Car.BLOCK_PLAYER, 1.2)
	t._check(h.is_empty(), "stepping out and back in doesn't skip the cooldown (got %s)" % str(h))
	h = _steps(again, Car.BLOCK_PLAYER, Car.HONK_GAP)
	t._check(h.size() == 1 and h[0][0] == Car.HONK_DOUBLE, "a fresh hold starts over with a double beep (got %s)" % str(h))
	var moving := {}
	var any := false
	for i in 100:
		any = any or Car.horn_step(moving, Car.BLOCK_PLAYER, Car.HELD_SPEED + 1.0, 0.1, 0.0) != Car.HONK_NONE
	t._check(not any, "a car still rolling doesn't honk")
	var jam := {}
	h = _steps(jam, Car.BLOCK_TRAFFIC, Car.STUCK_HONK - 0.2, 0.0)
	t._check(h.is_empty(), "a car in a jam is patient at first (got %s)" % str(h))
	h = _steps(jam, Car.BLOCK_TRAFFIC, 0.4, 0.0)
	t._check(h.size() == 1 and h[0][0] == Car.HONK_DOUBLE, "after a while stuck it may honk (got %s)" % str(h))
	var calm := {}
	h = _steps(calm, Car.BLOCK_TRAFFIC, 60.0, 0.99)
	t._check(h.is_empty(), "when the dice say no, a jam stays quiet (got %s)" % str(h))
	var tries := {}
	h = _steps(tries, Car.BLOCK_TRAFFIC, 60.0, 0.0)
	t._check(h.size() >= 2 and h.size() <= 6, "even a jam that lasts a minute honks only now and then (%d honks)" % h.size())
	t._check(Car.STUCK_CHANCE < 0.5, "most of the time a jam stays quiet")

	# ---- the horn sound, made in code
	for kind in [Car.HONK_DOUBLE, Car.HONK_LONG]:
		var w: AudioStreamWAV = Car.horn_stream(kind)
		var secs := w.data.size() / 2.0 / w.mix_rate
		var peak := 0
		var silent := 0
		for i in range(0, w.data.size(), 2):
			var v := absi(w.data.decode_s16(i))
			peak = maxi(peak, v)
			if v < 200:
				silent += 1
		var want := [0.3, 0.5] if kind == Car.HONK_DOUBLE else [0.6, 1.0]
		t._check(secs > want[0] and secs < want[1], "the horn sound %d lasts %.2f s" % [kind, secs])
		t._check(peak > 8000 and peak <= 32000, "the horn sound %d is audible and doesn't clip (peak %d)" % [kind, peak])
		if kind == Car.HONK_DOUBLE:
			t._check(silent > w.mix_rate * 0.05, "the double beep has a gap between its beeps")
		t._check(Car.horn_stream(kind) == w, "the horn sound %d is made once and shared" % kind)

	# ---- brake lights and blinkers, as plain rules
	t._check(Car.brake_lit(0.0, Car.CRUISE), "slowing for something ahead lights the brakes")
	t._check(Car.brake_lit(0.0, 0.0), "waiting at a stop keeps the brakes lit")
	t._check(Car.brake_lit(Car.TURN_SPEED, Car.CRUISE), "slowing for a turn lights the brakes")
	t._check(not Car.brake_lit(Car.CRUISE, Car.CRUISE), "cruising, no brake lights")
	t._check(not Car.brake_lit(Car.CRUISE, 2.0), "speeding up, no brake lights")
	t._check(Car.turn_side(Vector2(1, 0), Vector2(0, 1)) == 1, "heading +x and turning to +z is a right turn (the right-hand lane is on +z)")
	t._check(Car.turn_side(Vector2(1, 0), Vector2(0, -1)) == -1, "heading +x and turning to -z is a left turn")
	t._check(Car.turn_side(Vector2(0, 1), Vector2(-1, 0)) == 1 and Car.turn_side(Vector2(0, 1), Vector2(1, 0)) == -1, "turns read the same on another heading")
	t._check(Car.turn_side(Vector2(1, 0), Vector2(1, 0.15)) == 0, "a slight bend onto the next street is not a turn")
	t._check(Car.blink_on(0.0) and not Car.blink_on(Car.BLINK * 0.8) and Car.blink_on(Car.BLINK * 1.1), "the blinker flashes on and off")
	var was_lit: float = Car.lit
	var mats := Car.light_materials()
	t._check(mats.size() == 5, "brake and blinker materials join the shared car lights")
	Car.lights_on(0.0)
	var day_e: float = mats[3].emission_energy_multiplier
	Car.lights_on(1.0)
	var night_e: float = mats[3].emission_energy_multiplier
	t._check(day_e > 0.0 and night_e > day_e * 2.0, "brake lights glow a little by day (%.1f) and clearly at night (%.1f)" % [day_e, night_e])
	Car.lights_on(was_lit)

	# ---- a car held up by the player: brakes, waits, honks once, then drives off
	var a := {"pts": PackedVector2Array([Vector2(0, 0), Vector2(200, 0)]), "w": 10.0}
	var car := _car(t, [a], a, 0, 1)
	car._t = 20.0
	car._apply()
	var player := Node3D.new()
	t.root.add_child(player)
	player.global_position = car.global_position + Vector3(6.0, 0, 0)
	car.player = player
	var dt := 1.0 / 60.0
	var lit_while_slowing := false
	for i in 30:
		car._physics_process(dt)
		lit_while_slowing = lit_while_slowing or (car.braking and car.brake_mesh.visible)
	t._check(lit_while_slowing, "the brake lights come on as the car slows for the player")
	t._check(car.honks == 0, "no honk yet, half a second in")
	for i in 90:
		car._physics_process(dt)
	t._check(car._speed < 0.1 and car.braking and car.brake_mesh.visible, "stopped for the player, brake lights on (speed %.1f)" % car._speed)
	t._check(car.honks == 1, "about a second of being held up gets one honk (%d)" % car.honks)
	for i in 120:
		car._physics_process(dt)
	t._check(car.honks == 1, "and not another straight away (%d)" % car.honks)
	Car.lights_on(1.0)
	t._check(car.light_mesh.visible and not car.brake_mesh.visible and car.light_mesh.get_active_material(1) == mats[3], "after dark the tail lights themselves turn brake-bright, with no extra mesh")
	Car.lights_on(0.0)
	t._check(car.brake_mesh.visible and car.light_mesh.get_surface_override_material(1) == null, "by day the brake mesh shows again")
	Car.lights_on(was_lit)
	car._show_brakes()
	player.global_position = car.global_position + Vector3(0, 0, 8.0)  # step aside
	for i in 180:
		car._physics_process(dt)
	t._check(car._speed > Car.CRUISE * 0.9 and not car.braking and not car.brake_mesh.visible, "the way clear, it drives off with the brake lights off (speed %.1f)" % car._speed)
	t._check(car.brake_mesh.get_parent() == car.chassis.sprung and car.brake_mesh.mesh == load("res://scripts/cars.gd").tail_lamps(car.model_holder) and car.brake_mesh.mesh != null, "the brake lights are the model's own lamps, the same mesh for all of its kind")
	car.free()
	player.free()

	# ---- turning at a corner: the blinker on the right side, a couple of seconds early
	for want in [1, -1]:
		var main := {"pts": PackedVector2Array([Vector2(0, 0), Vector2(60, 0)]), "w": 10.0}
		var side := {"pts": PackedVector2Array([Vector2(60, 0), Vector2(60, 60.0 * want)]), "w": 10.0}
		var c := _car(t, [main, side], main, 0, 1)
		c._t = 20.0
		c._apply()
		var first_on := -1.0
		var slowest := Car.CRUISE
		var shown := {-1: false, 1: false}
		var turned_at := -1.0
		var off_after := -1.0
		var braked := false
		for i in 60 * 8:
			c._physics_process(dt)
			var now := (i + 1) * dt
			if c.signal_side != 0 and first_on < 0.0:
				first_on = now
			if turned_at < 0.0:
				slowest = minf(slowest, c._speed)
				braked = braked or c.braking
				shown[-1] = shown[-1] or c.blinker_meshes[0].visible
				shown[1] = shown[1] or c.blinker_meshes[1].visible
				if c.path == side.pts:
					turned_at = now
			elif off_after < 0.0 and c.signal_side == 0:
				off_after = now - turned_at
		var name := "right" if want == 1 else "left"
		t._check(turned_at > 0.0, "the car turns %s at the corner" % name)
		var lead := turned_at - first_on
		t._check(first_on > 0.0 and lead > 1.5 and lead < 3.5, "the %s blinker comes on %.1f s before the turn" % [name, lead])
		t._check(shown[want] and not shown[-want], "only the %s blinker flashes" % name)
		t._check(c.signal_side == 0 or off_after > 0.0, "the blinker goes off after the turn")
		t._check(off_after > 0.0 and off_after < 1.5, "soon after the turn (%.1f s)" % off_after)
		t._check(slowest <= Car.TURN_SPEED + 0.5 and braked, "it brakes down to turning speed (%.1f m/s)" % slowest)
		c.free()

	# A straight carry-on onto the next way is not a turn: no blinker.
	var w1 := {"pts": PackedVector2Array([Vector2(0, 0), Vector2(60, 0)]), "w": 10.0}
	var w2 := {"pts": PackedVector2Array([Vector2(60, 0), Vector2(120, 2)]), "w": 10.0}
	var sc := _car(t, [w1, w2], w1, 0, 1)
	sc._t = 30.0
	var blinked := false
	for i in 60 * 5:
		sc._physics_process(dt)
		blinked = blinked or sc.signal_side != 0
	t._check(sc.path == w2.pts and not blinked, "carrying straight on to the next way, no blinker")
	sc.free()
	await _face_to_face(t)
	_corners(t)
	t.fast()
	await _recycling(t)
	await t.process_frame
	t._finished.append(GROUP)

## Where the ramp off the FDR comes down onto South St, its lane and the street's lane the
## other way run over the same ground. Cars that meet there pass each other; so does one
## that meets the player's car, standing in the ramp's lane.
static func _face_to_face(t: SceneTree) -> void:
	t.fast()
	var ramp := {"pts": PackedVector2Array([Vector2(597, 888), Vector2(553, 887), Vector2(506, 891), Vector2(487, 893), Vector2(469, 894), Vector2(449, 896), Vector2(412, 898)]), "w": 6.0, "oneway": true}
	var street := {"pts": PackedVector2Array([Vector2(564, 878), Vector2(543, 883), Vector2(448, 891), Vector2(433, 894), Vector2(412, 898)]), "w": 10.0}
	var on := {"pts": PackedVector2Array([Vector2(412, 898), Vector2(291, 908)]), "w": 10.0}
	var net := [ramp, street, on]
	var dt := 1.0 / 60.0
	var stuck := []
	var touched := []
	var widest := 0.0
	for start in range(0, 40, 4):
		var west := _car(t, net, ramp, 3, 1)
		var east := _car(t, net, on, 0, -1)
		west._t = 5.0
		east._t = 60.0 + start
		west._apply()
		east._apply()
		for i in 60 * 20:
			west._physics_process(dt)
			east._physics_process(dt)
			widest = maxf(widest, absf(west._lane_shift))
			if _touch(west, east):
				touched.append(start)
				break
		if west.global_position.x > 400.0 or east.global_position.x < 480.0:
			stuck.append(start)
		west.free()
		east.free()
	t._check(stuck.is_empty(), "two cars that meet face to face get past each other (not when %s m on)" % [stuck])
	t._check(touched.is_empty(), "without going through each other (%s)" % [touched])
	t._check(widest < 3.0, "nor far off the road (%.1f m over)" % widest)

	# From the side, each in the other's way at a corner: one goes, and then the other.
	var side := {"pts": PackedVector2Array([Vector2(700, 40), Vector2(700, 100), Vector2(700, 160)]), "w": 10.0}
	var main := {"pts": PackedVector2Array([Vector2(640, 100), Vector2(700, 100), Vector2(760, 100)]), "w": 10.0}
	var a := _car(t, [side, main], side, 0, 1)
	var b := _car(t, [side, main], main, 0, 1)
	a._t = 59.9
	b._t = 57.5
	for c in [a, b]:
		c._speed = 0.0
		c._apply()
	var both: bool = a._waits_for(b) and b._waits_for(a)
	var parted := false
	var again := 0
	var got_on := [false, false]
	for i in 60 * 30:
		await t.physics_frame
		a._physics_process(dt)
		b._physics_process(dt)
		parted = parted or not _touch(a, b)
		again += 1 if parted and _touch(a, b) else 0
		got_on = [got_on[0] or a.global_position.z > 120.0, got_on[1] or b.global_position.x > 720.0]
	t._check(parted and again == 0, "two that already touch come apart and stay apart (%s, %d steps)" % [parted, again])
	t._check(both and got_on[0] and got_on[1], "two that each wait for the other at a corner both get on (%s, %s)" % [a.global_position.round(), b.global_position.round()])
	a.free()
	b.free()

	await _standing_broadside(t)
	await _round_the_corner(t)
	await _onto_the_player(t)
	await _side_by_side(t)
	await _nose_to_side(t)
	await _moved_over(t)
	await _past_a_left_car(t)
	await _no_way_past(t)

	var arena := Node3D.new()
	t.root.add_child(arena)
	await _driver_waits(t, arena)
	var mine: Node3D = load("res://scripts/vehicles/drivable_car.gd").new()
	arena.add_child(mine)
	mine.set_physics_process(false)
	mine.global_transform = Transform3D(Basis(Vector3.UP, atan2(-0.998, 0.056)), Vector3(432.8, 0.05, 895.4))
	var fake := GDScript.new()
	fake.source_code = "extends Node3D\nvar vehicle = null\n"
	fake.reload()
	var me: Node3D = fake.new()
	arena.add_child(me)
	me.global_position = mine.global_position
	me.vehicle = mine
	mine.occupant = me
	await t.physics_frame
	var other := _car(t, net, on, 0, -1)
	other.player = me
	other._t = 80.0
	other._apply()
	var hit := false
	for i in 60 * 20:
		other._physics_process(dt)
		hit = hit or _touch(other, mine)
	t._check(other.global_position.x > mine.global_position.x + 10.0 and not hit, "a car that meets the player's goes round it (at %s, touched it: %s)" % [other.global_position.round(), hit])
	other.free()
	# With a wall beside it there is nowhere to go: it waits.
	var wall := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 3, 1)
	cs.shape = box
	wall.add_child(cs)
	arena.add_child(wall)
	wall.global_position = Vector3(420, 1.5, 900.2)
	wall.rotation.y = 0.187
	await t.physics_frame
	await t.physics_frame
	other = _car(t, net, on, 0, -1)
	other.player = me
	other._t = 80.0
	other._apply()
	hit = false
	for i in 60 * 10:
		other._physics_process(dt)
		hit = hit or _touch(other, mine)
	t._check(other._speed < 0.1 and not hit and other.global_position.x < mine.global_position.x, "but not into a wall: there it waits")
	other.free()
	wall.free()

	# The player's car left standing across the far side of a corner: one that turns off before it
	# waits a while, then goes, if there is room.
	var up := {"pts": PackedVector2Array([Vector2(600, 0), Vector2(640, 0)]), "w": 10.0}
	var off := {"pts": PackedVector2Array([Vector2(640, 0), Vector2(640, 60)]), "w": 10.0}
	for room in [true, false]:
		mine.global_transform = Transform3D(Basis(), Vector3(645.0 if room else 641.0, 0.05, 1.4))
		me.global_position = mine.global_position
		await t.physics_frame
		other = _car(t, [up, off], up, 0, 1)
		other.player = me
		other._t = 20.0
		other._apply()
		hit = false
		var waited := 0.0
		for i in 60 * 20:
			other._physics_process(dt)
			waited += dt if other._speed < 0.1 else 0.0
			hit = hit or _touch(other, mine)
		if room:
			t._check(other.global_position.z > 20.0 and not hit and waited > 4.0, "a car held up by the player's at a corner finds its way past (at %s after %.0f s, touched it: %s)" % [other.global_position.round(), waited, hit])
		else:
			t._check(other._speed < 0.1 and not hit and other.global_position.z < 5.0, "but with no room it stays (at %s, touched it: %s)" % [other.global_position.round(), hit])
		other.free()
	arena.free()

## A car standing across the way in a queue of its own, not waiting for the one that comes up to
## it: that one never drives into it, whichever of them is the older, nor when only its nose is
## in the way.
static func _standing_broadside(t: SceneTree) -> void:
	var main := {"pts": PackedVector2Array([Vector2(640, 100), Vector2(760, 100)]), "w": 10.0}
	var cross := {"pts": PackedVector2Array([Vector2(700, 40), Vector2(700, 160)]), "w": 10.0}
	for case in [[true, 0.0, 6.4], [false, 0.0, 6.4], [true, 0.0, 30.0], [false, 0.0, 30.0], [true, 2.8, 30.0], [false, 2.8, 30.0]]:
		var cars := {}
		for name in ["mine", "theirs"] if case[0] else ["theirs", "mine"]:
			cars[name] = _car(t, [main, cross], main if name == "mine" else cross, 0, 1)
		var theirs: Node3D = cars.theirs
		theirs._t = 61.4 + case[1]
		theirs._apply()
		theirs.rotation.y = 0.0
		theirs._speed = 0.0
		theirs._stood = 60.0
		var mine: Node3D = cars.mine
		mine._t = theirs.global_position.x - 640.0 - case[2]
		mine._apply()
		mine.rotation.y = PI / 2
		if case[2] < 10.0:
			mine._speed = 0.0
			mine._stood = 60.0
		var hit := 0
		for i in 60 * 12:
			await t.physics_frame
			mine._physics_process(dt_())
			hit += 1 if _touch(mine, theirs) else 0
		t._check(hit == 0 and mine.global_position.x < theirs.global_position.x, "a car never drives into one standing across its way (%s: %d steps, at %s)" % [case, hit, mine.global_position.round()])
		mine.free()
		theirs.free()

static func dt_() -> float:
	return 1.0 / 60.0

## Turning at a corner a car goes straight into the next street's lane. Not onto a car that is there.
static func _round_the_corner(t: SceneTree) -> void:
	var up := {"pts": PackedVector2Array([Vector2(600, 0), Vector2(640, 0)]), "w": 10.0}
	var off := {"pts": PackedVector2Array([Vector2(640, 0), Vector2(640, 90)]), "w": 10.0}
	for at in [1.0, 4.0]:
		var there := _car(t, [up, off], off, 0, 1)
		there._t = at
		there._apply()
		there.rotation.y = 0.0
		there._speed = 0.0
		var car := _car(t, [up, off], up, 0, 1)
		car._t = 15.0
		car._apply()
		car.rotation.y = PI / 2
		var hit := 0
		for i in 60 * 10:
			await t.physics_frame
			car._physics_process(dt_())
			hit += 1 if _touch(car, there) else 0
		t._check(hit == 0, "a car doesn't turn onto one standing %d m round the corner (%d steps)" % [at, hit])
		for i in 60 * 12:
			await t.physics_frame
			there._physics_process(dt_())
			car._physics_process(dt_())
			hit += 1 if _touch(car, there) else 0
		t._check(hit == 0 and car.global_position.z > 15.0, "and follows when it has gone (at %s, %d steps)" % [car.global_position.round(), hit])
		car.free()
		there.free()

## Where a ramp's lane runs into a street's at a slant, two cars side by side don't drive into
## each other: the one that is behind, or the younger, lets the other go first.
static func _side_by_side(t: SceneTree) -> void:
	var main := {"pts": PackedVector2Array([Vector2(600, 0), Vector2(800, 0)]), "w": 10.0}
	var ramp := {"pts": PackedVector2Array([Vector2(600, -14), Vector2(800, 6)]), "w": 10.0}
	for lead in [-3.0, 0.0, 3.0]:
		var a := _car(t, [main, ramp], main, 0, 1)
		var b := _car(t, [main, ramp], ramp, 0, 1)
		a._t = 50.0
		b._t = 50.0 + lead
		for c in [a, b]:
			c._apply()
			c.rotation.y = PI / 2
		var hit := 0
		for i in 60 * 15:
			await t.physics_frame
			a._physics_process(dt_())
			b._physics_process(dt_())
			hit += 1 if _touch(a, b) else 0
		t._check(hit == 0 and a.global_position.x > 690.0 and b.global_position.x > 690.0, "two cars whose lanes run together don't touch (%.0f m ahead: %d steps, at %s and %s)" % [lead, hit, a.global_position.round(), b.global_position.round()])
		a.free()
		b.free()

## One waits to turn into a street just where another stands with its nose, and that one waits
## because the first is across its lane, with the player's car behind it: the first makes room
## at once, so nobody stands there for long (from the drive to the bridge, at (-386,1012)).
static func _nose_to_side(t: SceneTree) -> void:
	var on := {"pts": PackedVector2Array([Vector2(700, 0), Vector2(600, 0)]), "w": 11.8}
	var cross := {"pts": PackedVector2Array([Vector2(640, -60), Vector2(640, 0)]), "w": 10.0}
	var further := {"pts": PackedVector2Array([Vector2(640, 0), Vector2(560, 0)]), "w": 11.8}
	var behind := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = Vector3(4.4, 1.4, 1.9)
	behind.add_child(cs)
	t.root.add_child(behind)
	for first in ["a", "b"]:
		var cars := {}
		for name in ["a", "b"] if first == "a" else ["b", "a"]:
			cars[name] = _car(t, [on, cross, further], cross if name == "a" else on, 0, 1)
		var a: Node3D = cars.a
		var b: Node3D = cars.b
		a._t = 59.9
		b._t = 55.5
		for c in [a, b]:
			c._apply()
			c._speed = 0.0
		a.rotation.y = 0.0
		b.rotation.y = -PI / 2
		behind.global_position = b.global_position + Vector3(5.4, 0.7, 0)
		await t.physics_frame
		var hit := 0
		var gone := 0.0
		for i in 60 * 40:
			await t.physics_frame
			a._physics_process(dt_())
			b._physics_process(dt_())
			hit += 1 if _touch(a, b) else 0
			if b.global_position.x < 628.0:
				break
			gone += dt_()
		t._check(hit == 0 and gone < 14.0, "two that stand in each other's way at a turn are off soon (%s first: %.0f s, %d steps)" % [first, gone, hit])
		a.free()
		b.free()
	behind.free()

## Nor onto the player's car, standing round the corner or driving through it: what knocked the
## autotest's driver off the road at (412,898).
static func _onto_the_player(t: SceneTree) -> void:
	var up := {"pts": PackedVector2Array([Vector2(600, 0), Vector2(640, 0)]), "w": 10.0}
	var off := {"pts": PackedVector2Array([Vector2(640, 0), Vector2(640, 90)]), "w": 10.0}
	var mine: Node3D = load("res://scripts/vehicles/drivable_car.gd").new()
	t.root.add_child(mine)
	mine.set_physics_process(false)
	var fake := GDScript.new()
	fake.source_code = "extends Node3D\nvar vehicle = null\n"
	fake.reload()
	var me: Node3D = fake.new()
	t.root.add_child(me)
	me.vehicle = mine
	mine.occupant = me
	for speed in [0.0, 14.0]:
		for start in [4.0] if speed == 0.0 else [-8.0, -14.0, -20.0]:
			mine.global_transform = Transform3D(Basis(), Vector3(640.0 - Car.lane_of(5.0), 0.05, start))
			mine.velocity = Vector3(0, 0, speed)
			mine.speed = speed
			me.global_position = mine.global_position
			var car := _car(t, [up, off], up, 0, 1)
			car.player = me
			car._t = 26.0
			car._apply()
			car.rotation.y = PI / 2
			var hit := 0
			for i in 60 * 6:
				await t.physics_frame
				mine.global_position.z += speed * dt_()
				me.global_position = mine.global_position
				car._physics_process(dt_())
				hit += 1 if _touch(car, mine) else 0
			t._check(hit == 0, "a car doesn't turn onto the player's (%.0f m/s from %.0f m: %d steps)" % [speed, start, hit])
			car.free()
	mine.free()
	me.free()

## Out of its lane for a car coming the other way, or on its way back into it, a car runs into
## nothing beside the lane: a parked car, a person, someone standing where its lane is.
static func _moved_over(t: SceneTree) -> void:
	var street := {"pts": PackedVector2Array([Vector2(700, 300), Vector2(900, 300)]), "w": 10.0}
	var z := 300.0 + Car.lane_of(5.0)
	for what in ["parked car", "person beside the lane", "person in the lane", "person in the lane, the car standing"]:
		var parked: bool = what == "parked car"
		var thing := StaticBody3D.new()
		thing.collision_layer = 4 if parked else 2
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(4.4, 1.4, 1.9) if parked else Vector3(0.5, 1.7, 0.5)
		cs.shape = box
		thing.add_child(cs)
		t.root.add_child(thing)
		var car := _car(t, [street], street, 0, 1)
		car._t = 20.0
		var other: Node3D = null
		if what.begins_with("person in the lane"):
			# It is over to the left, with nothing to pass any more.
			car._lane_shift = 2.6
			thing.global_position = Vector3(720.0 if what.ends_with("standing") else 727.0, 0.9, z)
			if what.ends_with("standing"):
				other = _car(t, [street], street, 0, 1)
				other._t = 26.8
				other._lane_shift = 2.6
				other._apply()
				other.rotation.y = PI / 2
				other._speed = 0.0
				car._speed = 0.0
		else:
			# One the other way, over the middle: it goes over to the right for that.
			other = _car(t, [street], street, 0, -1)
			other._t = 200.0 - 45.0
			other._lane_shift = 1.8
			other._apply()
			other.rotation.y = -PI / 2
			other._speed = 0.0
			thing.global_position = Vector3(749.0, 0.7, 303.4) if parked else Vector3(749.0, 0.9, 302.85)
		car._apply()
		car.rotation.y = PI / 2
		await t.physics_frame
		await t.physics_frame
		var most := 0.0
		var hit := 0
		for i in 60 * 14:
			await t.physics_frame
			car._physics_process(dt_())
			most = maxf(most, absf(car._lane_shift))
			var off: Vector3 = (thing.global_position - car.global_position).abs()
			hit += 1 if off.x < 2.2 + box.size.x * 0.5 and off.z < 0.95 + box.size.z * 0.5 else 0
		t._check(most > 0.5 and hit == 0, "moved over %.1f m, a car doesn't hit a %s (%d steps, at %s)" % [most, what, hit, car.global_position])
		# With the other car gone it is back in its lane and away.
		if other != null:
			other.free()
		if what.begins_with("person"):
			thing.global_position.z += 20.0
		hit = 0
		for i in 60 * 12:
			await t.physics_frame
			car._physics_process(dt_())
			var off: Vector3 = (thing.global_position - car.global_position).abs()
			hit += 1 if off.x < 2.2 + box.size.x * 0.5 and off.z < 0.95 + box.size.z * 0.5 else 0
		t._check((car.global_position.x > 770.0 or car._dir == -1) and hit == 0, "and drives on when it can (%s: at %s, touching it for %d steps)" % [what, car.global_position, hit])
		car.free()
		thing.free()

## A car left standing in the lane, some way off the middle of it or across it: one that comes up
## behind it waits until it is far enough over, then passes without touching it. With no room
## beside it, it stays where it is.
static func _past_a_left_car(t: SceneTree) -> void:
	var street := {"pts": PackedVector2Array([Vector2(700, 300), Vector2(900, 300)]), "w": 10.0}
	var z := 300.0 + Car.lane_of(5.0)
	for off in [0.3, -0.3, 0.7, -0.7, 1.0, -1.0, 1.9, -1.9]:
		for turned in [0.0, 0.5]:
			var left := _left_car(t, Vector3(745, 0.02, z + off), PI / 2 + turned)
			var car := _car(t, [street], street, 0, 1)
			car.rotation.y = PI / 2
			await t.physics_frame
			var hit := 0
			for i in 60 * 20:
				await t.physics_frame
				car._physics_process(dt_())
				hit += 1 if _touch(car, left) else 0
				if car.global_position.x > 775.0 and absf(car._lane_shift) < 0.05:
					break
			t._check(hit == 0 and car.global_position.x > 775.0 and absf(car._lane_shift) < 0.05,
				"a car passes one left %.1f m off its lane, turned %.1f, without touching it, and is back in its lane (%d steps, at %s)" % [off, turned, hit, car.global_position])
			car.free()
			left.free()
	for off in [0.3, 0.7, 1.0]:
		for what in ["wall", "person", "car"]:
			var left := _left_car(t, Vector3(745, 0.02, z + off), PI / 2)
			var side: Node3D
			if what == "car":
				side = _car(t, [street], street, 0, -1)
				side._t = 200.0 - 38.0
				side._apply()
				side.rotation.y = -PI / 2
				side._speed = 0.0
				side._lane_shift = 0.6
				side._apply()
			else:
				side = _solid(t, Vector3(60, 1.4, 0.4) if what == "wall" else Vector3(0.5, 1.7, 0.5), 1 if what == "wall" else 2)
				side.global_position = Vector3(738, 0.9, z - 1.4)
			var car := _car(t, [street], street, 0, 1)
			car.rotation.y = PI / 2
			await t.physics_frame
			var hit := 0
			for i in 60 * 10:
				await t.physics_frame
				car._physics_process(dt_())
				hit += 1 if _touch(car, left) or (what == "car" and _touch(car, side)) else 0
			var at: float = car.global_position.x
			t._check(hit == 0 and (what != "wall" or at < 741.0), "with a %s beside it, it touches neither (%.1f m off, %d steps, at %.1f)" % [what, off, hit, at])
			side.free()
			for i in 60 * 12:
				await t.physics_frame
				car._physics_process(dt_())
				hit += 1 if _touch(car, left) else 0
				if car.global_position.x > 775.0:
					break
			t._check(hit == 0 and car.global_position.x > 775.0, "and passes once there is room (%s, %d steps, at %s)" % [what, hit, car.global_position])
			car.free()
			left.free()

## A narrow street with a car left in the lane and another parked opposite: the one that has gone
## over and finds no way through doesn't stand there for good.
static func _no_way_past(t: SceneTree) -> void:
	var street := {"pts": PackedVector2Array([Vector2(700, 300), Vector2(900, 300)]), "w": 8.0}
	var net := [street]
	for k in 8:
		net.append({"pts": PackedVector2Array([Vector2(700, 380 + k * 12), Vector2(900, 380 + k * 12)]), "w": 10.0})
	var arena := Node3D.new()
	t.root.add_child(arena)
	var fake := GDScript.new()
	fake.source_code = "extends Node3D\nvar vehicle = null\nvar velocity := Vector3.ZERO\n"
	fake.reload()
	var me: Node3D = fake.new()
	arena.add_child(me)
	me.position = Vector3(740, 0, 270)
	var cam := Camera3D.new()
	arena.add_child(cam)
	cam.position = Vector3(740, 3, 270)
	cam.look_at_from_position(cam.position, Vector3(740, 3, 330))
	cam.make_current()
	var left := _left_car(t, Vector3(745, 0.02, 300.0 + Car.lane_of(4.0)), PI / 2)
	var opposite := _solid(t, Vector3(4.4, 1.4, 1.9), 4)
	opposite.global_position = Vector3(748, 0.7, 298.0)
	var car := _car(t, net, street, 0, 1)
	car.rotation.y = PI / 2
	car.player = me
	await t.physics_frame
	var hits := [0]
	var gone := [false]  # put on from somewhere else, which may be the same street
	var run := func(secs: float) -> void:
		for i in int(secs * 60.0):
			await t.physics_frame
			var was: Vector3 = car.global_position
			car._physics_process(dt_())
			hits[0] += 1 if _touch(car, left) else 0
			gone[0] = car.global_position.distance_to(was) > 5.0
			if gone[0]:
				break
	await run.call(30.0)
	t._check(not gone[0] and car._held_t > Car.GIVE_UP, "with no way past, in plain view, it waits, and knows it is held up (%.0f s, at %s)" % [car._held_t, car.global_position])
	cam.look_at_from_position(cam.position, Vector3(740, 3, 200))
	await run.call(5.0)
	t._check(gone[0], "once out of sight it goes on from somewhere else (at %s)" % car.global_position)
	t._check(hits[0] == 0, "and hits nothing (%d steps)" % hits[0])
	car.free()
	left.free()
	opposite.free()
	arena.free()

static func _left_car(t: SceneTree, at: Vector3, yaw: float) -> Node3D:
	var car: Node3D = load("res://scripts/vehicles/drivable_car.gd").new()
	t.root.add_child(car)
	car.set_physics_process(false)
	car.global_transform = Transform3D(Basis(Vector3.UP, yaw), at)
	return car

static func _solid(t: SceneTree, size: Vector3, layer: int) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = size
	body.add_child(cs)
	t.root.add_child(body)
	return body

## TrafficNet.at() against going through every street of the map, at 200 of its corners.
static func _corners(t: SceneTree) -> void:
	var network: Array = t.les().builder.traffic_paths
	var net: TrafficNet = TrafficNet.of(network)
	t._check(TrafficNet.of(network) == net and TrafficNet.of([]) != net, "the cars of one network share its lookup")
	var points := []
	for st in network:
		points.append_array([st.pts[0], st.pts[-1], st.pts[st.pts.size() / 2] + Vector2(1.5, -1.5)])
	var bad := []
	var most := 0
	for i in 200:
		var p: Vector2 = points[i * points.size() / 200]
		var want := []
		for st in network:
			for k in st.pts.size():
				if st.pts[k].distance_to(p) > 3.0:
					continue
				if k < st.pts.size() - 1:
					want.append([st, 1, k, (st.pts[k + 1] - st.pts[k]).normalized()])
				if k > 0 and Car.allows(st, -1):
					want.append([st, -1, k - 1, (st.pts[k - 1] - st.pts[k]).normalized()])
		most = maxi(most, want.size())
		if net.at(p) != want:
			bad.append(p)
	t._check(bad.is_empty() and most >= 4, "at 200 corners the lookup gives the same ways on, in the same order (not at %s)" % [bad.slice(0, 3)])
	t._check(net.at(Vector2(9e4, 9e4)).is_empty(), "and none where there is no corner")

## Cars left behind go on from a street near the player, out of sight.
static func _recycling(t: SceneTree) -> void:
	# Streets 60 m apart both ways, 1200 m long; the ones along x go one way.
	var net := []
	for i in range(-10, 11):
		var a := PackedVector2Array()
		var b := PackedVector2Array()
		for k in range(-10, 11):
			a.append(Vector2(k * 60.0, i * 60.0))
			b.append(Vector2(i * 60.0, k * 60.0))
		net.append({"pts": a, "w": 10.0, "oneway": true})
		net.append({"pts": b, "w": 10.0})
	var arena := Node3D.new()
	t.root.add_child(arena)
	var fake := GDScript.new()
	fake.source_code = "extends Node3D\nvar vehicle = null\nvar velocity := Vector3.ZERO\n"
	fake.reload()
	var me: Node3D = fake.new()
	arena.add_child(me)
	var cam := Camera3D.new()
	arena.add_child(cam)
	cam.position = Vector3(0, 3, 0)
	cam.rotation.y = 0.0  # towards -z
	cam.make_current()
	await t.physics_frame
	var on_x: Dictionary = net[0]
	var on_z: Dictionary = net[21]  # along x = 0
	var make := func() -> Node3D:
		var c := _car(t, net, on_z, 13, 1)  # z 180, driving on away from the player
		c.player = me
		c._t = 50.0
		c._apply()
		return c
	var dt := 1.0 / 60.0
	var wait := func(c: Node3D, secs: float) -> void:
		for i in int(secs * 60.0):
			await t.physics_frame
			c._physics_process(dt)
			if c.path != on_z.pts or c.global_position.z < 180.0:
				break

	var far := []
	var seen := []
	var slow := []
	for i in 12:
		var c: Node3D = make.call()
		await wait.call(c, 6.0)
		var at := Vector2(c.global_position.x, c.global_position.z)
		if at.length() < 89.0 or at.length() > 201.0:
			far.append(at)
		if c._in_view(at, Vector2(c.global_basis.z.x, c.global_basis.z.z)):
			seen.append(at)
		if c._speed < Car.CRUISE - 0.5 or not Car.allows(c.street, c._dir):
			slow.append(at)
		c.free()
	t._check(far.is_empty(), "a car over 220 m behind goes on 90 to 200 m from the player (not at %s)" % [far])
	t._check(seen.is_empty(), "where they don't see it (they do at %s)" % [seen])
	t._check(slow.is_empty(), "at the street's speed and going its way (not at %s)" % [slow])

	# Spots by themselves: ahead of a moving player, the right way, clear of everything.
	var c: Node3D = make.call()
	c.set_physics_process(false)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	cam.rotation.y = PI  # looks back towards +z while driving on towards -z
	var ahead := 0
	var wrong := 0
	var found := 0
	for i in 60:
		var s: Dictionary = c.recycle_spot(Vector2.ZERO, Vector2(0, -1), rng)
		if s.is_empty():
			continue
		found += 1
		ahead += 1 if s.at.normalized().dot(Vector2(0, -1)) > 0.45 else 0
		wrong += 0 if Car.allows(s.street, s.dir) and s.at.length() >= 90.0 and s.at.length() <= 200.0 else 1
	t._check(found == 60 and ahead == 60 and wrong == 0, "ahead of a moving player, and the right way up a one-way street (%d of %d, %d wrong)" % [ahead, found, wrong])
	c.bounds = PackedVector2Array([Vector2(-300, -120), Vector2(300, -120), Vector2(300, 300), Vector2(-300, 300)])
	var out := 0
	for i in 60:
		var s: Dictionary = c.recycle_spot(Vector2.ZERO, Vector2.ZERO, rng)
		out += 1 if not s.is_empty() and s.at.y < -120.0 else 0
	t._check(out == 0, "never past the edge of the map (%d)" % out)
	c.bounds = PackedVector2Array()
	for layer in [1, 2, 4, 16]:
		var over := StaticBody3D.new()
		over.collision_layer = layer
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(900, 1.0, 900)
		cs.shape = box
		over.add_child(cs)
		arena.add_child(over)
		over.position.y = 1.0
		await t.physics_frame
		await t.physics_frame
		t._check(c.recycle_spot(Vector2.ZERO, Vector2.ZERO, rng).is_empty(), "never where something stands (layer %d)" % layer)
		var was: Vector3 = c.global_position
		c._recycle_t = 9.0
		Car._tried_frame = -1
		c._physics_process(dt)
		t._check(c.global_position.distance_to(was) < 0.5, "and with no spot it drives on as it was")
		over.free()
	await t.physics_frame

	# Two cars far behind don't both look in one step.
	var d: Node3D = make.call()
	c.start(on_z.pts, 5.0, 14, 1)
	Car._tried_frame = -1
	for x in [c, d]:
		x._recycle_t = 9.0
		x._physics_process(dt)
	t._check((c.global_position.z > 230.0) != (d.global_position.z > 225.0), "one car a step at most")
	d.free()

	# What has to stay where it is.
	cam.rotation.y = 0.0
	c.start(on_z.pts, 5.0, 14, 1)
	t._check(c.can_recycle(), "a car far behind can go")
	c.set_meta("job_tag", "x")
	t._check(not c.can_recycle(), "a job's car stays")
	c.remove_meta("job_tag")
	var cop: Node3D = load("res://scripts/patrol_car.gd").new()
	arena.add_child(cop)
	cop.set_physics_process(false)
	cop.chase_target = c
	t._check(not c.can_recycle(), "a car the police are after stays")
	t._check(not cop.can_recycle(), "and so do the police")
	cop.free()
	c.global_position = Vector3(0, 0.08, 150)
	t._check(c.can_recycle(), "one 150 m behind the player's back may go")
	c.global_position = Vector3(0, 0.08, -150)
	t._check(not c.can_recycle(), "one 150 m ahead, in plain view, stays")
	var house := StaticBody3D.new()
	var hs := CollisionShape3D.new()
	var hb := BoxShape3D.new()
	hb.size = Vector3(40, 30, 10)
	hs.shape = hb
	house.add_child(hs)
	arena.add_child(house)
	house.position = Vector3(0, 15, -90)
	await t.physics_frame
	await t.physics_frame
	t._check(c.can_recycle(), "unless a building hides it")
	house.free()
	await t.physics_frame

	# At the end of a one-way street that leaves the map: not round, and not away in plain view.
	c.start(on_x.pts, 5.0, 19, 1)
	me.position = Vector3(500, 0, -500)
	cam.position = Vector3(500, 3, -560)
	cam.rotation.y = -PI * 0.5
	c._t = 59.0
	c._speed = 8.0
	c.network = [on_x] + net.slice(1).filter(func(st): return not st.get("oneway", false) and st.pts[0].x < 590.0)
	for i in 30:
		await t.physics_frame
		c._physics_process(dt)
	t._check(c.path == on_x.pts and c.global_position.x > 595.0 and c._speed == 0.0, "at the end of a one-way street, in view, it stands (%s)" % c.global_position.round())
	cam.rotation.y = PI * 0.5
	for i in 200:
		await t.physics_frame
		c._physics_process(dt)
		if not c._stranded:
			break
	var gap := Vector2(c.global_position.x, c.global_position.z).distance_to(Vector2(500, -500))
	t._check(not c._stranded and gap < 201.0 and c._speed > 5.0, "and once they look away it goes on near them (%.0f m off)" % gap)
	c.free()
	arena.free()

## The autotest's driver stops for a car in its way, for one that stands across the road with only
## its nose in the way too, and keeps on past one beside its lane.
static func _driver_waits(t: SceneTree, arena: Node3D) -> void:
	t.fast()
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = Vector3(200, 1, 200)
	body.add_child(cs)
	arena.add_child(body)
	body.position = Vector3(2000, -0.5, 0)
	for case in [["in its lane", 0.0, 0.0, true], ["across the road, its nose in the way", 3.0, PI / 2, true], ["the other way, beside its lane", 2.9, PI, false]]:
		var car: Node3D = load("res://scripts/vehicles/drivable_car.gd").new()
		car.transform = Transform3D(Basis(), Vector3(2000, 0.05, -40))
		arena.add_child(car)
		var driver = load("res://scripts/debug/drive_route.gd").new()
		driver.route = PackedVector2Array([Vector2(2000, -60), Vector2(2000, 0), Vector2(2000, 60)])
		var who := Node3D.new()
		arena.add_child(who)
		car.occupant = who
		car.scripted = func(c, dl): return driver.controls(c, dl)
		var there: Node3D = Car.new()
		arena.add_child(there)
		there.set_physics_process(false)
		there.global_transform = Transform3D(Basis(Vector3.UP, case[2]), Vector3(2000 + case[1], 0.08, 0.0))
		var gap := INF
		for i in 60 * 12:
			await t.physics_frame
			gap = minf(gap, load("res://scripts/vehicles/pursuit.gd").footprint_gap(car.global_transform, there.global_transform))
		if case[3]:
			t._check(gap > 1.0 and car.global_position.z < 0.0 and absf(car.speed) < 0.5, "the scripted driver waits for a car %s (at %s, %.1f m off)" % [case[0], car.global_position.round(), gap])
		else:
			t._check(gap > 0.5 and car.global_position.z > 20.0, "but not for one %s (at %s, %.1f m off)" % [case[0], car.global_position.round(), gap])
		car.free()
		there.free()
		who.free()
	body.free()
	t.fast(false)

## Whether two cars' footprints overlap.
static func _touch(a: Node3D, b: Node3D) -> bool:
	return load("res://scripts/vehicles/pursuit.gd").footprint_gap(a.global_transform, b.global_transform) <= 0.0
