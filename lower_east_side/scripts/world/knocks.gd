extends Node3D
## What cars knock over: the street's furniture and the trash on the curb (world/dressing.gd), the
## tables, crates and stands where people work (add_place). A car that meets one sends it flying or
## shoves it aside, loses a little speed and takes a light knock, by how heavy it is. What is set in
## the ground, a lamp or a street sign, bends and stays where it is. Nothing here is solid to a car,
## standing or lying, so none can hold one, throw it up or turn it round.
##
## Every thing is a box that moves by a few lines of its own: it flies, tumbles, slides, stops at
## walls and comes to lie on a side it can lie on. What lies there and is high enough to notice
## stops the player, who can jump over it, and walkers go round it. After a while, when nobody
## sees it, it stands in its place again. Who works at a table picks it up themselves
## (world/keeper.gd).

const Keeper := preload("res://scripts/world/keeper.gd")
const CrashFx := preload("res://scripts/vehicles/crash_fx.gd")
const Ground := preload("res://scripts/world/ground.gd")
const Pedestrian := preload("res://scripts/pedestrian.gd")
const Spray := preload("res://scripts/world/spray.gd")
const Solid := preload("res://scripts/world/solid.gd")
const Waterfront := preload("res://scripts/world/waterfront.gd")

## [kilograms, m/s its bolts cost a car, what it sounds like, more it sounds like]
const KINDS := {
	"phone": [90.0, 0.8, "clang", "glass"], "mailbox": [120.0, 0.8, "clang", ""], "news0": [45.0, 0.2, "clang", ""],
	"news1": [45.0, 0.2, "clang", ""], "news2": [45.0, 0.2, "clang", ""], "meter": [30.0, 0.5, "clang", "coins"],
	"basket": [22.0, 0.0, "clang", ""], "bench": [75.0, 0.4, "clatter", ""], "sofa": [55.0, 0.0, "thump", ""],
	"armchair": [30.0, 0.0, "thump", ""], "cabinet": [50.0, 0.0, "clatter", ""], "mattress": [22.0, 0.0, "thump", ""],
	"tv": [22.0, 0.0, "clatter", "glass"], "suitcase": [9.0, 0.0, "thump", ""], "can": [10.0, 0.0, "clang", ""],
	"tire": [10.0, 0.0, "thump", ""], "bag": [7.0, 0.0, "thump", ""], "box": [3.0, 0.0, "thump", ""],
	"fruitbox": [2.0, 0.0, "clatter", ""], "fruitboxes": [6.0, 0.0, "clatter", ""], "milk": [7.0, 0.0, "clatter", ""],
	"woodchair": [5.0, 0.0, "clatter", ""], "plasticchair": [3.0, 0.0, "clatter", ""], "schoolchair": [5.0, 0.0, "clang", ""],
	"bedframe": [24.0, 0.0, "clang", ""], "microwave": [16.0, 0.0, "clang", "glass"], "dresser": [40.0, 0.0, "clatter", ""],
	"flats": [9.0, 0.0, "thump", ""], "papers": [18.0, 0.0, "thump", ""], "dumpster": [230.0, 0.0, "clang", ""],
	"hydrant": [150.0, 1.4, "clang", ""], "lamp": [170.0, 1.8, "clang", ""], "sign": [35.0, 0.4, "clang", ""], "table": [9.0, 0.0, "clatter", ""],
	"crate": [3.0, 0.0, "clatter", ""], "stool": [5.0, 0.0, "clatter", ""], "chair": [5.0, 0.0, "clatter", ""],
	"truck": [14.0, 0.0, "clang", ""], "parcel": [4.0, 0.0, "thump", ""], "stand": [110.0, 0.0, "clatter", ""],
	"board": [10.0, 0.0, "clatter", ""], "urn": [12.0, 0.0, "clang", ""],
	"fruitstand": [70.0, 0.0, "clatter", ""], "vegstand": [70.0, 0.0, "clatter", ""], "rack": [25.0, 0.0, "clang", ""], "shoetable": [25.0, 0.0, "clatter", ""],
	"fishbox": [95.0, 0.0, "clang", ""], "brooms": [12.0, 0.0, "clatter", ""], "bargain": [35.0, 0.0, "clatter", ""], "recordbin": [45.0, 0.0, "clatter", ""],
	"rugs": [40.0, 0.0, "thump", ""], "herbs": [30.0, 0.0, "clatter", ""], "luggage": [14.0, 0.0, "thump", ""], "flowers": [15.0, 0.0, "clatter", ""],
	"dinette": [14.0, 0.0, "clatter", ""],
}
const BENDS := ["lamp", "sign"]
const BENT := 0.42  # radians at most
const CELL := 4.0  # meters
const CARS := 130.0  # meters from the player that cars count
const HALF := Vector2(0.95, 2.4)  # a car's half width and length
const REACH := 3.6  # meters from the middle of a car to that of anything it can touch
const SLOWEST := 0.5  # m/s: a car this slow touches nothing
const SLOW := 3.0  # up to this it only pushes over and aside
const MOST_LOST := 0.3  # share of its speed one thing takes from a car at most
const FALL := 14.0  # m/s^2
const SLIDE := 8.0  # m/s lost a second along the ground
const LOW := 0.3  # meters: a car rolls over what lies lower, and people step over it
const ASIDE := 5.0  # m/s at most out from under a car
const STABLE := 1.3  # times as high as it is deep, and it won't stay up
const RESTS := 45.0  # seconds before one is put back...
const FAR := 45.0  # ...this far from the player and out of the picture...
const GONE := 125.0  # ...or this far, where it isn't drawn
const MANY := 70  # and sooner when so many lie about
const GUSH := 25.0  # seconds the water runs where a hydrant was
const HOP := 0.6  # seconds it takes somebody to stand one up again
const HARD := 1 | 4 | 32 | Waterfront.LOW_WALL
const LINE := 1.8  # meters from the curb the walkers' line runs (pedestrian.gd, CURB)

