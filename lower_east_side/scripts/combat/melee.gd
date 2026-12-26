extends RefCounted
## Melee rules, shared by the player now and by rival crew members and cops later:
## who a swing reaches, the three-step combo, what a block takes off, staggers and
## takedowns. Pure functions plus two short sounds made in code.

const Damage := preload("res://scripts/combat/damage.gd")
const Sway := preload("res://scripts/sway.gd")

const COMBO_WINDOW := 0.8  # seconds: a swing later than this after the last starts the combo over
const COMBO_SLACK := 0.35  # ...or, with a slow weapon, this long after it can swing again
const COMBO_STEPS := 3  # punch 1, 2, 3; the third staggers
const STAGGER_TIME := 1.0  # seconds a staggered target stays open to a takedown
const BLOCK_FACTOR := 0.5  # a held guard takes this share of a melee blow
const CAR_SHARE := 0.5  # of a blow's damage a car takes when it lands on the car
const WORLD_MASK := 1  # buildings, walls, parked cars: what blocks a swing's line of sight
const SOUND_RATE := 22050
## For each blow's clip: [where it starts (the slow wind-up before is left out), where the fist or
## the bat arrives], in seconds of the clip. Measured on the skeleton.
const BLOWS := {&"punch_1": [0.0, 0.13], &"punch_2": [0.0, 0.14], &"punch_3": [0.0, 0.165],
	&"swing_1": [0.0, 0.207], &"swing_2": [0.0, 0.29], &"baton_1": [0.0, 0.19], &"baton_2": [0.03, 0.155]}
const QUICK := 1.45  # the player's blows run this much faster than the clips
const HOLD := 0.055  # seconds both stand still when a blow lands...
const HOLD_HARD := 0.085  # ...and when it staggers or fells
const PUSH := 2.2  # m/s a blow shoves its target back, dying away in a few steps...
const PUSH_HARD := 4.6  # ...and one that staggers
const PUSH_FADE := 9.0  # per second

static var _sounds := {}  # "whoosh" / "hit" -> AudioStreamWAV, made once

## The targets a swing from `origin` along `facing` reaches: within `reach` metres on
## the ground plane, inside an arc of `arc_deg` degrees centred on `facing`, and (when a
## physics `space` is given) with nothing on the world layer between the two chests.
## Nearest first, so a swing at a crowd lands on whoever is in front.
## Candidates are Node3Ds; anything already down is skipped. `exclude` holds RIDs the
## sight line ignores (the attacker's own body).
static func hit_targets(origin: Vector3, facing: Vector3, reach: float, arc_deg: float, candidates: Array,
		space: PhysicsDirectSpaceState3D = null, exclude: Array[RID] = []) -> Array:
	var fwd := Vector2(facing.x, facing.z)
	if fwd.length_squared() < 0.0001:
		return []
	fwd = fwd.normalized()
	var half := deg_to_rad(arc_deg) * 0.5
	var found: Array = []
	for c in candidates:
		if not is_instance_valid(c) or not c is Node3D:
			continue
		var h = c.get("health")
		if h != null and h.is_down():
			continue
		var to := Vector2(c.global_position.x - origin.x, c.global_position.z - origin.z)
		var d := to.length()
		if d > reach:
			continue
		# Someone standing right on top of you is hit whatever way you face.
		if d > 0.05 and absf(fwd.angle_to(to)) > half:
			continue
		if space != null and not _clear(space, origin, c, exclude):
			continue
		found.append([d, c])
	found.sort_custom(func(a, b): return a[0] < b[0])
	return found.map(func(e): return e[1])

## True if nothing on the world layer stands between the swing's origin and the
## target's chest (or the car they sit in).
static func _clear(space: PhysicsDirectSpaceState3D, origin: Vector3, target: Node3D, exclude: Array[RID]) -> bool:
	var from := origin + Vector3(0, 1.2, 0)
	var to := target.global_position + Vector3(0, 1.2, 0)
	var q := PhysicsRayQueryParameters3D.create(from, to, WORLD_MASK, exclude)
	var hit := space.intersect_ray(q)
	# Someone in a car: the car round them is what the swing reaches (strike() hits it).
	return hit.is_empty() or hit.collider == target or hit.collider == target.get("vehicle")

