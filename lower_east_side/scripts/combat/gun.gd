extends RefCounted
## Gunfire rules: one hitscan shot, how hard it lands at a distance, and the cheap
## look and sound of it (a tracer, a muzzle flash, a crack made in code). The ammo
## itself lives in the Inventory; the heat and who hears it in StreetRules.gunfire.

const Damage := preload("res://scripts/combat/damage.gd")
const WeaponCatalog := preload("res://scripts/catalog/weapons.gd")
const Waterfront := preload("res://scripts/world/waterfront.gd")
const Tires := preload("res://scripts/vehicles/tires.gd")

const SHOT_MASK := 1 | 2 | Waterfront.OVERHEAD  # the world (walls and decks stop shots) and people
const FULL_DAMAGE_RANGE := 15.0  # metres of full damage; it falls to half at the gun's range
const RELOAD_TIME := 1.2  # seconds a reload keeps the gun from firing
const TRACER_SPEED := 260.0  # m/s it is seen to fly at...
const TRACER_LONG := 3.0  # ...how long it is...
const TRACER_FROM := 1.2  # ...and how far from the muzzle it starts, meters
const FLASH_TIME := 0.05
const SOUND_RATE := 22050
const CAR_SHARE := 0.5  # of a shot's damage a car's body takes (a car has 100 health)

static var _shot_sound: AudioStreamWAV
static var _tracer: BoxMesh
static var _fire: QuadMesh

## Damage of `weapon` (a WeaponCatalog entry) at `dist` metres: full up to 15 m, then
## falling in a straight line to half at the gun's range. Nothing past the range.
static func damage_at(weapon: Dictionary, dist: float) -> float:
	var full := float(weapon.get("damage", 0.0))
	var reach := float(weapon.get("range", 0.0))
	if dist > reach:
		return 0.0
	if dist <= FULL_DAMAGE_RANGE or reach <= FULL_DAMAGE_RANGE:
		return full
	return full * lerpf(1.0, 0.5, (dist - FULL_DAMAGE_RANGE) / (reach - FULL_DAMAGE_RANGE))

## One shot from `from` along `dir`, out to the gun's range, against the world and
## people (`exclude` holds RIDs it passes through: the shooter). Whatever it hits that
## has a `health` (the collider or its parent) takes damage_at() as GUN damage, with
## `source` (the shooter) passed on so outcomes know who did it. A wall stops the shot.
## The player's shots also meet the tires of any car, where they are; for the others see
## drivable_car.gd's shot_by().
## Returns {hit: the hurt Node or null, point: where the shot ended, damage: dealt}, and for a tire
## {tire: which wheel, burst: whether it went flat just now} besides.
static func fire(from: Vector3, dir: Vector3, space: PhysicsDirectSpaceState3D, exclude: Array,
		weapon: Dictionary = {}, source: Node = null) -> Dictionary:
	if weapon.is_empty():
		weapon = WeaponCatalog.by_id("handgun")
	var reach := float(weapon.get("range", 0.0))
	var to := from + dir.normalized() * reach
	var rids: Array[RID] = []
	for r in exclude:
		rids.append(r)
	var q := PhysicsRayQueryParameters3D.create(from, to, SHOT_MASK, rids)
	var hit := space.intersect_ray(q)
	if source != null and source.is_in_group("player") and source.is_inside_tree():
		var tire := Tires.in_line(source.get_tree(), from, to if hit.is_empty() else hit.position, hit.get("collider"))
		if not tire.is_empty():
			return {"hit": tire.car, "point": tire.point, "damage": 0.0, "tire": tire.wheel, "burst": tire.car.burst(tire.wheel)}
	if hit.is_empty():
		return {"hit": null, "point": to, "damage": 0.0}
	var point: Vector3 = hit.position
	var car := car_of(hit.collider)
	if car != null:
		return _hit_car(car, point, damage_at(weapon, from.distance_to(point)), source)
	var target := body_of(hit.collider)
	if target == null:
		return {"hit": null, "point": point, "damage": 0.0}
	var dmg := damage_at(weapon, from.distance_to(point))
	target.health.take(dmg, Damage.GUN, source)
	return {"hit": target, "point": point, "damage": dmg}

## The node a collider belongs to that can be hurt (it or its parent has a `health`
## node), or null for a wall. A car's `health` is a number, not a Health: see car_of.
static func body_of(collider: Object) -> Node:
	var n := collider as Node
	for i in 2:
		if n == null:
			return null
		if n.get("health") is Object:
			return n
		n = n.get_parent()
	return null

## The drivable car (vehicles/drivable_car.gd) a collider is, or null.
static func car_of(collider: Object) -> Node:
	var n := collider as Node
	return n if n != null and n.is_in_group("drivable") and n.has_method("take_damage") else null