enum { STANDS, MOVES, LIES, HOPS, BENDING }

static var now: Node3D

## One of them.
class Thing extends RefCounted:
	var kind := ""
	var of: Object  # what it goes with: a tile of dressing.gd, a place
	var home := Transform3D()
	var mid := Vector3.ZERO  # the middle of its box, in its own meters
	var half := Vector3.ONE * 0.2
	var show: Callable  # (Transform3D): draws it there
	var shape: CollisionShape3D  # what stops the player at it, or null
	var shape_home := Transform3D()
	var rides: Array = []  # what lies on it and is gone while it doesn't stand
	var kept := false  # somebody sees to it (keeper.gd): it isn't put back by itself
	var back := Callable()  # true once its owner is back to stand it up
	var state := STANDS
	var at := Vector3.ZERO  # its middle, on the map and over what it rests on
	var was := Transform3D()
	var will := Transform3D()
	var vel := Vector3.ZERO
	var up := 0.0
	var high := 0.0
	var axis := Vector3.RIGHT
	var falls := Vector3.ZERO  # the way it goes over
	var turn := 0.0  # radians round `axis`...
	var spin := 0.0
	var yaw := 0.0  # ...and then round the vertical
	var yawing := 0.0
	var pivot := 0.0  # 1: goes over its foot, 0: round its middle
	var lean := 0.0  # how far a post is bent...
	var leans := 0.0  # ...and will be
	var rest := 0.0  # seconds it has lain there
	var touched := 9.0  # seconds since a car last did
	var cell := Vector2i.ZERO
	var bend = null  # its entry in Pedestrian.groups

	func basis() -> Basis:
		return Basis(Vector3.UP, yaw) * Basis(axis, turn) * home.basis

	## How far it reaches from its middle along a way.
	func reach(way: Vector3, b: Basis) -> float:
		return absf(b.x.dot(way)) * half.x + absf(b.y.dot(way)) * half.y + absf(b.z.dot(way)) * half.z

	func pose() -> Transform3D:
		if lean != 0.0:  # over its foot, on the ground
			var foot := home * Vector3(mid.x, 0, mid.z) * Vector3(1, 0, 1)
			return Transform3D(Basis(), foot) * Transform3D(Basis(axis, lean), Vector3.ZERO) * Transform3D(Basis(), -foot) * home
		var b := basis()
		return Transform3D(b, at - b * mid)

var player: Node3D
var things := {}  # cell -> [Thing], of those that stand or lie
var with := {}  # what they go with, its instance id -> [Thing]
var moving: Array[Thing] = []
var lying: Array[Thing] = []
var keepers: Array = []  # world/keeper.gd
var hits := 0
var cars: Array = []  # those near enough to the player to matter
var _tick := 0
var _sounds := {}
var _look := 0
var _water: GPUParticles3D
var _hiss: AudioStreamPlayer3D
var _runs := 0.0  # seconds it still does

func _init() -> void:
	name = "Knocks"
	now = self
	process_physics_priority = 10  # after the cars

func _exit_tree() -> void:
	for t in lying:
		_straight(t)
	if now == self:
		now = null

# ---------------------------------------------------------------- what there is

## Something of `kind` that stands at `home` and is `box` large, its own meters. `show` draws it
## elsewhere, `shape` is what stops the player at it.
func add(kind: String, home: Transform3D, box: AABB, show: Callable, shape: CollisionShape3D = null, of: Object = null) -> Thing:
	var t := Thing.new()
	t.kind = kind
	t.home = home
	t.mid = box.get_center()
	t.half = box.size * 0.5
	t.show = show
	t.shape = shape
	t.of = of
	if shape:
		t.shape_home = shape.global_transform if shape.is_inside_tree() else home
	if of:
		if not with.has(of.get_instance_id()):
			with[of.get_instance_id()] = []
		with[of.get_instance_id()].append(t)
	_stand(t)
	return t