## The combo step (0, 1 or 2) of a swing made `since_last` seconds after a swing at
## step `prev_step`, with a weapon that swings every `rate` seconds. A pause longer than COMBO_WINDOW, or no previous swing (-1),
## starts again at 0; after the third step it goes round to 0.
static func combo_step(prev_step: int, since_last: float, rate := 0.0) -> int:
	if prev_step < 0 or since_last > maxf(COMBO_WINDOW, rate + COMBO_SLACK):
		return 0
	return (prev_step + 1) % COMBO_STEPS

## What a blow does to someone holding a guard: half of a melee blow, all of a bullet.
static func blocked(amount: float, kind: int, blocking: bool) -> float:
	return amount * BLOCK_FACTOR if blocking and kind == Damage.MELEE else amount

## True if a target is staggered: open to a takedown. A target with no `staggered`
## (the player) never is.
static func is_staggered(target: Object) -> bool:
	return target != null and target.get("staggered") == true

## Lands one swing of `weapon` (a WeaponCatalog entry) at combo `step` on `target`
## (anything with a `health`). A staggered target is taken down at once: its remaining
## hp as melee damage. Otherwise the weapon's damage lands, and a knockdown weapon or
## the third hit of a combo staggers the target. `source` is the attacker, passed on to
## Health.take so outcomes and hostility can tell who did it.
## Returns &"takedown", &"hit", or &"" if there was nothing to hit.
static func strike(target: Object, weapon: Dictionary, step: int, source: Node) -> StringName:
	# Someone sitting in a car (the player at the wheel) can't be reached: the blow
	# lands on the car instead, until it is a wreck.
	var car = target.get("vehicle") if target != null else null
	if car != null and is_instance_valid(car) and car.has_method("take_damage") and not car.is_wrecked():
		car.take_damage(float(weapon.get("damage", 0.0)) * CAR_SHARE)
		return &"car"
	var h = target.get("health") if target != null else null
	if h == null or h.is_down():
		return &""
	if is_staggered(target):
		h.blocking = false  # a staggered body has no guard
		h.take(h.hp, Damage.MELEE, source)
		_alarm(target, source)
		return &"takedown"
	h.take(float(weapon.get("damage", 0.0)), Damage.MELEE, source)
	_alarm(target, source)
	if not h.is_down() and (weapon.get("knockdown", false) or step == COMBO_STEPS - 1):
		if target.has_method("stagger"):
			target.stagger(STAGGER_TIME)
	return &"hit"

## Walkers within StreetRules.FIGHT_SCARE_DIST of a blow that landed run. StreetRules is
## loaded lazily: it preloads pedestrian.gd, which preloads Health, which preloads this.
static func _alarm(target: Object, source: Node) -> void:
	var at = source if source is Node3D and source.is_inside_tree() else target
	if at is Node3D and at.is_inside_tree():
		load("res://scripts/street_rules.gd").fight(at.get_tree(), at.global_position)

## The animation for a swing: punches for fists and knuckles, alternating swings for
## a bat, held in both hands, or a baton, held in one. A combo has three steps and they have two
## swings, so what counts for them is `last`, the one before: never the same twice in a row.
static func swing_anim(weapon_id: String, step: int, last: StringName = &"") -> StringName:
	if weapon_id == "bat" or weapon_id == "baton":
		var kind := "swing" if weapon_id == "bat" else "baton"
		var first := StringName(kind + "_1")
		var second := StringName(kind + "_2")
		if last == first or last == second:
			return second if last == first else first
		return second if step % 2 == 1 else first
	return StringName("punch_%d" % (step + 1))

