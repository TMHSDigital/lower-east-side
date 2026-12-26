extends Node
## The city is built in square tiles (city_builder.gd), and this gives each as much detail
## as the player can see from where they are:
##   NEAR  the player's tile and the 8 round it: everything on
##   MID   up to 480 m off: seen, but the people who stand there don't fidget. Its signs go
##         up from 240 m, a few at a time, before they are close enough to see
##   FAR   the rest: buildings, streets and the light of the lamps at night; no signs, and
##         no lamp posts, which are thinner than a pixel from there
## Only looks change. Fog doesn't hide a street 500 m long, so buildings and streets never
## go; and colliders, registers, cooldowns and everything else that counts run the same in
## every tile.
##
## On the move, one tile changes a frame. A jump (a respawn, a teleport) goes through
## focus(), which does everything round the new place at once; one that nobody announced is
## noticed the next time _process runs.

const SIZE := 160.0
enum Detail { NEAR, MID, FAR }
const MID_REACH := 480.0
const SLACK := 20.0  # metres past a limit before a tile loses detail, so a border doesn't flicker
const JUMP := 60.0  # metres in one frame that no car can do
const RESCAN := 4.0  # metres the player moves before the tiles are looked over again
const SIGN_REACH := 240.0  # metres to a tile whose signs go up; the furthest sign shows at 180 (signs.gd)
const SIGNS_PER_SEC := 120.0  # going up or coming down; at a car's top speed a new row of tiles needs about 100
const SIGNS_PER_FRAME := 4

const Knocks := preload("res://scripts/world/knocks.gd")
const Signs := preload("res://scripts/signs.gd")

var _follow: Node3D  # the player, or the title screen's camera
var _at := Vector2.INF  # where it was last frame
var _scanned := Vector2.INF  # and when the tiles were last looked over
var _nodes := {}  # tile -> its Node3D (city_builder.gd)
var _detail := {}  # tile -> Detail, for every tile with anything in it and the nine near ones
var _todo: Array[Vector2i] = []  # tiles due a change, the most urgent first
var _lamps: Node  # street_lights.gd
var _figures := {}  # tile -> [AnimationPlayer] of those who stand there all day
var _signs := {}  # tile -> [sign as data (signs.gd)]
var _holders := {}  # tile -> the node its signs are under, while it has any
var _made := {}  # tile -> how many of its signs are up
var _raising: Array[Vector2i] = []  # tiles still short of signs, nearest first
var _clearing: Array[Vector2i] = []  # far tiles with signs still to come down
var _sign_time := 0.0

# ---------------------------------------------------------------- the rules

static func tile_of(p: Vector2) -> Vector2i:
	return Vector2i((p / SIZE).floor())

## Metres from a point to the nearest edge of a tile, 0 inside it.
static func gap(tile: Vector2i, p: Vector2) -> float:
	var corner := Vector2(tile) * SIZE
	return p.distance_to(p.clamp(corner, corner + Vector2(SIZE, SIZE)))

## The detail a tile should have with the player at `player_xz`, given what it has now.
static func detail_for(tile: Vector2i, player_xz: Vector2, was: int) -> int:
	var slack := Vector2(SLACK, SLACK) if was == Detail.NEAR else Vector2.ZERO
	var a := tile_of(player_xz - slack) - Vector2i.ONE
	var b := tile_of(player_xz + slack) + Vector2i.ONE
	if tile.x >= a.x and tile.y >= a.y and tile.x <= b.x and tile.y <= b.y:
		return Detail.NEAR
	var reach := MID_REACH + (SLACK if was == Detail.NEAR or was == Detail.MID else 0.0)
	return Detail.MID if gap(tile, player_xz) < reach else Detail.FAR

## Whether going from a to b in one frame can only be a respawn or a teleport.
static func jumped(a: Vector2, b: Vector2) -> bool:
	return a.distance_to(b) > JUMP

# ---------------------------------------------------------------- the node

func _init() -> void:
	name = "Tiles"
	add_to_group("tiles")  # player.gd's respawn calls focus() through it
	process_priority = 100  # after whatever moves the player this frame

## Takes the finished city over: its tiles, its signs as data (signs.gd's corner_signs and
## shop_fronts), its lamps, and whoever stands about in it; then follows `node`.
func start(city: Node3D, tiles: Dictionary, signs: Array, lamps: Node, node: Node3D) -> void:
	_nodes = tiles
	_lamps = lamps
	for d in signs:
		var tile := tile_of(d.xz)
		if not _signs.has(tile):
			_signs[tile] = []
		_signs[tile].append(d)
	for n in city.get_children():
		var ap: AnimationPlayer = Art.anim_player(n) if n is Interactable else null
		if ap != null:
			var tile := tile_of(_xz(n))
			if not _figures.has(tile):
				_figures[tile] = []
			_figures[tile].append(ap)
	for group in [_nodes, _signs, _figures, lamps.by_tile if lamps != null else {}]:
		for tile in group:
			_detail[tile] = -1
	watch(node)

## Follows another node from now on: the player, or the title screen's camera.
func watch(node: Node3D) -> void:
	_follow = node
	focus(_xz(node))