## Draws one of many at `at`: what `show` is for things of a MultiMesh.
static func draw(at: Transform3D, by: MultiMeshInstance3D, i: int) -> void:
	if is_instance_valid(by):
		by.multimesh.set_instance_transform(i, at)

## A node of its own, in the tree already.
func add_node(kind: String, n: Node3D, shape: CollisionShape3D = null, of: Object = null) -> Thing:
	var into := n.global_transform.affine_inverse()
	var box := AABB()
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false) + ([n] if n is MeshInstance3D else []):
		if mi.mesh:
			var b := (into * mi.global_transform) * mi.mesh.get_aabb()
			box = b if box.size == Vector3.ZERO else box.merge(b)
	if box.size == Vector3.ZERO:
		box = AABB(Vector3(-0.2, 0, -0.2), Vector3(0.4, 0.4, 0.4))
	return add(kind, n.global_transform, box, func(at: Transform3D):
		if is_instance_valid(n):
			n.global_transform = at, shape, of)

## Everything that goes with `of` is gone (a tile the player has left).
func forget(of: Object) -> void:
	for t in with.get(of.get_instance_id(), []):
		_drop(t)
	with.erase(of.get_instance_id())

## The one thing of `of`'s that goes with this shape, for good.
func drop(shape: CollisionShape3D, of: Object) -> void:
	for t in with.get(of.get_instance_id(), []).duplicate():
		if t.shape == shape:
			_drop(t)
			with[of.get_instance_id()].erase(t)

func _drop(t: Thing) -> void:
	_straight(t)
	_unfile(t)
	moving.erase(t)
	lying.erase(t)

## Puts what lies within `r` meters of p back: the game is about to use the place.
func clear(p: Vector2, r: float) -> void:
	for t in lying.duplicate():
		if Vector2(t.at.x, t.at.z).distance_to(p) < r and not t.kept:
			put_back(t)

## What stood at p and doesn't now, or null.
func gone_from(p: Vector2) -> Thing:
	for t in moving + lying:
		if not t.kind in BENDS and Vector2(t.home.origin.x, t.home.origin.z).distance_to(p) < 0.3:
			return t
	return null

static func cell_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))

func _file(t: Thing) -> void:
	t.cell = cell_of(t.at)
	if not things.has(t.cell):
		things[t.cell] = []
	things[t.cell].append(t)

func _unfile(t: Thing) -> void:
	if things.has(t.cell):
		things[t.cell].erase(t)
		if things[t.cell].is_empty():
			things.erase(t.cell)

func _stand(t: Thing) -> void:
	t.state = STANDS
	t.turn = 0.0
	t.lean = 0.0
	t.yaw = 0.0
	t.spin = 0.0
	t.yawing = 0.0
	t.high = 0.0
	t.up = 0.0
	t.vel = Vector3.ZERO
	t.at = t.home * t.mid
	t.will = t.home
	t.was = t.home
	_file(t)

## In its place again, as good as new.
func put_back(t: Thing) -> void:
	_straight(t)
	moving.erase(t)
	lying.erase(t)
	_unfile(t)
	_stand(t)
	t.show.call(t.home)
	for n in t.rides:
		if is_instance_valid(n):
			n.visible = true
	_solid(t, true)

## Walkers needn't go round it any more.
func _straight(t: Thing) -> void:
	if t.bend != null:
		Pedestrian.groups.erase(t.bend[0])
		t.bend = null

func _solid(t: Thing, on: bool) -> void:
	if t.shape == null or not is_instance_valid(t.shape):
		return
	if on and t.shape.is_inside_tree():
		t.shape.global_transform = (t.pose() * t.home.affine_inverse() * t.shape_home).orthonormalized()
	t.shape.set_deferred("disabled", not on)

## A place where somebody works, or that has things standing about. `parts` is what it says of
## itself (knock_parts): {"person": who, or null, "solid": what stops the player there, "things":
## [[kind, node, the number of its shape in `solid` or -1, [what lies on it]]]}.
func add_place(place: Area3D, parts: Dictionary) -> void:
	var shapes: Array = parts.solid.find_children("*", "CollisionShape3D", true, false) if parts.get("solid") else []
	var all := []
	for p in parts.things:
		var t := add_node(p[0], p[1], shapes[p[2]] if p[2] >= 0 else null, place)
		t.rides = p[3] if p.size() > 3 else []
		t.kept = parts.get("person") != null
		all.append(t)
	if parts.get("person") == null:
		return
	var k := Keeper.new()
	k.setup(place, parts.person, shapes[0] if not shapes.is_empty() else null, self)
	k.things = all
	keepers.append(k)

