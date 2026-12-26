extends Node
## Whoever stands between the camera and the player goes faint, so you see yourself in a fight:
## rivals, cops and people on the sidewalk, with what they hold. Their shadows stay. A child of
## the player (player.gd), it looks each frame after the camera has been placed.

const FAINT := 0.7  # how far they go: 1 would be out of sight
const GOING := 0.18  # seconds to get there...
const COMING := 0.35  # ...and back
const STAY := 0.8  # seconds they stay faint once out of the way, so nobody flickers at the edge
const HALF := 0.3  # meters to each side of somebody's middle that hide what is behind
const MINE := 0.27  # and of the player that should be seen
const EDGE := 0.2  # more to the side for one who is faint already
const TALL := 1.95
const LYING := 0.5

static var _front: ShaderMaterial
var _faint := {}  # figure -> [how faint 0..1, seconds it stays]

func _init() -> void:
	name = "SeeThrough"
	process_priority = 50  # after player.gd has placed the camera

## Whether somebody standing at `them` hides the player at `me` from a camera at `eye`.
static func hides(eye: Vector3, me: Vector3, them: Vector3, tall := TALL, more := 0.0) -> bool:
	var line := Vector2(me.x - eye.x, me.z - eye.z)
	var far := line.length()
	if far < 0.5:
		return false
	var way := line / far
	var off := Vector2(them.x - eye.x, them.z - eye.z)
	var along := off.dot(way)
	if along < -HALF or along > far - 0.3:
		return false
	var part := clampf(along / far, 0.0, 1.0)
	if absf(off.cross(way)) > HALF + MINE * part + more:
		return false
	# Up and down: from the player's feet to over their head, as high as that is where `them` stands.
	return them.y + tall > lerpf(eye.y, me.y, part) and them.y < lerpf(eye.y, me.y + 1.9, part)

func _process(delta: float) -> void:
	var p := get_parent() as Node3D
	var cam := get_viewport().get_camera_3d()
	var on: bool = cam != null and cam == p.get("_cam") and p.get("vehicle") == null and p.is_visible_in_tree()
	if on:
		var eye := cam.global_position
		for f: Node3D in get_tree().get_nodes_in_group("figures"):
			var at := f.global_position
			if at.distance_squared_to(eye) > 64.0 or p.is_ancestor_of(f) or not f.is_visible_in_tree():
				continue
			var who := f.get_parent()
			var more := EDGE if _faint.has(f) else 0.0
			var tall := LYING if who.is_in_group("lying") else TALL
			if who.has_method("umbrella_up") and who.umbrella_up():
				more += 0.2
				tall += 0.4
			if hides(eye, p.global_position, at, tall, more):
				if not _faint.has(f):
					_faint[f] = [0.0, 0.0]
				_faint[f][1] = STAY
	for f in _faint.keys():
		if not is_instance_valid(f):
			_faint.erase(f)
			continue
		var s: Array = _faint[f]
		s[1] -= delta
		s[0] = move_toward(s[0], 1.0 if on and s[1] > 0.0 else 0.0, delta / (GOING if s[1] > 0.0 else COMING))
		_show(f, s[0])
		if s[0] <= 0.0:
			_faint.erase(f)

## How faint somebody is now, 0 to 1.
func faintness(f: Node3D) -> float:
	return _faint[f][0] if _faint.has(f) else 0.0

func _show(f: Node3D, much: float) -> void:
	if f.get_parent() != null and f.get_parent().get("_fading"):
		return  # a dead body that is going for good
	var parts := f.find_children("*", "GeometryInstance3D", true, false)
	var umbrella = f.get_parent().get("_umbrella") if f.get_parent() != null else null
	if umbrella != null:
		parts += umbrella.find_children("*", "GeometryInstance3D", true, false)
	for g: GeometryInstance3D in parts:
		if g.name == "ContactShadow":
			continue
		g.transparency = FAINT * smoothstep(0.0, 1.0, much)
		if much > 0.0 and g.material_overlay == null:
			g.material_overlay = _front_only()
		elif much <= 0.0 and g.material_overlay == _front:
			g.material_overlay = null

## Writes only how far off they are, before they are drawn: or their far arm would show through
## their back. Hair behind them is drawn before it too (look.gd and crowd.gd).
static func _front_only() -> ShaderMaterial:
	if _front == null:
		_front = ShaderMaterial.new()
		_front.shader = Shader.new()
		_front.shader.code = "shader_type spatial;\nrender_mode unshaded, depth_draw_always, shadows_disabled;\nvoid fragment() {\n\tALBEDO = vec3(0.0);\n\tALPHA = 0.0;\n}\n"
		_front.render_priority = -1
	return _front
