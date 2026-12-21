extends Control
## The aiming marks: while the player aims, a crosshair in the middle of the screen
## (free aim: shots go where it points) or, with a lock, corner brackets round the
## locked target. Drawn in code, like cop_alert.gd.

const LOCK := Color(1.0, 0.32, 0.22)
const CROSS := Color(1.0, 1.0, 0.95, 0.9)
const OUTLINE := Color(0, 0, 0, 0.75)
const BODY_HEIGHT := 1.8  # metres of a body the brackets frame

var _lock_rect := Rect2()  # the locked target's box on screen, or zero size for none
var _aiming := false
var _pulse := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

## The screen box for a body standing at `feet`, as `cam` sees it: its height spans
## feet to head, its width half that. Zero size if it is behind the camera.
static func body_rect(cam: Camera3D, feet: Vector3) -> Rect2:
	var head := feet + Vector3(0, BODY_HEIGHT, 0)
	if cam == null or cam.is_position_behind(feet) or cam.is_position_behind(head):
		return Rect2()
	var a := cam.unproject_position(feet)
	var b := cam.unproject_position(head)
	var h := maxf(absf(a.y - b.y), 24.0)
	var mid := (a + b) * 0.5
	return Rect2(mid - Vector2(h * 0.3, h * 0.5), Vector2(h * 0.6, h))

func _process(delta: float) -> void:
	_pulse += delta
	var player := get_tree().get_first_node_in_group("player")
	_aiming = player != null and bool(player.get("aiming"))
	_lock_rect = Rect2()
	if _aiming:
		var t = player.get("locked")
		if is_instance_valid(t) and t is Node3D:
			_lock_rect = body_rect(get_viewport().get_camera_3d(), (t as Node3D).global_position)
	visible = _aiming
	queue_redraw()

## True while a lock marker is on screen (for tests and the pose).
func showing_lock() -> bool:
	return _aiming and _lock_rect.size != Vector2.ZERO

func _draw() -> void:
	if not _aiming:
		return
	var c := size / 2.0
	if _lock_rect.size == Vector2.ZERO:
		# Free aim: four short ticks round a dot.
		for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(c + d * 7.0, c + d * 18.0, OUTLINE, 4.0)
			draw_line(c + d * 7.0, c + d * 18.0, CROSS, 2.0)
		draw_circle(c, 3.0, OUTLINE)
		draw_circle(c, 1.8, CROSS)
		return
	# Locked: corner brackets round the target, breathing a little.
	var r := _lock_rect.grow(4.0 + 2.0 * sin(_pulse * 6.0))
	var arm := minf(r.size.x, r.size.y) * 0.3
	var corners := [[r.position, Vector2(1, 0), Vector2(0, 1)],
		[Vector2(r.end.x, r.position.y), Vector2(-1, 0), Vector2(0, 1)],
		[Vector2(r.position.x, r.end.y), Vector2(1, 0), Vector2(0, -1)],
		[r.end, Vector2(-1, 0), Vector2(0, -1)]]
	for k in corners:
		var p: Vector2 = k[0]
		var pts := PackedVector2Array([p + k[1] * arm, p, p + k[2] * arm])
		draw_polyline(pts, OUTLINE, 5.0)
		draw_polyline(pts, LOCK, 3.0)
	# A small dot where the shot goes: the target's chest.
	var chest := r.get_center() - Vector2(0, r.size.y * 0.15)
	draw_circle(chest, 3.5, OUTLINE)
	draw_circle(chest, 2.2, LOCK)