# ---------------------------------------------------------------- cars

func _physics_process(delta: float) -> void:
	_tick += 1
	if _tick % 20 == 1:
		_find_cars()
	if not cars.all(_is_there):  # traffic takes cars away at any time
		cars = cars.filter(_is_there)
		_tick = 0  # look again
	for i in cars.size():
		var c = cars[i]
		if c.is_in_group("drivable") or (i + _tick) % 2 == 0:  # traffic keeps to its lanes
			_car(c, speed_of(c), delta if c.is_in_group("drivable") else delta * 2.0)
	for t in moving.duplicate():
		step(t, delta)
	for k in keepers:
		k.step(delta)
	_rest(delta)
	if _runs > 0.0:
		_runs -= delta
		if _runs <= 0.0 and is_instance_valid(_water):
			_water.emitting = false
			_hiss.stop()

static func _is_there(car) -> bool:
	return is_instance_valid(car) and car.is_inside_tree()

func _find_cars() -> void:
	cars = get_tree().get_nodes_in_group("drivable") + get_tree().get_nodes_in_group("traffic")
	if is_instance_valid(player) and player.is_inside_tree():
		var p := player.global_position
		cars = cars.filter(func(c): return c.global_position.distance_squared_to(p) < CARS * CARS)
	cars = cars.filter(func(c): return c is Node3D and c.is_inside_tree())

static func speed_of(car) -> Vector3:
	if not is_instance_valid(car):
		return Vector3.ZERO
	var v: Vector3 = car.velocity if car.is_in_group("drivable") else car.global_basis.z * car._speed
	return v * Vector3(1, 0, 1)

## A car on its way at `v`: whatever its footprint touches goes over.
func _car(car: Node3D, v: Vector3, delta: float) -> void:
	v.y = 0.0
	var spd := v.length()
	if spd < SLOWEST:
		return
	var here := car.global_position
	var a := cell_of(here - Vector3(REACH, 0, REACH))
	var b := cell_of(here + Vector3(REACH, 0, REACH))
	for x in range(a.x, b.x + 1):
		for y in range(a.y, b.y + 1):
			var all = things.get(Vector2i(x, y))
			if all != null:
				for t: Thing in all.duplicate():
					_meet(car, v, spd, t, delta)
	for t in moving:
		if absf(t.at.x - here.x) < REACH and absf(t.at.z - here.z) < REACH:
			_meet(car, v, spd, t, delta)

## How deep a thing is in the footprint of a car, to the side it is nearer to: 0 if it isn't.
static func depth(car: Transform3D, t: Thing) -> float:
	var off := t.at - car.origin
	off.y = 0.0
	var b := t.basis()
	var x := Vector3(car.basis.x.x, 0, car.basis.x.z).normalized()
	var z := Vector3(car.basis.z.x, 0, car.basis.z.z).normalized()
	var over := HALF.x + t.reach(x, b) - absf(off.dot(x))
	if over <= 0.0 or HALF.y + t.reach(z, b) - absf(off.dot(z)) <= 0.0:
		return 0.0
	# And seen from the thing: a long one at an angle isn't as wide as its box.
	for way: Vector3 in [b.x, b.y, b.z]:
		way.y = 0.0
		if way.length() > 0.5 * way.length() + 0.3:
			way = way.normalized()
			if absf(x.dot(way)) * HALF.x + absf(z.dot(way)) * HALF.y + t.reach(way, b) < absf(off.dot(way)):
				return 0.0
	return over

func _meet(car: Node3D, v: Vector3, spd: float, t: Thing, delta: float) -> void:
	if t.state == HOPS or t.state == BENDING or absf(car.global_position.y - (t.at.y - t.reach(Vector3.UP, t.basis()))) > 1.5:
		return
	var deep := depth(car.global_transform, t)
	if deep <= 0.0:
		return
	if t.kind == "hydrant" and t.state == STANDS and not Spray.now.is_empty() and Spray.now.at.distance_to(Vector2(t.at.x, t.at.z)) < 0.5:
		return  # somebody has it open: the block needs that one
	if t.kind in BENDS:
		if t.touched > 1.0:
			_bend(car, v, spd, t)
		t.touched = 0.0
		return
	var tall := t.reach(Vector3.UP, t.basis())
	if t.state != STANDS and (tall * 2.0 < LOW or t.high > 1.1):
		if t.touched > 1.0 and t.high < 0.1 and spd > SLOW:
			_rumble(car, KINDS[t.kind][0], spd)
		t.touched = 0.0
		return
	var fwd := v / spd
	var left := Vector3(fwd.z, 0, -fwd.x)
	var side := _side(t, car, left)
	if t.state == STANDS or (t.state == LIES and t.touched > 1.0):
		_knock(car, v, spd, t, side * left, t.state == STANDS)
		return
	# Still in its way: out from under it, and no slower than it comes.
	t.touched = 0.0
	if t.state == LIES:
		_go(t)
	var ahead := (t.at - car.global_position).dot(fwd)
	if ahead > 0.0:
		var pace := t.vel.dot(fwd)
		if pace < spd:
			t.vel += fwd * (spd - pace)
	var by := left * side * minf(deep + 0.05, ASIDE * delta)
	if _free(t, by, car) == Vector3.ZERO:
		t.at += by
	if t.vel.dot(left) * side < 1.5:
		t.vel += left * side * 0.6