## Makes the ground round a point live at once: its nine tiles are near, with all their
## signs, when this returns.
func focus(xz: Vector2) -> void:
	_at = xz
	_scanned = xz
	_todo.clear()
	var c := tile_of(xz)
	for x in range(c.x - 1, c.x + 2):
		for y in range(c.y - 1, c.y + 2):
			if not _detail.has(Vector2i(x, y)):
				_detail[Vector2i(x, y)] = -1
	for tile in _detail:
		_set_detail(tile, detail_for(tile, xz, -1))
	_sort_signs(xz)
	for tile in _raising:
		if _detail[tile] == Detail.NEAR:
			while _raise_one(tile):
				pass
		else:
			# The street names, which show from further off than the nine tiles reach. They
			# come before the shops in a tile's list, and there are only a few.
			while _made.get(tile, 0) < _signs[tile].size() and not _signs[tile][_made.get(tile, 0)].has("n"):
				_raise_one(tile)
	_raising.assign(_raising.filter(_short_of_signs))

## The detail a tile has now.
func detail_at(tile: Vector2i) -> int:
	return _detail.get(tile, Detail.FAR)

## Whether the ground round a point is live: its nine tiles near, and all their signs up.
func live_at(xz: Vector2) -> bool:
	var c := tile_of(xz)
	for x in range(c.x - 1, c.x + 2):
		for y in range(c.y - 1, c.y + 2):
			var tile := Vector2i(x, y)
			if detail_at(tile) != Detail.NEAR or _made.get(tile, 0) < _signs.get(tile, []).size():
				return false
	return true

## A copy of every tile's detail, for the tests.
func details() -> Dictionary:
	return _detail.duplicate()

static func _xz(n: Node3D) -> Vector2:
	return Vector2(n.global_position.x, n.global_position.z)

func _process(delta: float) -> void:
	if _follow == null or not is_instance_valid(_follow):
		return
	var xz := _xz(_follow)
	if jumped(_at, xz):
		focus(xz)
		return
	_at = xz
	if xz.distance_to(_scanned) > RESCAN:
		_scan(xz)
		_sort_signs(xz)
	while not _todo.is_empty():
		var tile: Vector2i = _todo.pop_front()
		var want := detail_for(tile, xz, _detail[tile])
		if want != _detail[tile]:
			_set_detail(tile, want)
			_sort_signs(xz)
			break
	_work_on_signs(delta)

## Finds the tiles due a change; the nearest go first.
func _scan(xz: Vector2) -> void:
	_scanned = xz
	_todo.clear()
	for tile: Vector2i in _detail:
		if detail_for(tile, xz, _detail[tile]) != _detail[tile]:
			_todo.append(tile)
	_nearest_first(_todo, xz)

static func _nearest_first(tiles: Array[Vector2i], xz: Vector2) -> void:
	tiles.sort_custom(func(a, b): return gap(a, xz) < gap(b, xz))

func _set_detail(tile: Vector2i, detail: int) -> void:
	if _detail[tile] == detail:
		return
	_detail[tile] = detail
	for ap in _figures.get(tile, []):
		if is_instance_valid(ap):
			if detail != Detail.NEAR and ap.active and ap.is_inside_tree():
				ap.advance(0.0)  # into its pose first: one never yet drawn is still as the model comes, arms out
			ap.active = detail == Detail.NEAR
	if _lamps != null:
		_lamps.set_far(tile, detail == Detail.FAR)

# ---------------------------------------------------------------- signs

## Whether a tile in reach has signs still to go up.
func _short_of_signs(tile: Vector2i) -> bool:
	return _made.get(tile, 0) < _signs[tile].size() and (_detail[tile] == Detail.NEAR or gap(tile, _at) < SIGN_REACH)

func _sort_signs(xz: Vector2) -> void:
	_raising.assign(_signs.keys().filter(_short_of_signs))
	_nearest_first(_raising, xz)
	_clearing.assign(_holders.keys().filter(func(tile): return _detail[tile] == Detail.FAR))

## Puts up a few of the signs that are due, or takes down a few that aren't wanted.
func _work_on_signs(delta: float) -> void:
	if _raising.is_empty() and _clearing.is_empty():
		_sign_time = 0.0
		return
	_sign_time += delta * SIGNS_PER_SEC
	var n := mini(int(_sign_time), SIGNS_PER_FRAME)
	_sign_time = minf(_sign_time - n, 1.0)
	for i in n:
		if not _raising.is_empty():
			_raise_one(_raising[0])
			if not _short_of_signs(_raising[0]):
				_raising.pop_front()
		elif not _clearing.is_empty():
			if not _drop_one(_clearing[0]):
				_clearing.pop_front()

## Puts up a tile's next sign. False once they are all up.
func _raise_one(tile: Vector2i) -> bool:
	var made: int = _made.get(tile, 0)
	if made >= _signs[tile].size():
		return false
	if not _holders.has(tile):
		var holder := Node3D.new()
		holder.name = "Signs"
		if _nodes.has(tile):
			_nodes[tile].add_child(holder)
		else:
			add_child(holder)
		_holders[tile] = holder
	Signs.put_up(_holders[tile], _signs[tile][made])
	if Knocks.now and not _signs[tile][made].has("n"):  # a street sign's pole
		var pole: MeshInstance3D = _holders[tile].get_child(made)
		Knocks.now.add("sign", pole.global_transform, AABB(Vector3(-0.05, -pole.position.y, -0.05), Vector3(0.1, 3.4, 0.1)), pole.set_global_transform, null, pole)
	_made[tile] = made + 1
	return true

## Takes a tile's last sign down. False once there are none.
func _drop_one(tile: Vector2i) -> bool:
	var made: int = _made.get(tile, 0)
	if made > 0:
		var holder: Node3D = _holders[tile]
		var last := holder.get_child(made - 1)
		if Knocks.now:
			Knocks.now.forget(last)
		holder.remove_child(last)
		last.queue_free()
		_made[tile] = made - 1
	if _made[tile] > 0:
		return true
	_holders[tile].queue_free()
	_holders.erase(tile)
	return false
