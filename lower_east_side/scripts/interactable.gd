class_name Interactable
extends Area3D
## Something the player can use with E. Subclasses override prompt() and use().

var label: Label3D
var marker: MeshInstance3D

func setup(title: String, color: Color, size := Vector3(1, 1, 1)) -> void:
	collision_layer = 0
	collision_mask = 1
	monitoring = true
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 2.2
	cs.shape = sph
	cs.position.y = 1.0
	add_child(cs)

	marker = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	box.material = mat
	marker.mesh = box
	marker.position.y = size.y * 0.5
	add_child(marker)

	label = Label3D.new()
	label.text = title
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 40
	label.pixel_size = 0.007
	# Hide the floating title when you're right next to it; the prompt says what it is.
	label.visibility_range_begin = 3.0
	label.visibility_range_end = 45.0
	label.visibility_range_end_margin = 5.0
	label.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	label.outline_size = 10
	var f := Art.font(true)
	if f:
		label.font = f
	label.position.y = size.y + 1.4
	# It turns to the camera, so seen along a wall half of it is inside the wall. So it is drawn
	# over everything, and ui/titles.gd hides it whole while a building is before it (#67).
	label.no_depth_test = true
	label.render_priority = 4  # over the painted words of a shop sign or a street name behind it...
	label.outline_render_priority = 3  # ...with its outline, which lay under them
	label.add_to_group("titles")  # ui/titles.gd keeps them from lying on each other
	add_child(label)

	body_entered.connect(func(b): if b.has_method("set_nearby"): b.set_nearby(self, true))
	body_exited.connect(func(b): if b.has_method("set_nearby"): b.set_nearby(self, false))

## For the places you walk to from afar (the businesses, the fence): the title keeps
## the same size on screen at any distance, so it reads from across the street, and
## shows from farther off, also through buildings (#66, #67). Other labels shrink with distance
## as usual and hide behind buildings.
const LANDMARK_PIXEL := 0.0011  # with fixed_size: about 26 px a line at 1600x900
const LANDMARK_RANGE := 90.0

func make_landmark(height: float, tint := Color(1, 1, 1)) -> void:
	label.position.y = height
	_landmark_tint = tint
	set_landmark(true)

var _landmark_tint := Color(1, 1, 1)

## Switches the title between landmark style and the ordinary one set up in setup().
func set_landmark(on: bool) -> void:
	label.fixed_size = on
	label.pixel_size = LANDMARK_PIXEL if on else 0.007
	label.visibility_range_begin = 2.5 if on else 3.0
	label.visibility_range_end = LANDMARK_RANGE if on else 45.0
	label.modulate = _landmark_tint if on else Color(1, 1, 1)

func prompt(_player) -> String:
	return ""

func use(_player) -> void:
	pass