## Out to the side of a car it is on; from the middle, off the roadway.
static func _side(t: Thing, car: Node3D, left: Vector3) -> float:
	var over := (t.at - car.global_position).dot(left)
	if absf(over) > 0.35 or Ground.now == null:
		return 1.0 if over >= 0.0 else -1.0
	var l: float = Ground.now.to_curb(Vector2(t.at.x, t.at.z) + Vector2(left.x, left.z) * 1.5)
	var r: float = Ground.now.to_curb(Vector2(t.at.x, t.at.z) - Vector2(left.x, left.z) * 1.5)
	return 1.0 if l <= r else -1.0

## The share of its speed a car going `spd` m/s loses to a thing of a kind.
static func lost(kind: String, spd: float) -> float:
	var k: Array = KINDS[kind]
	return clampf(k[0] / (1400.0 + k[0]) + k[1] / maxf(spd, 2.0), 0.0, MOST_LOST)

## And the health.
static func damage(kind: String, spd: float) -> float:
	return maxf(0.0, spd - 4.0) * KINDS[kind][0] / 600.0

func _knock(car: Node3D, v: Vector3, spd: float, t: Thing, out: Vector3, first: bool) -> void:
	var k: Array = KINDS[t.kind]
	var light := clampf(60.0 / (k[0] + 30.0), 0.3, 1.0)
	var fwd := v / spd
	_go(t)
	t.touched = 0.0
	t.vel = v * 1.05 + fwd * (light * 1.5 if spd > SLOW else 0.1) + out * (0.7 if spd < SLOW else 1.4 + spd * 0.1)
	t.up = 0.0 if spd < SLOW else minf(0.5 + spd * 0.17 * light, 3.8)
	t.pivot = clampf(1.0 - spd / 10.0, 0.0, 1.0)
	if first or spd > 6.0:
		_tip(t, (fwd + out * 0.35).normalized(), clampf(1.0 + spd * 0.45 * light, 1.2, 9.0))
		t.yawing = signf(out.dot(Vector3(fwd.z, 0, -fwd.x))) * minf(spd * 0.22 * light, 3.0)
	_felt(car, fwd, spd, t, 1.0 if first else 0.4)
	if first and t.kind == "hydrant":
		_gush(t.home.origin)

## The water where a hydrant was, until the pressure is gone.
func _gush(at: Vector3) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if not is_instance_valid(_water):
		_water = GPUParticles3D.new()
		_water.amount = 420
		_water.lifetime = 1.5
		_water.local_coords = false
		_water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_water.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
		_water.visibility_aabb = AABB(Vector3(-4, -1, -4), Vector3(8, 8, 8))
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.07
		pm.direction = Vector3.UP
		pm.spread = 7.0
		pm.initial_velocity_min = 5.5
		pm.initial_velocity_max = 7.6
		pm.gravity = Vector3(0, -9.8, 0)
		_water.process_material = pm
		var q := QuadMesh.new()
		q.size = Vector2(0.035, 0.24)
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/drops.gdshader")
		m.set_shader_parameter("opacity", 0.6)
		q.material = m
		_water.draw_pass_1 = q
		add_child(_water)
	_water.global_position = Vector3(at.x, 0.05, at.z)
	_water.emitting = true
	if _hiss == null:
		_hiss = AudioStreamPlayer3D.new()
		_hiss.stream = load(Art.SFX + "hydrant.wav")
		_hiss.volume_db = -6.0
		_hiss.unit_size = 5.0
		_hiss.max_distance = 60.0
		_water.add_child(_hiss)
	_hiss.play()
	_runs = GUSH

## A post gives way at its foot, a little more each time, and stands on.
func _bend(car: Node3D, v: Vector3, spd: float, t: Thing) -> void:
	var fwd := v / spd
	var first := t.state == STANDS
	if first:
		t.axis = Vector3.UP.cross(fwd).normalized()
		_go(t)
		t.state = BENDING
	else:
		_go(t)
		t.state = BENDING
	t.leans = minf(t.lean + (0.1 + spd * 0.014) * (1.0 if first else 0.4), BENT)
	t.spin = 0.0
	_felt(car, fwd, spd, t, 1.0 if first else 0.3)

