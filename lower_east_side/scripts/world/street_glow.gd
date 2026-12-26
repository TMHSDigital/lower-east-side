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
	var map := ImageTexture.create_from_image(picture)
	_materials = materials + _joined
	_map = {"glow_map": map, "glow_origin": origin, "glow_size": Vector2(size) * CELL}
	for m: ShaderMaterial in _materials:
		_tell(m)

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
