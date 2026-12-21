extends "res://scripts/traffic_car.gd"
## The patrol car: one black-and-white cruiser that drives the street network like the
## rest of the traffic (its lane, its corners, stopping for the player and the car
## ahead). While you're Calm it just cruises. Once you're Noticed or worse and it sees
## you within SPOT_RANGE, it flips its red and blue lights on, whoops its siren, and
## the sighting keeps your heat from cooling and adds a little (never a whole level).
## From Wanted up it steers towards you at corners, keeps its lights
## on, and cop_director.gd has it pull over and drop cops off at the curb.

const SPOT_RANGE := 30.0  # metres: how far the crew in the car can make you out
const SPOT_COOLDOWN := 20.0  # seconds between two sightings by the car
const SPOT_HEAT := 4.0  # heat one sighting adds, short of the next heat level
const LIGHTS_HOLD := 10.0  # seconds the lights stay on after a sighting while Noticed
const LOOK_EVERY := 0.25  # seconds between two looks for the player
const FLASH := 0.18  # seconds for each colour of the light bar
const DROP_TIME := 2.0  # seconds the car stands at the curb to let a cop out
const DROP_NEAR := 12.0  # a cop is let out only this far from the player or further,
const DROP_FAR := 120.0  # and no further than this
const GIVE_WAY := 3.2  # metres: the car stops for the player this close in front, turning or not
const SIREN_RATE := 22050
const TOAST := "Patrol car spotted you."

static var _siren: AudioStreamWAV

# ---------------------------------------------------------------- plain functions

## Whether the car spots the player: Noticed or worse (level 1+), within SPOT_RANGE,
## a clear line of sight, and the last sighting's cooldown over.
static func can_spot(level: int, dist: float, clear: bool, cooldown: float) -> bool:
	return level >= 1 and dist <= SPOT_RANGE and clear and cooldown <= 0.0

## Whether the red and blue lights are on: never while Calm; while Noticed for
## LIGHTS_HOLD after a sighting; always from Wanted up, the chase is on.
static func lights_for(level: int, since_spotted: float) -> bool:
	if level <= 0:
		return false
	if level >= 2:
		return true
	return since_spotted < LIGHTS_HOLD

## The heat one sighting adds at `heat`: SPOT_HEAT, but never enough to reach the
## next heat level (25, 50, 75, 100), so the car alone can't turn Noticed into Wanted.
static func spot_heat(heat: float) -> float:
	var next: float = GameState.HEAT_MAX
	for edge in GameState.HEAT_LEVELS:
		if heat < edge:
			next = edge
			break
	return clampf(next - 0.5 - heat, 0.0, SPOT_HEAT)

## Whether the car may let a cop out this far from the player: not on top of them,
## not so far the cop would never arrive.
static func drop_ok(dist: float) -> bool:
	return dist >= DROP_NEAR and dist <= DROP_FAR

## Which colour of the light bar flashes `t` seconds after the lights came on: 0 red, 1 blue.
static func flash_side(t: float) -> int:
	return int(t / FLASH) % 2

## A short siren whoop: a sine sweeping up and back down, with a touch of a
## harmonic. Made once in code, like the traffic horn.
static func siren_stream() -> AudioStreamWAV:
	if _siren == null:
		var dur := 0.75
		var n := int(dur * SIREN_RATE)
		var data := PackedByteArray()
		data.resize(n * 2)
		var phase := 0.0
		for i in n:
			var t := float(i) / SIREN_RATE
			var u := t / dur
			# Up from 600 to 1500 Hz in the first 40%, then back down to 800 Hz.
			var f := lerpf(600.0, 1500.0, u / 0.4) if u < 0.4 else lerpf(1500.0, 800.0, (u - 0.4) / 0.6)
			phase += TAU * f / SIREN_RATE
			var env := minf(1.0, minf(t / 0.01, (dur - t) / 0.08))
			var v := (sin(phase) + 0.3 * sin(2.0 * phase)) * 0.55 * env
			data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
		_siren = AudioStreamWAV.new()
		_siren.format = AudioStreamWAV.FORMAT_16_BITS
		_siren.mix_rate = SIREN_RATE
		_siren.stereo = false
		_siren.data = data
	return _siren