## What the car, the street and everybody's ears make of it.
func _felt(car: Node3D, fwd: Vector3, spd: float, t: Thing, share: float) -> void:
	var k: Array = KINDS[t.kind]
	var first := share == 1.0
	hits += 1
	var hard: float = (spd * clampf(k[0] / 350.0, 0.03, 0.35) + k[1] * 0.5) * share
	if car.has_method("met_thing"):
		if first and t.kind == "hydrant" and car.has_method("hit_hydrant"):
			car.hit_hydrant(t.at, spd)
		car.met_thing(fwd, lost(t.kind, spd) * share, hard, damage(t.kind, spd) * share)
	_sound(t, k[2], clampf(-20.0 + spd * 1.1 + k[0] * 0.04, -18.0, 0.0))
	if first:
		if k[3] != "" and spd > SLOW:
			_sound(t, k[3], clampf(-20.0 + spd, -16.0, -3.0))
			if k[3] == "glass" and DisplayServer.get_name() != "headless":
				CrashFx.splinters(self, t.at + Vector3(0, 0.4, 0), fwd, spd * 0.7)
		if spd > SLOW and k[0] > 15.0:
			_alarm(t.at, spd, car.get("occupant"))

## People close by run from a crash.
func _alarm(at: Vector3, spd: float, driver) -> void:
	for p in get_tree().get_nodes_in_group("pedestrians"):
		if p.visible and p.global_position.distance_to(at) < 6.0:
			p.scare(at)
	get_tree().call_group("regulars_street", "crash", at, spd * 0.6, driver)

func _rumble(car: Node3D, kilos: float, spd: float) -> void:
	var b = car.get("body") if car.is_in_group("drivable") else car.get("chassis")
	if b != null:
		b.bump(clampf(spd * 0.03, 0.1, 0.45) * clampf(kilos / 20.0, 0.3, 1.0))

func _go(t: Thing) -> void:
	if t.state == MOVES:
		return
	var stood := t.state == STANDS
	if stood:
		t.set_meta("ground", Ground.height_at(Vector2(t.at.x, t.at.z)))
		t.high = maxf(0.0, t.at.y - t.half.y - float(t.get_meta("ground")))
	_unfile(t)
	lying.erase(t)
	_straight(t)
	_solid(t, false)
	for n in t.rides:
		if is_instance_valid(n):
			n.visible = false
	t.state = MOVES
	t.rest = 0.0
	moving.append(t)
	if stood:  # what lay on top of it comes down
		for o: Thing in things.get(t.cell, []).duplicate():
			if o.state == STANDS and o.home.origin.y > 0.2 and o.at.distance_to(t.at) < 0.9 and o.kind == t.kind:
				_go(o)

# ---------------------------------------------------------------- how they move

## Whether it can stay on the side it has down after so many quarter turns round its x (or z).
static func stays(half: Vector3, about_x: bool, quarters: int) -> bool:
	var high := half.y if quarters % 2 == 0 else (half.z if about_x else half.x)
	var across := half.x if about_x else half.z
	var deep := (half.z if about_x else half.x) if quarters % 2 == 0 else half.y
	return high <= STABLE * minf(across, deep)

## Sends it over toward `way`: round the one of its two axes that goes with that, and on which it
## can come to lie, with room for it there.
func _tip(t: Thing, way: Vector3, spin: float) -> void:
	var turned := Basis(Vector3.UP, t.yaw) * t.home.basis.orthonormalized()
	var best := -INF
	var goes := Vector3.FORWARD
	var about_x := true
	var steady := stays(t.half, true, 1) or stays(t.half, false, 1)
	for k in 4:
		var x := k < 2
		var g: Vector3 = (turned.z if x else turned.x) * (1.0 if k % 2 == 0 else -1.0)
		g = (g * Vector3(1, 0, 1)).normalized()
		var good := g.dot(way)
		if steady and not stays(t.half, x, 1):
			good -= 4.0
		if t.half.y > 0.5 and is_inside_tree() and _wall(t, g, t.half.y * 2.0 + 0.3):
			good -= 2.0
		if good > best:
			best = good
			goes = g
			about_x = x
	if t.state == MOVES and absf(t.turn) > 0.01:
		t.spin = maxf(t.spin, spin * 0.5)  # it lies on a side already: over it goes the same way
		return
	t.yaw = 0.0
	t.falls = goes
	t.axis = Vector3.UP.cross(goes).normalized()
	t.turn = 0.0
	t.spin = spin
	t.set_meta("x", about_x)

func _wall(t: Thing, way: Vector3, far: float) -> bool:
	var from := Vector3(t.at.x, 0.8, t.at.z)
	return not get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + way * far, 1 | 32 | Waterfront.LOW_WALL, not_solid())).is_empty()

