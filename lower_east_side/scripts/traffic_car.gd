extends AnimatableBody3D
## A car driving the street network: follows one street polyline in its right-hand lane,
## U-turns at the end, slows for the player and for the car ahead.

const LENGTH := 4.4
const CRUISE := 8.5  # m/s, about 19 mph: side-street traffic
const LOOKAHEAD := 9.0

var path: PackedVector2Array  # street centreline
var half_width := 5.0
var _seg := 0
var _t := 0.0  # metres along the current segment
var _dir := 1  # 1 = forwards along path, -1 = backwards
var _speed := 0.0
var _engine: AudioStreamPlayer3D
var player: Node3D
var bounds := Rect2()  # turn around when leaving this (the built-up area)
var network: Array = []  # every drivable street: [{pts, w}], for turning at corners

func _ready() -> void:
	add_to_group("traffic")
	sync_to_physics = false
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.9, 1.4, LENGTH)
	col.shape = box
	col.position.y = 0.7
	add_child(col)
	var model := Art.car_model()
	if model:
		var holder := Node3D.new()
		holder.add_child(model)
		Art.fit(holder, LENGTH)
		add_child(holder)
	else:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = box.size
		mi.mesh = bm
		mi.position.y = 0.7
		add_child(mi)
	var s: AudioStream = Art.res(Art.SFX + "engine.ogg")
	if s:
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		_engine = AudioStreamPlayer3D.new()
		_engine.stream = s
		_engine.unit_size = 5.0
		_engine.max_distance = 45.0
		_engine.volume_db = -12.0
		add_child(_engine)
		_engine.play(randf() * 6.0)
	_speed = CRUISE

func start(p: PackedVector2Array, hw: float, seg: int, dir: int) -> void:
	path = p
	half_width = hw
	_seg = seg
	_dir = dir
	_t = 0.0
	_apply()

func distance_along() -> float:
	# Metres travelled along the current segment.
	return _t

func seg_ends() -> Array:
	# [start, end] of the current segment, in driving order.
	var a := path[_seg]
	var b := path[_seg + 1]
	return [a, b] if _dir == 1 else [b, a]

func _apply() -> void:
	var e := seg_ends()
	var a: Vector2 = e[0]
	var b: Vector2 = e[1]
	var fwd := (b - a).normalized()
	var right := Vector2(-fwd.y, fwd.x)
	# Parked cars sit 1.6 m in from the curb; keep clear of them.
	var lane: float = clamp(half_width - 3.6, 1.3, 3.5)
	var p := a + fwd * _t + right * lane
	global_position = Vector3(p.x, 0.08, p.y)
	var want := atan2(fwd.x, fwd.y)
	rotation.y = lerp_angle(rotation.y, want, 0.25)

func _blocked() -> bool:
	var e := seg_ends()
	var d2: Vector2 = (e[1] - e[0]).normalized()
	var fwd := Vector3(d2.x, 0, d2.y)
	var here := global_position
	var check := func(other: Vector3) -> bool:
		var to := other - here
		to.y = 0
		var ahead := to.dot(fwd)
		var side := (to - fwd * ahead).length()
		return ahead > 0.5 and ahead < LOOKAHEAD and side < 2.2
	if player and check.call(player.global_position):
		return true
	for c in get_tree().get_nodes_in_group("traffic"):
		if c != self and check.call(c.global_position):
			return true
	for c in get_tree().get_nodes_in_group("cops"):
		if check.call(c.global_position):
			return true
	return false

func _next_street() -> void:
	# At the end of this OSM way: carry on along another street that starts here,
	# preferring not to double back. U-turn only at a real dead end.
	var end_p: Vector2 = path[path.size() - 1] if _dir == 1 else path[0]
	var e := seg_ends()
	var heading: Vector2 = (e[1] - e[0]).normalized()
	var opts := []
	for st in network:
		var pts: PackedVector2Array = st.pts
		if pts == path:
			continue
		for k in pts.size():
			if pts[k].distance_to(end_p) > 3.0:
				continue
			# Either way along the other street, from the shared corner.
			if k < pts.size() - 1 and (pts[k + 1] - pts[k]).normalized().dot(heading) > -0.5:
				opts.append([st, 1, k])
			if k > 0 and (pts[k - 1] - pts[k]).normalized().dot(heading) > -0.5:
				opts.append([st, -1, k - 1])
	if opts.is_empty():
		_dir = -_dir
		return
	var o = opts[randi() % opts.size()]
	path = o[0].pts
	half_width = o[0].w * 0.5
	_dir = o[1]
	_seg = o[2]

func _physics_process(delta: float) -> void:
	if path.size() < 2:
		return
	var target := 0.0 if _blocked() else CRUISE
	_speed = move_toward(_speed, target, (14.0 if target < _speed else 3.0) * delta)
	_t += _speed * delta
	var e := seg_ends()
	var seg_len: float = e[0].distance_to(e[1])
	while _t > seg_len:
		_t -= seg_len
		var next := _seg + _dir
		if next < 0 or next >= path.size() - 1:
			_next_street()
		else:
			_seg = next
		e = seg_ends()
		seg_len = e[0].distance_to(e[1])
	var here := Vector2(global_position.x, global_position.z)
	if bounds.has_area() and not bounds.has_point(here) and _t > 1.0:
		# Past the edge of the city: U-turn in place, back the way we came.
		_t = maxf(seg_len - _t, 0.0)
		_dir = -_dir
	_apply()
	if _engine:
		_engine.pitch_scale = 0.7 + 0.5 * (_speed / CRUISE)
