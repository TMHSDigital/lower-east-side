extends StaticBody3D
## A padded practice post with 40 hp, in group "fightable": something to hit for the
## autotest and the brawl screenshot pose. Never placed in normal play; only debug code
## makes one. It wobbles when hit, glows while staggered, and tips over and fades out
## when knocked out.

const Health := preload("res://scripts/combat/health.gd")

const MAX_HP := 40.0
const BODY := Color(0.62, 0.42, 0.24)
const STAGGER_TINT := Color(0.95, 0.75, 0.25)

var health: Node  # Health
## True for a moment after a knockdown blow or the third hit of a combo: a takedown
## lands now. Melee reads it.
var staggered := false
var _stagger_left := 0.0
var _mesh: MeshInstance3D
var _mat: StandardMaterial3D

func _ready() -> void:
	add_to_group("fightable")
	collision_layer = 2  # people, like cops: not in the world layer swings and cameras test
	collision_mask = 0
	health = Health.new()
	health.name = "Health"
	health.max_hp = MAX_HP
	health.regen_per_sec = 0.0
	add_child(health)
	health.hurt.connect(_on_hurt)
	health.downed.connect(_on_downed)
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.7
	shape.shape = cap
	shape.position.y = 0.85
	add_child(shape)
	_mesh = MeshInstance3D.new()
	var m := CapsuleMesh.new()
	m.radius = 0.3
	m.height = 1.7
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = BODY
	_mat.roughness = 0.9
	m.material = _mat
	_mesh.mesh = m
	_mesh.position.y = 0.85
	add_child(_mesh)

## Opens the dummy to a takedown for `seconds`.
func stagger(seconds: float) -> void:
	staggered = true
	_stagger_left = seconds
	_mat.albedo_color = STAGGER_TINT

func _process(delta: float) -> void:
	if staggered:
		_stagger_left -= delta
		if _stagger_left <= 0.0:
			staggered = false
			_mat.albedo_color = BODY

func _on_hurt(_amount: float, _kind: int, source: Node) -> void:
	if health.is_down() or not is_inside_tree():
		return
	# Rock away from the blow and back.
	var away := Vector3.FORWARD
	if source is Node3D:
		away = (global_position - (source as Node3D).global_position)
		away.y = 0
		away = away.normalized() if away.length() > 0.01 else Vector3.FORWARD
	var axis := away.cross(Vector3.UP).normalized() * -1.0
	var tw := create_tween()
	tw.tween_property(_mesh, "rotation", axis * 0.25, 0.06)
	tw.tween_property(_mesh, "rotation", Vector3.ZERO, 0.25).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

func _on_downed(_kind: int, _source: Node) -> void:
	staggered = false
	_mat.albedo_color = BODY
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if not is_inside_tree():
		return
	var tw := create_tween()
	tw.tween_property(_mesh, "rotation:x", -PI / 2, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(_mesh, "position:y", 0.3, 0.45)
	tw.tween_interval(1.5)
	tw.tween_property(_mat, "albedo_color:a", 0.0, 1.0)
