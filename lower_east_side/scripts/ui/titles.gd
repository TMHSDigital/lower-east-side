extends Node
## Keeps the floating titles in the street (interactable.gd, the names over a job's people) apart.
## They are drawn at the places themselves, some of them through walls, so two in one line of
## sight would be written over each other, over the HUD's own words, over the player or over a
## shop's sign close by. The one that matters most stays where it is: where the arrow points
## first, then the nearest. Another in its way moves up or down a little to where there is room,
## and fades out while there is none.
## They are drawn over whatever is near them, so that a wall never cuts one in half. One with a
## building before it is hidden whole here, unless it is a landmark (interactable.gd): that one goes
## up, over the shops of the house it shows through, or it would seem to be the name of one of them.
## hud.gd makes one of these.

const EVERY := 0.1  # seconds between looks
const FADE := 6.0  # per second
const GAP := 6.0  # pixels kept between two...
const GAP_BACK := 16.0  # ...and this many before one that made way comes back
const ASIDE := 90.0  # pixels one moves up or down at most...
const SLIDE := 8.0  # ...and how quickly it gets there, per second
const SIGN_NEAR := 22.0  # meters: farther off a shop's sign is too small to matter
const PLATE_NEAR := 45.0  # the same for a street's name plate
const BEHIND := 4.0  # meters behind a sign from which a title makes way for it
const OVER_SHOPS := 4.6  # meters: higher than any shop's sign
const FROM_TOP := 60.0  # pixels under the edge of the screen a title that goes up stops
const WALLS := 1 | 8  # what hides a title: buildings, and the decks overhead (Waterfront.OVERHEAD)

var hud: CanvasLayer
var _t := 0.0
var _want := {}  # label -> whether it is to be seen
var _aside := {}  # label -> how far up or down it belongs, in its own units
var _sizes := {}  # what it says, its font size and its width -> pixels

func _process(delta: float) -> void:
	_t -= delta
	if _t <= 0.0:
		_t = EVERY
		look()
	for l in _want:
		if not is_instance_valid(l):
			continue
		var a: float = move_toward(l.modulate.a, 1.0 if _want[l] else 0.0, FADE * delta)
		if a != l.modulate.a:
			_show(l, a)
		var to: float = _aside.get(l, 0.0)
		if not is_equal_approx(l.offset.y, to):
			l.offset.y = to if a <= 0.0 else lerpf(l.offset.y, to, 1.0 - exp(-SLIDE * delta))

static func _show(l: Label3D, a: float) -> void:
	l.modulate.a = a
	l.outline_modulate.a = a

## Decides which are to be seen now.
func look() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var from := cam.global_position
	var all: Array = []  # [how far, label, where on the screen]
	var hidden: Array[Label3D] = []
	for l: Label3D in get_tree().get_nodes_in_group("titles"):
		if l.text == "" or not l.is_visible_in_tree():
			continue
		var d := from.distance_to(l.global_position)
		if d > l.visibility_range_end + l.visibility_range_end_margin or d < l.visibility_range_begin:
			continue
		var r := on_screen(cam, l)
		if r.size.x <= 0.0:
			if not l.fixed_size:  # it may come into the picture behind a wall: no flash of it there
				_show(l, 0.0)
		elif behind_wall(cam, l):
			hidden.append(l)
		else:
			var up := lift(cam, l, r)
			all.append([0.0 if _is_goal(l) else d, l, Rect2(r.position + Vector2(0, up), r.size), d, up])
	all.sort_custom(func(a, b): return a[0] < b[0])
	var taken: Array = _taken(cam)
	var signs := _signs(cam) if not all.is_empty() else []
	var was := _want
	_want = {}
	_aside = {}
	for e in all:
		var l: Label3D = e[1]
		var r: Rect2 = e[2]
		var old = was.get(l)
		var others := taken
		if e[0] > 0.0:
			others = taken + signs.filter(func(s): return e[3] > s[0] + BEHIND).map(func(s): return s[1])
		var by := room_for(r.grow(GAP if old == null or old else GAP_BACK), others)
		var room := is_finite(by)
		if room:
			taken.append(Rect2(r.position + Vector2(0, by), r.size))
			_aside[l] = -(by + e[4]) * _size_of(l).y / r.size.y
		_want[l] = room
		if old == null:  # just come into range: no flash of it first
			_show(l, 1.0 if room else 0.0)
			l.offset.y = _aside.get(l, 0.0)
	for l in hidden:
		_want[l] = false
		if not was.has(l):
			_show(l, 0.0)

## Whether a building stands between the camera and the middle of a title. Cars and people don't
## count, and landmarks (the ones of fixed size) show through everything.
static func behind_wall(cam: Camera3D, l: Label3D) -> bool:
	return not l.fixed_size and wall_before(cam, l) != Vector3.INF

## Where the first building between the camera and the middle of a title is; Vector3.INF if there is none.
static func wall_before(cam: Camera3D, l: Label3D) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, l.global_position, WALLS)
	var but: Array[RID] = []
	for i in 4:  # past a few cars, no more
		q.exclude = but
		var hit := cam.get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			return Vector3.INF
		if hit.collider is StaticBody3D:
			return hit.position
		but.append(hit.rid)
	return Vector3.INF

## How far up (below 0) a landmark at `r` goes to clear the shops of a house before it, in pixels.
static func lift(cam: Camera3D, l: Label3D, r: Rect2) -> float:
	if not l.fixed_size:
		return 0.0
	var wall := wall_before(cam, l)
	if wall == Vector3.INF or Vector2(wall.x - l.global_position.x, wall.z - l.global_position.z).length() < 3.0:  # its own house
		return 0.0
	var to := cam.unproject_position(Vector3(wall.x, OVER_SHOPS, wall.z)).y - r.size.y
	return minf(maxf(to, FROM_TOP) - r.position.y, 0.0)

