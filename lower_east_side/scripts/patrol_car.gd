extends "res://scripts/traffic_car.gd"
## The patrol car: one black-and-white cruiser that drives the street network like the
## rest of the traffic (its lane, its corners, stopping for the player and the car
## ahead). While you're Calm it just cruises. Once you're Noticed or worse and it sees
## you within SPOT_RANGE, it flips its red and blue lights on, whoops its siren, and
## the sighting keeps your heat from cooling and adds a little (never a whole level).
## From Wanted up it steers towards you at corners, keeps its lights
## on, and cop_director.gd has it pull over and drop cops off at the curb.
##
## When you drive, it pursues (cop_director.gd sets `pursuing` from vehicles/pursuit.gd):
## faster along the streets, always taking the turn towards you, passing traffic; and
## once it is close with a clear line to your car it leaves the lane and drives straight
## at it, pulling alongside from further off and nosing into it up close. A ram at
## speed knocks a little off the car's health; up against a stopped car it boxes it in.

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
const Waterfront := preload("res://scripts/world/waterfront.gd")
const CHASE_SPEED := 17.0  # m/s along the streets on a chase: a fast player car (28) can pull away
const CHASE_FAST := 24.0  # and on the FDR Drive
const CHASE_ACCEL := 7.0  # m/s² on a chase (traffic picks up at 3)
const DIRECT_RANGE := 35.0  # metres: this close, with a clear line, it drives straight at the car
const DIRECT_LEAVE := 55.0  # and back to the streets past this, or once the line is blocked
const DIRECT_MAX := 20.0  # m/s off the lane
const DIRECT_ACCEL := 8.0
const TURN_RATE := 2.4  # radians a second it can swing round off the lane
const ALONGSIDE_FROM := 9.0  # metres: further off it aims beside the car, closer straight at it
const ALONGSIDE := 2.6  # metres out to the side it aims, pulling alongside
const CONTACT := 0.1  # metres between the bodies that count as touching
const RAM_MIN := 2.0  # m/s closing speed below which a touch does no damage
const RAM_DAMAGE := 2.0  # car health per m/s of closing speed above RAM_MIN (plus 1)...
const RAM_MAX := 12.0  # ...and never more than this a ram: light knocks
const RAM_COOL := 1.2  # seconds between two rams that count
const WALL_ABORT := 1.0  # seconds held up by a wall before it goes back to the streets
const DIRECT_COOL := 3.0  # seconds after that before it tries leaving the lane again
const WHOOP_EVERY := 4.0  # seconds between siren whoops on a chase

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
var pinned := false  # stands exactly where it was put, lights on (the chase pose)
var pursuing := false:  # on a chase after the player's car (cop_director.gd sets it)
	set(on):
		if on and not pursuing:
			var over := _lane_shift  # it stays where it is
			_reset_moves()
			_lane_shift = over
		pursuing = on
var gave_up := false  # the player lost them: cruise and turn at random until found again
var chase_target: Node3D = null  # the car being chased (drivable_car.gd)
var direct := false  # off the lane, driving straight at the car
var rams := 0  # rams that knocked the car's health
var _yaw := 0.0
var _ram_cool := 0.0
var _clear := false
var _clear_t := 0.0
var _wall_t := 0.0
var _direct_cool := 0.0
var _whoop_t := 0.0
var _blend := Vector3.ZERO  # offset eased out after rejoining the lane, so it doesn't jump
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

## Builds a patrol car out of sight while the game loads, and drops it again. The first one ever
## drawn makes the renderer compile how to draw it, which held the game up for a tenth of a
## second when the car came out just after the start.
static func warm_up(parent: Node) -> void:
	var car: Node3D = load("res://scripts/patrol_car.gd").new()
	car.position = Vector3(0, -40, 0)  # under the map
	car.process_mode = Node.PROCESS_MODE_DISABLED
	parent.add_child(car)
	for g in ["patrol", "traffic"]:
		car.remove_from_group(g)
	parent.get_tree().create_timer(0.3).timeout.connect(car.queue_free)

