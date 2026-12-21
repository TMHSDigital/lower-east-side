extends Interactable
## A parked car you can break into (E: one item to carry to the fence) or steal to
## drive (F: vehicles/enter_exit.gd swaps it for a drivable copy). A stolen car's spot
## stays empty until the car it became is recycled far away; then it is back.

const Controls := preload("res://scripts/controls.gd")
const Pedestrian := preload("res://scripts/pedestrian.gd")
const StreetRules := preload("res://scripts/street_rules.gd")
const LOOT := ["car stereo", "laptop bag", "GPS unit", "sunglasses case", "phone"]
const RESPAWN := 75.0
const HEAT := 14.0
# About one parked car in four has an alarm: pricier goods, but it screams.
const ALARM_CHANCE := 0.25
const ALARM_HEAT := 30.0
const ALARM_LOOT := ["laptop bag", "phone"]
const PARKED_LAYER := 4  # drivable_car.gd's PARKED_LAYER

var alarm := false:
	set(on):
		alarm = on
		if _light:
			_light.visible = on and not looted

var looted := false
var taken := false  # driven off: hidden, and back when the drivable car is recycled
var _solid: StaticBody3D  # solid to driven cars only (their PARKED_LAYER), not to people or placement rays
var _timer := 0.0
var _model: Node3D
var _paint := Color.WHITE  # marker colour before a break-in
var _light: MeshInstance3D  # the blinking dash light of an alarm car
var _blink := 0.0

## Which of count parked cars have alarms, from the run seed alone, so a continued
## run has the same ones and drawing them moves nothing else the seed places.
static func alarms_for(seed: int, count: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed, "car alarms"])
	var out := []
	for i in count:
		out.append(rng.randf() < ALARM_CHANCE)
	return out

func _ready() -> void:
	var colors := [Color(0.2, 0.25, 0.4), Color(0.5, 0.1, 0.1), Color(0.75, 0.75, 0.72), Color(0.1, 0.1, 0.1), Color(0.75, 0.6, 0.2)]
	setup("", colors[randi() % colors.size()], Vector3(1.8, 1.4, 4.4))
	label.visible = false
	add_to_group("parked_cars")
	_solid = StaticBody3D.new()
	_solid.collision_layer = PARKED_LAYER
	_solid.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.8, 1.3, 4.3)
	cs.shape = box
	cs.position.y = 0.75
	_solid.add_child(cs)
	add_child(_solid)
	var model := Art.car_model()
	if model:
		var holder := Node3D.new()
		holder.add_child(model)
		Art.fit(holder, 4.4)
		add_child(holder)
		marker.visible = false
		_model = holder
	_light = MeshInstance3D.new()
	var bulb := BoxMesh.new()
	bulb.size = Vector3(0.2, 0.1, 0.2)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(1, 0.05, 0.05)
	glow.emission_enabled = true
	glow.emission = Color(1, 0.1, 0.05)
	glow.emission_energy_multiplier = 4.0
	bulb.material = glow
	_light.mesh = bulb
	_light.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# On the roof: the car models have solid windows, so a dash light wouldn't show.
	_light.position = Art.roof_point(_model, self) + Vector3(0, 0.03, 0) if _model else Vector3(0, 1.45, 0)
	_light.visible = alarm
	add_child(_light)

func prompt(player) -> String:
	if looted or taken:
		return ""
	if player.carrying != "":
		return "Hands full. Sell the %s first" % player.carrying
	return "%s: Break into car%s" % [Controls.use_key(), " (alarm!)" if alarm else ""]

func use(player) -> void:
	if looted or taken or player.carrying != "":
		return
	looted = true
	_timer = RESPAWN
	Art.sfx(get_tree(), "break_in")
	_paint = marker.mesh.material.albedo_color
	marker.mesh.material.albedo_color = _paint.darkened(0.5)
	var pool: Array = ALARM_LOOT if alarm else LOOT
	var item: String = pool[randi() % pool.size()]
	player.carry(item)
	GameState.cars_hit += 1
	_light.visible = false
	# People nearby run off; anyone who saw it close up is a witness. One small
	# bump however many saw it, and add_heat scales it down at night like the rest.
	var seen := StreetRules.crime(get_tree(), global_position, ALARM_HEAT if alarm else HEAT)
	var told := " Someone saw you!" if seen else ""
	if alarm:
		Art.sfx(get_tree(), "alert")
		GameState.toast.emit("The alarm is going off! Grabbed a %s. Get it to the fence.%s" % [item, told])
	else:
		GameState.toast.emit("Grabbed a %s. Take it to the fence.%s" % [item, told])

## A copy of the car's fitted model, for the drivable car that replaces it; null if
## the car is the plain marker box (no car models installed).
func model_copy() -> Node3D:
	return _model.duplicate() as Node3D if _model else null

## A one-off look for the car a job wants (jobs/job_spawns.gd): the body washed in
## `body`, with two `stripe` stripes over the roof, so it stands out on a street of
## parked cars. It rides on the model, so the drivable copy (model_copy) keeps it.
func custom_paint(body: Color, stripe: Color) -> void:
	if _model == null:
		marker.mesh.material.albedo_color = body
		return
	var wash := StandardMaterial3D.new()
	wash.albedo_color = Color(body, 0.7)
	wash.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wash.roughness = 0.35
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_overlay = wash
	# The stripes live in the model's holder, in this car's own space.
	var stripes := Node3D.new()
	stripes.name = "Stripes"
	stripes.transform = _model.transform.affine_inverse()
	_model.add_child(stripes)
	var top := Art.roof_point(_model, self)
	var paint := StandardMaterial3D.new()
	paint.albedo_color = stripe
	for x in [-0.22, 0.22]:
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.16, 0.03, 1.5)  # over the cab's roof
		box.material = paint
		mi.mesh = box
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(top.x + x, top.y + 0.01, top.z)
		stripes.add_child(mi)

## Driven off: the car leaves the curb (hidden, not solid, no prompt) until release().
func take() -> void:
	taken = true
	visible = false
	set_deferred("monitoring", false)
	_solid.collision_layer = 0

## The drivable car it became was recycled: the car is back at the curb.
func release() -> void:
	taken = false
	visible = true
	set_deferred("monitoring", true)
	_solid.collision_layer = PARKED_LAYER

## Seconds until a broken-into car can be hit again; 0 when it can be now. Saved with
## the run, so quitting doesn't skip the wait (#83).
func time_left() -> float:
	return _timer if looted else 0.0

## A car broken into before the run was saved: looted again, back after `secs`. Call it
## after the car is in the tree and its alarm is set.
func restore_looted(secs: float) -> void:
	if secs <= 0.0 or looted:
		return
	looted = true
	_timer = minf(secs, RESPAWN)
	_paint = marker.mesh.material.albedo_color
	marker.mesh.material.albedo_color = _paint.darkened(0.5)
	_light.visible = false

func _process(delta: float) -> void:
	if looted:
		_timer -= delta
		if _timer <= 0.0:
			looted = false
			# Restore the stored colour: lightened() does not undo darkened().
			marker.mesh.material.albedo_color = _paint
			_light.visible = alarm
	elif alarm:
		_blink += delta
		_light.visible = fmod(_blink, 1.0) < 0.5