# ---------------------------------------------------------------- node

var lights := false  # the red and blue lights are flashing
var sightings := 0  # times this car has spotted the player
var whoops := 0  # siren whoops (counted even when nothing plays)
var drops := 0  # cops let out at the curb
var hold := false  # stand still (the screenshot pose)
var show_lights := false  # lights on whatever the heat (the screenshot pose)
var _spot_cool := 0.0
var _since_spotted := INF
var _look_t := 0.0
var _drop_t := 0.0
var _flash_t := 0.0
var _bar_red: StandardMaterial3D
var _bar_blue: StandardMaterial3D
var _glow: OmniLight3D
var _siren_player: AudioStreamPlayer3D

func _ready() -> void:
	super()
	add_to_group("patrol")
	var holder: Node3D = null
	for c in get_children():
		if c is Node3D and not (c is MeshInstance3D or c is CollisionShape3D or c is AudioStreamPlayer3D):
			holder = c
	var body := AABB(Vector3(-0.95, 0.0, -LENGTH * 0.5), Vector3(1.9, 1.4, LENGTH))
	var roof := Vector3(0, 1.4, 0)
	if holder:
		_paint(holder)
		var fitted := Art._aabb(holder, Transform3D.IDENTITY)
		if fitted.size != Vector3.ZERO:
			body = fitted
		roof = Art.roof_point(holder, self) if is_inside_tree() else Vector3(0, body.end.y, body.get_center().z)
	_build_light_bar(roof, body.size.x)