## The bodies that nothing here stops at.
func not_solid() -> Array[RID]:
	var out: Array[RID] = []
	for c in cars:
		if is_instance_valid(c) and c is CollisionObject3D:
			out.append(c.get_rid())
	if player is CollisionObject3D:
		out.append((player as CollisionObject3D).get_rid())
	return out

## What stops it on its way `by`: the way out of that, or zero for nothing.
func _free(t: Thing, by: Vector3, _car_too: Node3D = null) -> Vector3:
	var far := by.length()
	if far < 0.0001 or not is_inside_tree():
		return Vector3.ZERO
	var way := by / far
	var from := Vector3(t.at.x, maxf(0.35, t.high + 0.35), t.at.z)
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + way * (far + minf(t.reach(way, t.basis()), 1.2)), HARD, not_solid()))
	if hit.is_empty():
		return Vector3.ZERO
	var n: Vector3 = hit.normal * Vector3(1, 0, 1)
	return n.normalized() if n.length() > 0.1 else -way

## A tick of one that moves.
func step(t: Thing, delta: float) -> void:
	t.was = t.will
	t.touched += delta
	if t.state == HOPS:
		_hop(t, delta)
		return
	if t.state == BENDING:  # over, past it and back
		t.spin += ((t.leans - t.lean) * 160.0 - t.spin * 9.0) * delta
		t.lean = clampf(t.lean + t.spin * delta, 0.001, BENT * 1.4)
		t.will = t.pose()
		if absf(t.spin) < 0.02 and absf(t.leans - t.lean) < 0.004:
			t.lean = t.leans
			t.will = t.pose()
			_lie(t)
		return
	if t.state != MOVES:
		return
	t.up -= FALL * delta
	t.high += t.up * delta
	if t.high <= 0.0:
		var fell := -t.up
		t.high = 0.0
		t.up = 0.0
		if fell > 2.2:
			t.up = fell * 0.25
			t.spin *= 0.7
			t.yawing *= 0.6
			_sound(t, KINDS[t.kind][2], clampf(-26.0 + fell * 2.5, -24.0, -8.0), 1.15)
	var down := t.high <= 0.0
	t.vel = t.vel.move_toward(Vector3.ZERO, (SLIDE if down else 0.6) * delta)
	t.yawing = move_toward(t.yawing, 0.0, (4.0 if down else 0.3) * delta)
	t.yaw += t.yawing * delta
	var before := t.turn
	_turn(t, down, delta)
	var by := t.vel * delta
	if t.pivot > 0.0 and before < PI * 0.5:
		by += t.falls * (sin(minf(t.turn, PI * 0.5)) - sin(before)) * t.half.y * t.pivot
	var out := _free(t, by)
	if out != Vector3.ZERO:
		t.vel = t.vel.bounce(out) * 0.35
		by = Vector3.ZERO
	t.at += by
	_height(t, delta)
	t.will = t.pose()
	if down and t.up <= 0.0 and t.vel.length() < 0.1 and t.spin == 0.0 and t.touched > 0.15:
		_lie(t)

func _height(t: Thing, delta: float) -> void:
	var ground := Ground.height_at(Vector2(t.at.x, t.at.z))
	var base: float = t.get_meta("ground", ground)
	base = move_toward(base, ground, delta * 1.5)
	t.set_meta("ground", base)
	t.at.y = base + t.high + t.reach(Vector3.UP, t.basis())

## Round its axis: freely in the air; on the ground it falls onto the next side it can lie on.
func _turn(t: Thing, down: bool, delta: float) -> void:
	if t.spin == 0.0:
		return
	if not down:
		t.turn += t.spin * delta
		return
	var x: bool = t.get_meta("x", true)
	var next := maxi(1, ceili(t.turn / (PI * 0.5) - 0.02))
	while not stays(t.half, x, next) and (stays(t.half, x, next + 1) or next < 1):
		next += 1
	var goal := next * PI * 0.5
	t.spin = minf(t.spin + (3.0 + 9.0 * absf(sin(t.turn))) * delta / clampf(t.half.y, 0.4, 2.6), 10.0)
	if t.turn + t.spin * delta < goal:
		t.turn += t.spin * delta
	elif t.spin > 5.5 and t.vel.length() > 5.0:
		t.turn += t.spin * delta  # and over once more
		t.spin *= 0.6
	else:
		t.turn = goal
		t.spin = 0.0

func _lie(t: Thing) -> void:
	t.state = LIES
	t.vel = Vector3.ZERO
	t.was = t.will
	t.show.call(t.will)
	moving.erase(t)
	lying.append(t)
	_file(t)
	if t.kind in BENDS:
		return
	var tall := t.reach(Vector3.UP, t.basis()) * 2.0
	if tall < LOW + 0.05:
		return
	_solid(t, true)
	if player is CharacterBody3D and player.is_inside_tree() and Vector2(player.global_position.x - t.at.x, player.global_position.z - t.at.z).length() < 2.0:
		Solid.let_out(player)
	_round(t)

