extends RefCounted
## The light that street lamps and signs throw on the ground and the lower walls, as a map of
## the city: CELL meters to a pixel, each light added into it once. The shaders of the ground and
## the facades look it up (shaders/glow.gdshaderinc).

const CELL := 2.0

static var on := 0.0  # 0 by day, 1 at night; day_night.gd sets it through night()
static var _materials: Array = []
static var _joined: Array = []  # materials that several cities use, one after the other (join())
static var _map := {}  # what give() set last

var origin := Vector2.ZERO
var size := Vector2i.ONE
var _light := PackedFloat32Array()  # r, g, b for each pixel
var _picture: Image  # what give() made of it

## `area`: what it covers, in map meters.
func _init(area: Rect2) -> void:
	origin = area.position.floor()
	size = Vector2i((area.size / CELL).ceil()).max(Vector2i.ONE)
	_light.resize(size.x * size.y * 3)

## Adds a light `reach` meters wide to each side of p.
func add(p: Vector2, reach: float, color: Color, strength := 1.0) -> void:
	var c := (p - origin) / CELL - Vector2(0.5, 0.5)
	var r := reach / CELL
	for y in range(maxi(0, ceili(c.y - r)), mini(size.y, floori(c.y + r) + 1)):
		for x in range(maxi(0, ceili(c.x - r)), mini(size.x, floori(c.x + r) + 1)):
			var k := 1.0 - (Vector2(x, y) - c).length_squared() / (r * r)
			if k > 0.0:
				k *= k * strength
				var at := (y * size.x + x) * 3
				_light[at] += color.r * k
				_light[at + 1] += color.g * k
				_light[at + 2] += color.b * k

## How much light falls at p, for the tests.
func at(p: Vector2) -> Color:
	var c := Vector2i(((p - origin) / CELL).floor())
	if c.x < 0 or c.y < 0 or c.x >= size.x or c.y >= size.y:
		return Color.BLACK
	var i := (c.y * size.x + c.x) * 3
	return Color(_light[i], _light[i + 1], _light[i + 2])

## Hands the finished map to the materials that show it.
func give(materials: Array) -> void:
	var picture := Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBF, _light.to_byte_array())
	picture.convert(Image.FORMAT_RGBE9995)
	_picture = picture
	var map := ImageTexture.create_from_image(picture)
	_materials = materials + _joined
	_map = {"glow_map": map, "glow_origin": origin, "glow_size": Vector2(size) * CELL}
	for m: ShaderMaterial in _materials:
		_tell(m)

## Moves a light that was added before, also while the map is shown: a lamp post that a car bent.
func move(from: Vector2, to: Vector2, reach: float, color: Color, strength := 1.0) -> void:
	add(from, reach, color, -strength)
	add(to, reach, color, strength)
	if _picture == null or _map.get("glow_origin") != origin or not _map.get("glow_map") is ImageTexture:
		return
	# Only the pixels that changed are worked out anew.
	var r := reach + CELL
	var box := Rect2(from, Vector2.ZERO).expand(to).grow(r)
	box.position = (box.position - origin) / CELL
	box.size /= CELL
	var part := Rect2i(box).intersection(Rect2i(Vector2i.ZERO, size))
	if not part.has_area():
		return
	var bits := PackedFloat32Array()
	for y in range(part.position.y, part.end.y):
		for i in range((y * size.x + part.position.x) * 3, (y * size.x + part.end.x) * 3):
			bits.append(maxf(_light[i], 0.0))  # what is taken away again can end a hair under 0
	var picture := Image.create_from_data(part.size.x, part.size.y, false, Image.FORMAT_RGBF, bits.to_byte_array())
	picture.convert(Image.FORMAT_RGBE9995)
	_picture.blit_rect(picture, Rect2i(Vector2i.ZERO, part.size), part.position)
	(_map.glow_map as ImageTexture).update(_picture)

static func _tell(m: ShaderMaterial) -> void:
	for k in _map:
		m.set_shader_parameter(k, _map[k])
	m.set_shader_parameter("glow_on", on)

## A material that is kept from one city to the next, or made while the game runs, is lit as well.
static func join(m: ShaderMaterial) -> void:
	_joined.append(m)
	_materials.append(m)
	_tell(m)

static func night(d: float) -> void:
	if d == on:
		return
	on = d
	for m in _materials:
		if is_instance_valid(m):
			m.set_shader_parameter("glow_on", d)