## How somebody with this weapon in hand stands ready to fight.
static func stance(weapon_id: String) -> StringName:
	return &"idle_bat" if weapon_id == "bat" else &"idle_fight"

## Seconds from the start of a swing to the moment it lands, with the clip at `speed`.
static func contact_after(anim: StringName, speed := QUICK) -> float:
	return (BLOWS[anim][1] - BLOWS[anim][0]) / speed

## Plays a blow on a figure from the start of its movement, so that it lands `after` seconds from now.
static func swing(figure: Node3D, anim: StringName, after: float) -> void:
	var ap := Art.anim_player(figure)
	if ap == null or not ap.has_animation(anim):
		return
	Art.play(figure, anim, (BLOWS[anim][1] - BLOWS[anim][0]) / after, 0.05)
	ap.seek(BLOWS[anim][0], true)

## The blow is done, landed or not: the arm comes back at its own speed, however slowly it was raised.
static func follow_through(figure: Node3D, anim: StringName) -> void:
	var ap := Art.anim_player(figure) if figure else null
	if ap != null and ap.current_animation == String(anim):
		ap.speed_scale = 1.0

## What a landed blow looks like: both hold still for a blink, the one who is hit rocks away
## from it and is shoved back. `hard` for one that staggers or fells.
static func impact(from: Node3D, target: Node3D, anim: StringName, hard: bool) -> void:
	var ap: AnimationPlayer = Art.anim_player(from.get("_model")) if from.get("_model") else null
	if ap != null and ap.current_animation == String(anim):
		ap.seek(BLOWS[anim][1], true)  # the fist is there in the very frame that counts
	var way := target.global_position - from.global_position
	way.y = 0.0
	way = way.normalized() if way.length() > 0.05 else from.global_basis.z
	for who in [from, target]:
		var sway: Node = Sway.of(who.get("_model"))
		if sway:
			sway.hold(HOLD_HARD if hard else HOLD)
			if who == target:
				sway.hit(way, 1.5 if hard else 1.0)
	if target.has_method("shove"):
		target.shove(way * (PUSH_HARD if hard else PUSH))

## A short sound made in code (there is no CC0 punch set in assets/sfx):
## "whoosh", air past a swung arm or bat, or "hit", a dull body blow.
static func sound(name: String) -> AudioStreamWAV:
	if _sounds.has(name):
		return _sounds[name]
	var rng := RandomNumberGenerator.new()
	rng.seed = 13 if name == "whoosh" else 29
	var secs := 0.2 if name == "whoosh" else 0.14
	var n := int(SOUND_RATE * secs)
	var data := PackedByteArray()
	data.resize(n * 2)
	var low := 0.0
	var phase := 0.0
	for i in n:
		var t := float(i) / n
		var white := rng.randf_range(-1.0, 1.0)
		var s := 0.0
		if name == "whoosh":
			# Noise through a low-pass whose cutoff sweeps up and back: a rising rush.
			var k := 0.05 + 0.35 * sin(PI * t)
			low += (white - low) * k
			s = low * sin(PI * t) * 1.6
		else:
			# A falling low thump with a short slap of noise on top.
			phase += TAU * lerpf(140.0, 55.0, t) / SOUND_RATE
			low += (white - low) * 0.25
			s = sin(phase) * exp(-t * 6.0) * 0.8 + low * exp(-t * 30.0) * 0.9
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = SOUND_RATE
	w.stereo = false
	w.data = data
	_sounds[name] = w
	return w

## Plays a melee sound at `at` (a Node3D in the world). Headless runs hear nothing.
static func play_sound(at: Node3D, name: String, volume_db := -6.0, pitch := 1.0) -> void:
	if DisplayServer.get_name() == "headless" or not at.is_inside_tree():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = sound(name)
	p.volume_db = volume_db
	p.pitch_scale = randf_range(0.92, 1.08) * pitch
	p.unit_size = 4.0
	p.max_distance = 30.0
	at.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)