## Black and white: every painted (strongly coloured) texel of the body goes black
## on the hood, the tail and below the belt line, white on the doors and the roof. Glass, trim and tyres
## keep their own colours.
func _paint(holder: Node3D) -> void:
	var meshes := holder.find_children("*", "MeshInstance3D", true, false)
	var bodies := meshes.filter(func(m): return m.name.to_lower().contains("body"))
	if bodies.is_empty():
		bodies = meshes
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
uniform sampler2D colormap : source_color, filter_linear_mipmap;
uniform bool has_map = false;
uniform float door_half = 0.5;
uniform float roof_y = 0.6;
uniform float belt_y = 0.2;
varying vec3 local;
void vertex() { local = VERTEX; }
void fragment() {
	vec3 c = has_map ? texture(colormap, UV).rgb : vec3(0.8, 0.1, 0.1);
	float hi = max(c.r, max(c.g, c.b));
	float lo = min(c.r, min(c.g, c.b));
	float sat = hi > 0.001 ? (hi - lo) / hi : 0.0;
	ROUGHNESS = 0.8;
	if (sat > 0.4) {
		bool white = (abs(local.z) < door_half && local.y > belt_y) || local.y > roof_y;
		c = white ? vec3(0.85) : vec3(0.03);
		ROUGHNESS = white ? 0.45 : 0.3;
	}
	ALBEDO = c;
}
"""
	for mi: MeshInstance3D in bodies:
		if mi.mesh == null:
			continue
		var m := ShaderMaterial.new()
		m.shader = sh
		var src := mi.mesh.surface_get_material(0)
		if src is BaseMaterial3D and (src as BaseMaterial3D).albedo_texture:
			m.set_shader_parameter("colormap", (src as BaseMaterial3D).albedo_texture)
			m.set_shader_parameter("has_map", true)
		var box := mi.mesh.get_aabb()
		m.set_shader_parameter("door_half", box.size.z * 0.22)
		m.set_shader_parameter("belt_y", box.position.y + box.size.y * 0.35)
		m.set_shader_parameter("roof_y", box.position.y + box.size.y * 0.72)
		mi.material_override = m

## The light bar across the roof: a dark base with a red lens on the driver's side
## and a blue one on the other, plus one small light that throws their colour around
## while they flash (hidden otherwise, so a quiet patrol car costs nothing extra).
func _build_light_bar(roof: Vector3, width: float) -> void:
	var bar := Node3D.new()
	bar.name = "LightBar"
	bar.position = roof
	add_child(bar)
	var w := clampf(width * 0.72, 0.9, 1.4)
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w, 0.07, 0.3)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.05, 0.05, 0.06)
	bm.material = dark
	base.mesh = bm
	base.position.y = 0.03
	bar.add_child(base)
	_bar_red = _lens_material(Color(1.0, 0.06, 0.04))
	_bar_blue = _lens_material(Color(0.1, 0.25, 1.0))
	for k in 2:
		var lens := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(w * 0.47, 0.14, 0.26)
		lm.material = _bar_red if k == 0 else _bar_blue
		lens.mesh = lm
		lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lens.position = Vector3((w * 0.25) * (1.0 if k == 0 else -1.0), 0.14, 0.0)  # +X is the driver's left
		bar.add_child(lens)
	_glow = OmniLight3D.new()
	_glow.position = Vector3(0, 0.5, 0)
	_glow.omni_range = 9.0
	_glow.light_energy = 2.5
	_glow.shadow_enabled = false
	_glow.visible = false
	bar.add_child(_glow)
	_show_lights()

static func _lens_material(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c * 0.45
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 0.0
	return m

func _show_lights() -> void:
	if _bar_red == null:
		return
	var side := flash_side(_flash_t)
	_bar_red.emission_energy_multiplier = 6.0 if lights and side == 0 else 0.0
	_bar_blue.emission_energy_multiplier = 6.0 if lights and side == 1 else 0.0
	_glow.visible = lights
	if lights:
		_glow.light_color = Color(1.0, 0.1, 0.06) if side == 0 else Color(0.15, 0.3, 1.0)

## Turns the red and blue lights on or off.
func set_lights(on: bool) -> void:
	if on != lights:
		lights = on
		_flash_t = 0.0
		_show_lights()

## One look for the player at this level, distance and line of sight. Returns true
## (and starts the cooldown) if the car spots them.
func sighting(level: int, dist: float, clear: bool) -> bool:
	if not can_spot(level, dist, clear, _spot_cool):
		return false
	_spot_cool = SPOT_COOLDOWN
	_since_spotted = 0.0
	sightings += 1
	return true

## Moves the car's clocks on: the sighting cooldown and the time since the last one.
func tick(delta: float) -> void:
	_spot_cool = maxf(0.0, _spot_cool - delta)
	_since_spotted += delta

## Where a cop gets out: on the sidewalk beside the car, a step past the curb.
func curb_spot() -> Vector2:
	var e := seg_ends() if path.size() >= 2 else [Vector2.ZERO, Vector2(0, 1)]
	var fwd: Vector2 = (e[1] - e[0]).normalized()
	var right := Vector2(-fwd.y, fwd.x)
	var lane: float = clamp(half_width - 3.6, 1.3, 3.5)
	var here := Vector2(global_position.x, global_position.z)
	return here + right * (half_width - lane + 0.8)

## Stands the car still t metres along its current stretch of street, for a screenshot
## pose; set `show_lights` first to have the lights on.
func park(t: float) -> void:
	_t = t
	_speed = 0.0
	hold = true
	_apply()

## Stops at the curb for DROP_TIME with the lights on, to let a cop out.
func pull_over() -> void:
	_drop_t = DROP_TIME
	drops += 1
	set_lights(true)

func dropping() -> bool:
	return _drop_t > 0.0

func _blocker() -> int:
	if _drop_t > 0.0 or hold:
		return BLOCK_TRAFFIC
	# Never hit the player: besides the lane ahead, stop for them anywhere close in
	# front, so a turn at a corner can't sweep into them either.
	if player:
		var to := player.global_position - global_position
		to.y = 0.0
		var fwd := Vector3(sin(rotation.y), 0.0, cos(rotation.y))
		if to.length() < GIVE_WAY + LENGTH * 0.5 and to.normalized().dot(fwd) > -0.2:
			return BLOCK_PLAYER
	return super()

func _honk(kind: int) -> void:
	# A cruiser with its lights on gives a whoop instead of the horn.
	if lights:
		_whoop()
	else:
		super(kind)

func _whoop() -> void:
	whoops += 1
	# Headless runs (tests, the autotest) have nothing to hear; the count still goes up.
	if DisplayServer.get_name() == "headless":
		return
	if _siren_player == null:
		_siren_player = AudioStreamPlayer3D.new()
		_siren_player.unit_size = 8.0
		_siren_player.max_distance = 80.0
		_siren_player.volume_db = -8.0
		_siren_player.position = Vector3(0, 1.4, 0)
		_siren_player.stream = siren_stream()
		add_child(_siren_player)
	_siren_player.play()

## The streets the car can take at the end of this OSM way: [street, dir, seg, out].
## The same search as traffic_car.gd's _pick_next.
func _corner_options(end_p: Vector2, heading: Vector2) -> Array:
	var opts := []
	for st in network:
		var pts: PackedVector2Array = st.pts
		if pts == path:
			continue
		for k in pts.size():
			if pts[k].distance_to(end_p) > 3.0:
				continue
			if k < pts.size() - 1:
				var out := (pts[k + 1] - pts[k]).normalized()
				if out.dot(heading) > -0.5:
					opts.append([st, 1, k, out])
			if k > 0:
				var out := (pts[k - 1] - pts[k]).normalized()
				if out.dot(heading) > -0.5:
					opts.append([st, -1, k - 1, out])
	return opts

func _pick_next() -> Dictionary:
	# Cruising, it turns at random like any car. On a chase it mostly takes the
	# street that heads towards the player.
	if GameState.heat_level() < 2 or player == null:
		return super()
	var end_p: Vector2 = path[path.size() - 1] if _dir == 1 else path[0]
	var heading: Vector2 = (path[path.size() - 1] - path[path.size() - 2]) if _dir == 1 else (path[0] - path[1])
	heading = heading.normalized()
	var opts := _corner_options(end_p, heading)
	if opts.is_empty():
		return super()
	var to_p := (Vector2(player.global_position.x, player.global_position.z) - end_p).normalized()
	var o: Array = opts[randi() % opts.size()]
	if randf() < 0.75:
		for c in opts:
			if c[3].dot(to_p) > o[3].dot(to_p):
				o = c
	return {"opt": o, "side": turn_side(heading, o[3])}

func _process(delta: float) -> void:
	if lights:
		var before := flash_side(_flash_t)
		_flash_t += delta
		if flash_side(_flash_t) != before:
			_show_lights()

func _physics_process(delta: float) -> void:
	if path.size() < 2:
		return
	_drop_t = maxf(0.0, _drop_t - delta)
	tick(delta)
	_look(delta)
	set_lights(lights_for(GameState.heat_level(), _since_spotted) or _drop_t > 0.0 or show_lights)
	super(delta)

func _look(delta: float) -> void:
	_look_t -= delta
	if _look_t > 0.0 or player == null:
		return
	_look_t = LOOK_EVERY
	var level: int = GameState.heat_level()
	var dist := global_position.distance_to(player.global_position)
	# Cheap tests first; the ray only when everything else says yes.
	if not can_spot(level, dist, true, _spot_cool):
		return
	if not sighting(level, dist, _sees_player()):
		return
	GameState.add_heat(spot_heat(GameState.heat))  # also stops the heat cooling for a while
	GameState.toast.emit(TOAST)
	set_lights(true)
	_whoop()

func _sees_player() -> bool:
	var from := global_position + Vector3(0, 1.3, 0)
	var q := PhysicsRayQueryParameters3D.create(from, player.global_position + Vector3(0, 1.0, 0))
	q.collision_mask = 1
	q.exclude = [get_rid()]
	if player is CollisionObject3D:
		q.exclude.append((player as CollisionObject3D).get_rid())
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()
