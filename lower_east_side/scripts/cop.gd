extends CharacterBody3D
## Beat cop. Chases the player while heat is up; stay within reach too long and you're busted.

const SPEED := 6.0
const CATCH_DIST := 1.8
const CATCH_TIME := 1.2

var target: Node3D
var _catch := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _side := 1.0
var _stuck_t := 0.0
var _stuck_from := Vector3.ZERO
var _model: Node3D
var _hat: Node3D
var _head: BoneAttachment3D

## How far this cop is through an arrest, 0 to 1; the HUD shows it (#62).
func catch_progress() -> float:
	return clampf(_catch / CATCH_TIME, 0.0, 1.0)

func _ready() -> void:
	add_to_group("cops")
	collision_layer = 2
	collision_mask = 1
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.85
	cs.shape = cap
	cs.position.y = 0.92
	add_child(cs)
	var mi := MeshInstance3D.new()
	var m := CapsuleMesh.new()
	m.radius = 0.35
	m.height = 1.85
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.2, 0.55)
	m.material = mat
	mi.mesh = m
	mi.position.y = 0.92
	add_child(mi)
	_model = Art.person({"Azul": Color(0.07, 0.1, 0.24), "Blanco": Color(0.85, 0.72, 0.3), "Negro": Color(0.04, 0.04, 0.06)}, 1.85)
	if _model:
		add_child(_model)
		mi.visible = false
	# Peaked cap that rides on the head bone, so it bobs with the run cycle.
	_hat = Node3D.new()
	_hat.top_level = true
	var navy := StandardMaterial3D.new()
	navy.albedo_color = Color(0.05, 0.06, 0.12)
	navy.roughness = 0.7
	var crown := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.135
	cm.bottom_radius = 0.115
	cm.height = 0.09
	cm.material = navy
	crown.mesh = cm
	crown.position.y = 0.045
	_hat.add_child(crown)
	var band := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.118
	bm.bottom_radius = 0.118
	bm.height = 0.025
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(0.8, 0.66, 0.25)
	gold.metallic = 0.6
	gold.roughness = 0.4
	bm.material = gold
	band.mesh = bm
	band.position.y = 0.013
	_hat.add_child(band)
	var peak := MeshInstance3D.new()
	var pk := BoxMesh.new()
	pk.size = Vector3(0.17, 0.012, 0.09)
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.02, 0.02, 0.02)
	black.roughness = 0.2
	pk.material = black
	peak.mesh = pk
	peak.position = Vector3(0, 0.005, 0.15)
	peak.rotation.x = 0.25
	_hat.add_child(peak)
	add_child(_hat)
	_hat.visible = false
	if _model:
		var sk := _model.find_children("*", "Skeleton3D", true, false)
		if not sk.is_empty():
			var skel := sk[0] as Skeleton3D
			var bi := skel.find_bone("head")
			if bi >= 0:
				_head = BoneAttachment3D.new()
				_head.bone_name = "head"
				skel.add_child(_head)
				_hat.visible = true

func _process(_delta: float) -> void:
	# The head bone sits at the base of the skull; the cap sits just above it.
	if _head and _hat.visible:
		_hat.global_position = _head.global_position + Vector3.UP * 0.07
		_hat.global_rotation = Vector3(0, rotation.y, 0)

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta
	if target == null:
		return
	var to := target.global_position - global_position
	to.y = 0
	var dist := to.length()
	var dir := _steer(to.normalized())
	velocity.x = dir.x * SPEED
	velocity.z = dir.z * SPEED
	move_and_slide()
	# Give up if wedged somewhere out of sight; the director sends a fresh cop.
	_stuck_t += delta
	if _stuck_t > 5.0:
		if global_position.distance_to(_stuck_from) < 2.0 and dist > 12.0:
			queue_free()
			return
		_stuck_t = 0.0
		_stuck_from = global_position
	if dist > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), 0.25)
	if _model:
		Art.animate(_model, true, 1.1)

	# Only a cop on an active chase can make an arrest; after a bust heat is 0.
	if dist < CATCH_DIST and GameState.heat_level() >= 2 and not (target.get("health") != null and target.health.is_down()):
		_catch += delta
		if _catch >= CATCH_TIME:
			_catch = 0.0
			GameState.bust()
	else:
		_catch = max(_catch - delta, 0.0)

func _clear(d: Vector3, reach: float) -> bool:
	var from := global_position + Vector3(0, 1.0, 0)
	var q := PhysicsRayQueryParameters3D.create(from, from + d * reach)
	q.collision_mask = 1
	q.exclude = [get_rid()]
	if target is CollisionObject3D:
		q.exclude.append(target.get_rid())
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _steer(want: Vector3) -> Vector3:
	# Feeler steering: take the clear heading closest to the player, preferring the
	# side we already chose so a cop works its way around a building instead of dithering.
	if _clear(want, 2.5):
		return want
	for deg in [30, 60, 90, 120, 150]:
		for sgn in [_side, -_side]:
			var d := want.rotated(Vector3.UP, deg_to_rad(deg) * sgn)
			if _clear(d, 2.5):
				_side = sgn
				return d
	return -want