## A shot into a drivable car: the car takes CAR_SHARE of it, not whoever is inside,
## until it is a wreck; then the shot reaches the driver. Same result shape as fire().
static func _hit_car(car: Node, point: Vector3, dmg: float, source: Node) -> Dictionary:
	var driver = car.get("occupant")
	if car.is_wrecked() and driver != null and is_instance_valid(driver) and driver.get("health") is Object:
		driver.health.take(dmg, Damage.GUN, source)
		return {"hit": driver, "point": point, "damage": dmg}
	if source != null and not source.is_in_group("player") and car.has_method("shot_by") and car.shot_by(point):
		return {"hit": car, "point": point, "damage": 0.0}
	car.take_damage(dmg * CAR_SHARE)
	return {"hit": car, "point": point, "damage": dmg * CAR_SHARE}

## The tracer and muzzle flash for a shot from `from` to `to`, added under `parent` and freed a
## moment later: a short faint streak that flies the shot's way, a small star of fire at the
## muzzle, and a light in front of it, weak enough to leave the shooter's face its colors.
static func effects(parent: Node, from: Vector3, to: Vector3) -> void:
	if not parent.is_inside_tree():
		return
	var span := from.distance_to(to)
	var way := (to - from) / maxf(span, 0.001)
	if span > TRACER_FROM + 0.5:
		var tracer := MeshInstance3D.new()
		tracer.mesh = _streak()
		tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(tracer)
		var long := minf(TRACER_LONG, (span - TRACER_FROM) * 0.6)
		tracer.look_at_from_position(from + way * (TRACER_FROM + long * 0.5), to, Vector3.UP if absf(way.y) < 0.99 else Vector3.RIGHT)
		tracer.scale = Vector3(1.0, 1.0, long)
		var tw := tracer.create_tween()
		tw.tween_property(tracer, "global_position", to - way * long * 0.5, maxf((span - long) / TRACER_SPEED, 0.03))
		tw.tween_callback(tracer.queue_free)
	var fire := MeshInstance3D.new()
	fire.mesh = _star()
	fire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(fire)
	fire.global_position = from + way * 0.07
	fire.rotation.z = randf() * TAU
	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.72, 0.4)
	flash.light_energy = 0.7
	flash.light_specular = 0.0
	flash.omni_range = 3.5
	parent.add_child(flash)
	flash.global_position = from + way * 0.6
	for n in [fire, flash]:
		parent.get_tree().create_timer(FLASH_TIME, false).timeout.connect(n.queue_free)

static func _glow(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = c
	return m

## A meter of tracer.
static func _streak() -> Mesh:
	if _tracer == null:
		_tracer = BoxMesh.new()
		_tracer.size = Vector3(0.012, 0.012, 1.0)
		_tracer.material = _glow(Color(1.0, 0.82, 0.55, 0.3))
	return _tracer

static func _star() -> Mesh:
	if _fire == null:
		var g := Gradient.new()
		g.set_color(0, Color(1.0, 0.9, 0.65, 1.0))
		g.set_color(1, Color(1.0, 0.4, 0.05, 0.0))
		g.add_point(0.35, Color(1.0, 0.6, 0.2, 0.7))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 32
		t.height = 32
		var m := _glow(Color.WHITE)
		m.albedo_texture = t
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		_fire = QuadMesh.new()
		_fire.size = Vector2(0.24, 0.24)
		_fire.material = m
	return _fire

## A gunshot made in code (no CC0 shot in assets/sfx): a hard crack of noise over a
## falling low boom, with a short tail. Made once.
static func shot_sound() -> AudioStreamWAV:
	if _shot_sound != null:
		return _shot_sound
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var n := int(SOUND_RATE * 0.5)
	var data := PackedByteArray()
	data.resize(n * 2)
	var low := 0.0
	var phase := 0.0
	for i in n:
		var secs := float(i) / SOUND_RATE
		var white := rng.randf_range(-1.0, 1.0)
		low += (white - low) * 0.12
		phase += TAU * lerpf(110.0, 40.0, minf(secs / 0.25, 1.0)) / SOUND_RATE
		var crack := white * exp(-secs * 60.0)
		var body := low * exp(-secs * 9.0) * 1.8
		var boom := sin(phase) * exp(-secs * 14.0) * 0.9
		var s := crack + body + boom
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = SOUND_RATE
	w.stereo = false
	w.data = data
	_shot_sound = w
	return w

## Plays the gunshot at `at`. Headless runs hear nothing.
static func play_shot(at: Node3D) -> void:
	if DisplayServer.get_name() == "headless" or not at.is_inside_tree():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = shot_sound()
	p.volume_db = 2.0
	p.pitch_scale = randf_range(0.95, 1.05)
	p.unit_size = 10.0
	p.max_distance = 120.0
	at.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)