## How far down (or up, below 0) a title has to go to touch none of `others`; INF when that is too far.
static func room_for(r: Rect2, others: Array) -> float:
	var tries := [0.0]
	for o: Rect2 in others:
		if r.position.x < o.end.x and r.end.x > o.position.x:
			tries.append(o.position.y - r.end.y - 0.5)
			tries.append(o.end.y - r.position.y + 0.5)
	tries.sort_custom(func(a, b): return absf(a) < absf(b))
	for by: float in tries:
		if absf(by) > ASIDE:
			break
		var there := Rect2(r.position + Vector2(0, by), r.size)
		if not others.any(func(o): return there.intersects(o)):
			return by
	return INF

## Whether the arrow leads here.
func _is_goal(l: Label3D) -> bool:
	var way = get_tree().get_first_node_in_group("waypoint")
	if way == null or way.target_xz == null:
		return false
	return Vector2(l.global_position.x, l.global_position.z).distance_to(way.target_xz) < 2.0

## What is on the screen already: the HUD's own words and bars, the player, and what somebody says.
func _taken(cam: Camera3D) -> Array:
	var out: Array = hud.taken() if hud != null and hud.visible else []
	var p = get_tree().get_first_node_in_group("player")
	if p != null and p.get("vehicle") == null and not cam.is_position_behind(p.global_position):
		var feet := cam.unproject_position(p.global_position)
		var head := cam.unproject_position(p.global_position + Vector3(0, 1.85, 0))
		var half := absf(feet.y - head.y) * 0.2
		out.append(Rect2(head.x - half, head.y, half * 2.0, feet.y - head.y).abs())
	for b: Label3D in get_tree().get_nodes_in_group("bubble"):
		if b.is_visible_in_tree() and b.text != "":
			out.append(on_screen(cam, b))
	return out

## The shop signs and street name plates close enough to read: [how far, where on the screen].
func _signs(cam: Camera3D) -> Array:
	var out := []
	for g in [["street_sign_text", PLATE_NEAR]]:
		for l: Label3D in get_tree().get_nodes_in_group(g[0]):
			var d := cam.global_position.distance_to(l.global_position)
			if d > g[1] or (l.billboard == BaseMaterial3D.BILLBOARD_DISABLED and l.global_basis.z.dot(cam.global_position - l.global_position) < 0.0):
				continue
			var r := on_screen(cam, l)
			if r.size.x > 0.0:
				out.append([d, r])
	for b: Node3D in get_tree().get_nodes_in_group("shop_board"):
		var board: Rect2 = b.get_meta("board")
		var mid := b.to_global(Vector3(0, board.get_center().y, 0))
		var d := cam.global_position.distance_to(mid)
		if d > SIGN_NEAR or b.global_basis.z.dot(cam.global_position - mid) < 0.0:
			continue
		var r := Rect2()
		for c in [board.position, board.end, Vector2(board.position.x, board.end.y), Vector2(board.end.x, board.position.y)]:
			var q := b.to_global(Vector3(c.x, c.y, 0))
			if cam.is_position_behind(q):
				r = Rect2()
				break
			var at := cam.unproject_position(q)
			r = Rect2(at, Vector2.ZERO) if r.size == Vector2.ZERO and r.position == Vector2.ZERO else r.expand(at)
		if r.size.x > 0.0 and r.intersects(cam.get_viewport().get_visible_rect()):
			out.append([d, r])
	return out

## Where a label's words are on the screen; an empty Rect2 behind the camera or off the screen.
func on_screen(cam: Camera3D, l: Label3D) -> Rect2:
	var at := l.global_position
	if cam.is_position_behind(at):
		return Rect2()
	var screen := cam.get_viewport().get_visible_rect()
	var depth := maxf((cam.global_transform.affine_inverse() * at).z * -1.0, 0.05)
	var words := _size_of(l) * l.pixel_size  # meters, or meters at one meter off with fixed_size
	var half := words * 0.5
	var r: Rect2
	if l.billboard == BaseMaterial3D.BILLBOARD_DISABLED:
		r = Rect2(cam.unproject_position(at), Vector2.ZERO)
		for c in [Vector3(-half.x, -half.y, 0), Vector3(half.x, -half.y, 0), Vector3(-half.x, half.y, 0), Vector3(half.x, half.y, 0)]:
			var q: Vector3 = l.global_transform * c
			if cam.is_position_behind(q):
				return Rect2()
			r = r.expand(cam.unproject_position(q))
	else:
		var px := screen.size.y * 0.5 / tan(deg_to_rad(cam.fov) * 0.5) / (1.0 if l.fixed_size else depth)
		var mid := cam.unproject_position(at)
		r = Rect2(mid - half * px, words * px)
		if l.vertical_alignment == VERTICAL_ALIGNMENT_BOTTOM:
			r.position.y -= half.y * px
	return r if r.intersects(screen) else Rect2()

func _size_of(l: Label3D) -> Vector2:
	var key := [l.text, l.font_size, l.width if l.autowrap_mode != TextServer.AUTOWRAP_OFF else -1.0]
	if not _sizes.has(key):
		if _sizes.size() > 400:
			_sizes.clear()
		var f: Font = l.font if l.font else ThemeDB.fallback_font
		_sizes[key] = f.get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_CENTER, key[2], l.font_size)
	return _sizes[key]