static var _paint_shader: Shader  # one for every patrol car
const PAINT := """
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

## Black and white: every painted (strongly coloured) texel of the body goes black
## on the hood, the tail and below the belt line, white on the doors and the roof. Glass, trim and tyres
## keep their own colours.
func _paint(holder: Node3D) -> void:
	var meshes := holder.find_children("*", "MeshInstance3D", true, false)
	var bodies := meshes.filter(func(m): return m.name.to_lower().contains("body"))
	if bodies.is_empty():
		bodies = meshes
	if _paint_shader == null:
		_paint_shader = Shader.new()
		_paint_shader.code = PAINT
	for mi: MeshInstance3D in bodies:
		if mi.mesh == null:
			continue
		var m := ShaderMaterial.new()
		m.shader = _paint_shader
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
	# front, so a turn at a corner can't sweep into them either. Not for a player at the
	# wheel: their car is met like any car in the lane (two cars nose to nose would
	# otherwise each wait for the other).
	if player and player.get("vehicle") == null:
		var to := player.global_position - global_position
		var over := to.y > OVER  # on a footbridge
		to.y = 0.0
		var fwd := Vector3(sin(rotation.y), 0.0, cos(rotation.y))
		if not over and to.length() < GIVE_WAY + LENGTH * 0.5 and to.normalized().dot(fwd) > -0.2:
			return BLOCK_PLAYER
	return super()

## On a chase, traffic in the lane is passed like a car left standing there.
func _passes(_c: Node3D) -> bool:
	return pursuing

## On a chase it doesn't make room for anyone; they do for it.
func _meets(c: Node3D, fwd: Vector3) -> bool:
	return not pursuing and super(c, fwd)

func _untangle(delta: float) -> bool:
	return not pursuing and super(delta)

## Standing at the curb it waits for nobody, so nobody goes before it.
func _waits_for(c: Node3D) -> bool:
	return _drop_t <= 0.0 and not hold and super(c)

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

func _pick_next() -> Dictionary:
	# Cruising, it turns at random like any car. On a chase it mostly takes the
	# street that heads towards the player.
	if GameState.heat_level() < 2 or player == null or gave_up:
		return super()
	var end_p: Vector2 = path[path.size() - 1] if _dir == 1 else path[0]
	var heading: Vector2 = (path[path.size() - 1] - path[path.size() - 2]) if _dir == 1 else (path[0] - path[1])
	heading = heading.normalized()
	var opts := _corner_options(end_p, heading)
	if opts.is_empty():
		return super()
	var to_p := (Vector2(player.global_position.x, player.global_position.z) - end_p).normalized()
	var o: Array = opts[randi() % opts.size()]
	if pursuing or randf() < 0.75:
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
	if pinned:
		set_lights(true)
		return
	if path.size() < 2:
		return
	_drop_t = maxf(0.0, _drop_t - delta)
	_ram_cool = maxf(0.0, _ram_cool - delta)
	_direct_cool = maxf(0.0, _direct_cool - delta)
	tick(delta)
	_look(delta)
	var chase := pursuing and chase_target != null and is_instance_valid(chase_target) and chase_target.is_inside_tree()
	set_lights(lights_for(GameState.heat_level(), _since_spotted) or _drop_t > 0.0 or show_lights or chase)
	cruise = CRUISE if not chase else CHASE_FAST if street.get("fast", false) else CHASE_SPEED
	accel = CHASE_ACCEL if chase else 3.0
	if chase:
		_whoop_t -= delta
		if _whoop_t <= 0.0:
			_whoop_t = WHOOP_EVERY
			_whoop()
		if _chase_step(delta):
			return
	elif direct:
		direct = false
		snap_to_road()
	super(delta)
	if _blend != Vector3.ZERO:
		_blend = _blend.move_toward(Vector3.ZERO, 5.0 * delta)
		global_position += _blend

## One step of the chase off the lane, if it is close enough with a clear line to the
## car: true if it drove this step (the street-following step is skipped).
func _chase_step(delta: float) -> bool:
	var to := chase_target.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	_clear_t -= delta
	if _clear_t <= 0.0:
		_clear_t = LOOK_EVERY
		_clear = dist < DIRECT_LEAVE and _line_to(chase_target)
	if direct and (dist > DIRECT_LEAVE or not _clear):
		direct = false
		snap_to_road()
	elif not direct and dist < DIRECT_RANGE and _clear and _direct_cool <= 0.0:
		direct = true
		_reset_moves()
		_yaw = rotation.y
		_wall_t = 0.0
		_blend = Vector3.ZERO
	if not direct:
		return false
	_drive_at(delta, to, dist)
	return true

## Steers straight for the chased car, beside it from further off, and stops against
## it: a touch at speed is a ram (a light knock off its health).
func _drive_at(delta: float, to: Vector3, dist: float) -> void:
	var tp := chase_target.global_position
	var tv: Vector3 = chase_target.get("velocity") if chase_target.get("velocity") != null else Vector3.ZERO
	tv.y = 0.0
	var aim := tp
	if dist > ALONGSIDE_FROM:
		var side := chase_target.global_basis.x
		side.y = 0.0
		side = side.normalized()
		var s := 1.0 if side.dot(global_position - tp) >= 0.0 else -1.0
		aim = tp + tv * 0.5 + side * s * ALONGSIDE
	# Beside a car at the map's edge can be past it.
	aim = _inside(aim)
	var want := aim - global_position
	want.y = 0.0
	var diff := 0.0
	if want.length() > 0.1:
		diff = wrapf(atan2(want.x, want.z) - _yaw, -PI, PI)
		_yaw += clampf(diff, -TURN_RATE * delta, TURN_RATE * delta)
	var ts := tv.length()
	var target := clampf(ts + 6.0, 8.0, DIRECT_MAX) if dist > 12.0 else clampf(ts + 3.0, 3.0, 12.0)
	if absf(diff) > 1.2:
		target = minf(target, 5.0)  # swinging round: slow
	_speed = move_toward(_speed, target, (DIRECT_ACCEL if target > _speed else 14.0) * delta)
	var fwd := Vector3(sin(_yaw), 0.0, cos(_yaw))
	var next := global_position + fwd * _speed * delta
	next = _inside(next)
	next.y = 0.08
	var gap := Pursuit.footprint_gap(chase_target.global_transform, Transform3D(Basis(Vector3.UP, _yaw), next))
	if gap < CONTACT:
		var closing := (fwd * _speed - tv).dot(to.normalized() if dist > 0.01 else fwd)
		ram(closing)
		_speed = 0.0
	elif _wall_ahead(fwd):
		_speed = 0.0
		_wall_t += delta
		if _wall_t >= WALL_ABORT:
			direct = false
			_direct_cool = DIRECT_COOL
			snap_to_road()
			return
	else:
		_wall_t = 0.0
		global_position = next
	rotation.y = _yaw

func _inside(p: Vector3) -> Vector3:
	var q := Outline.nearest_within(bounds, Vector2(p.x, p.z))
	return Vector3(q.x, p.y, q.y)

## The patrol car touched the chased car at `closing` m/s: above RAM_MIN, and not
## too soon after the last one, it knocks a little off the car's health.
func ram(closing: float) -> void:
	if closing <= RAM_MIN or _ram_cool > 0.0 or chase_target == null or not chase_target.has_method("take_damage"):
		return
	_ram_cool = RAM_COOL
	rams += 1
	chase_target.take_damage(minf((closing - RAM_MIN) * RAM_DAMAGE + 1.0, RAM_MAX))

## Something solid (a wall, a car in traffic) right ahead, other than the chased car.
func _wall_ahead(fwd: Vector3) -> bool:
	var from := global_position + Vector3(0, 0.8, 0)
	var q := PhysicsRayQueryParameters3D.create(from, from + fwd * (LENGTH * 0.5 + 0.6 + _speed * 0.3))
	q.collision_mask = 1 | Waterfront.LOW_WALL
	q.exclude = _skip()
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()

## A clear line (walls only) from the car's roof to `target`.
func _line_to(target: Node3D) -> bool:
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 1.3, 0), target.global_position + Vector3(0, 1.0, 0))
	q.collision_mask = 1
	q.exclude = _skip()
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

## The bodies a look past: this car, the player, and the car they drive.
func _skip() -> Array[RID]:
	var out: Array[RID] = [get_rid()]
	if player is CollisionObject3D:
		out.append((player as CollisionObject3D).get_rid())
	var v = player.get("vehicle") if player != null else null
	if v is CollisionObject3D and is_instance_valid(v):
		out.append((v as CollisionObject3D).get_rid())
	if chase_target is CollisionObject3D and chase_target != v:
		out.append((chase_target as CollisionObject3D).get_rid())
	return out

## Back onto the nearest street after driving off the lane: the closest point on any
## street, heading the way the car faces, eased over from where it stood. (The
## autotest also puts a patrol car somewhere this way: set its position and heading,
## then snap it.)
func snap_to_road() -> void:
	var here := Vector2(global_position.x, global_position.z)
	var facing := Vector2(sin(rotation.y), cos(rotation.y))
	var best := []
	var best_d := INF
	for st in network:
		var pts: PackedVector2Array = st.pts
		for k in pts.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(here, pts[k], pts[k + 1])
			var d := q.distance_to(here)
			if d < best_d and pts[k].distance_to(pts[k + 1]) > 0.5:
				best_d = d
				best = [st, k, q]
	if best.is_empty():
		return
	var pts: PackedVector2Array = best[0].pts
	var k: int = best[1]
	var dir := 1 if (pts[k + 1] - pts[k]).dot(facing) >= 0.0 else -1
	if not allows(best[0], dir):
		dir = 1
	street = best[0]
	path = pts
	half_width = best[0].w * 0.5
	_seg = k
	_dir = dir
	_t = (pts[k] if dir == 1 else pts[k + 1]).distance_to(best[2])
	_plan = {}
	_reset_moves()
	var before := global_position
	var yaw := rotation.y
	_apply()
	rotation.y = yaw  # _apply eases the heading round from here
	_blend = before - global_position
	_blend.y = 0.0
	if _blend.length() > 8.0:
		_blend = Vector3.ZERO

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
	return _line_to(player)