## Walkers go round what lies on their line, on whichever side is nearer.
func _round(t: Thing) -> void:
	if Ground.now == null:
		return
	var p := Vector2(t.at.x, t.at.z)
	var off: float = -Ground.now.to_curb(p)
	var out := Vector2(Ground.now.to_curb(p + Vector2(0.5, 0)) - Ground.now.to_curb(p - Vector2(0.5, 0)),
		Ground.now.to_curb(p + Vector2(0, 0.5)) - Ground.now.to_curb(p - Vector2(0, 0.5)))
	if out.length() < 0.3 or off < 0.0:
		return
	out = out.normalized()  # to the street
	var b := t.basis()
	var wide := t.reach(Vector3(out.x, 0, out.y), b) + 0.35
	var gap := LINE - off  # the line is this much nearer to the wall than the thing
	if absf(gap) >= wide:
		return
	var by := -out * (wide - gap) if gap >= 0.0 else out * (wide + gap)
	if by.dot(out) > 0.0 and LINE - by.length() < 0.55:
		by = -out * (wide - gap)  # not off the curb
	var along := out.orthogonal()
	var g := {"at": p - out * gap, "along": along, "half": t.reach(Vector3(along.x, 0, along.y), b) + 0.3, "by": Vector2.ZERO}
	t.bend = [g, by.limit_length(1.4)]
	Pedestrian.groups.append(g)

# ---------------------------------------------------------------- back in their places

func _rest(delta: float) -> void:
	for t in lying:
		t.rest += delta
		t.touched += delta
		if t.bend != null:  # little by little, or whoever is there would jump
			t.bend[0].by = (t.bend[0].by as Vector2).move_toward(t.bend[1], delta * 0.9)
	if lying.is_empty():
		return
	_look = (_look + 1) % lying.size()  # one a tick
	var t := lying[_look]
	if t.back.is_valid():
		if t.rest > 1.0 and t.back.call():
			if not _car_on(t):
				hop(t)
			return
	if t.kept or t.rest < (RESTS if lying.size() < MANY else 5.0):
		return
	if unseen(t.at) and unseen(t.home.origin) and not _car_on(t):
		put_back(t)

## Whether nobody would see something come or go at p.
func unseen(p: Vector3) -> bool:
	if player == null or not is_instance_valid(player):
		return true
	var d := player.global_position.distance_to(p)
	if d > GONE:
		return true
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	return d > FAR and cam != null and not cam.is_position_in_frustum(p + Vector3(0, 0.5, 0))

## Whether a car stands where the thing goes.
func _car_on(t: Thing) -> bool:
	return cars.any(func(c): return is_instance_valid(c) and c.global_position.distance_to(t.home.origin) < 3.2)

## Somebody stands it up again: it goes back to its place in front of everybody's eyes.
func hop(t: Thing) -> void:
	_solid(t, false)
	_straight(t)
	lying.erase(t)
	_unfile(t)
	t.state = HOPS
	t.rest = 0.0
	t.set_meta("from", t.pose())
	moving.append(t)

func _hop(t: Thing, delta: float) -> void:
	t.rest += delta
	var k := smoothstep(0.0, 1.0, t.rest / HOP)
	if t.rest >= HOP:
		put_back(t)
		return
	var from: Transform3D = t.get_meta("from")
	var x := Transform3D(Basis(from.basis.orthonormalized().get_rotation_quaternion().slerp(t.home.basis.orthonormalized().get_rotation_quaternion(), k)).scaled_local(t.home.basis.get_scale()), Vector3.ZERO)
	x.origin = (from * t.mid).lerp(t.home * t.mid, k) - x.basis * t.mid + Vector3(0, sin(k * PI) * 0.15, 0)
	t.will = x

func _process(_delta: float) -> void:
	if moving.is_empty():
		return
	var f := clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
	for t in moving:
		if t.was == t.will:
			t.show.call(t.will)
			continue
		var b := Basis(t.was.basis.orthonormalized().get_rotation_quaternion().slerp(t.will.basis.orthonormalized().get_rotation_quaternion(), f)).scaled_local(t.home.basis.get_scale())
		t.show.call(Transform3D(b, (t.was * t.mid).lerp(t.will * t.mid, f) - b * t.mid))

func _sound(t: Thing, what: String, db: float, pitch := 1.0) -> void:
	var ms := Time.get_ticks_msec()
	if ms - _sounds.get(what, -1000) < 60:  # a heap of bags is one noise
		return
	_sounds[what] = ms
	CrashFx.play(self, what, db, pitch * randf_range(0.88, 1.12) * clampf(1.25 - KINDS[t.kind][0] / 300.0, 0.75, 1.25), t.at)
