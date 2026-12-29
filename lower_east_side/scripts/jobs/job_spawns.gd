extends RefCounted
## Puts a job's people and cars in the world: job_runner.gd's `spawner`, set up by
## main.gd. One call per spawn entry (catalog/jobs.gd `spawn`): the runner tags what
## comes back for the job and removes it when the job ends.
##   &"car"   one parked car (car_target.gd) at the place, along the street the way the
##            place faces, in the order's own colours so it stands out
##   &"crew"  `count` crew members (world/pushes.gd's make_member), hostile and coming
##            for the player: on the place, or `off` metres from it on ground they can
##            stand on, from the side of the nearest crew zone. A `name` puts the name
##            over the one member's head.

const CarTarget := preload("res://scripts/car_target.gd")
const Pushes := preload("res://scripts/world/pushes.gd")
const CrewCatalog := preload("res://scripts/catalog/crews.gd")
const World := preload("res://scripts/world/world.gd")
const Solid := preload("res://scripts/world/solid.gd")

const ORDER_MODEL := "pickup89"  # the special order is a truck:
const ORDER_PAINT := Color(0.95, 0.45, 0.08)  # orange...
const ORDER_STRIPE := Color(0.95, 0.94, 0.9)  # ...with white stripes
const APART := 1.0  # metres kept between the members put down, and between them and the player
const NAME_HEIGHT := 2.3  # metres: a named member's name floats over his head

var holder: Node  # where spawned things go (main.gd's City)
var player: Node3D
var placed: Dictionary = {}  # main.gd's placed things, for a place's facing
var turf: Node  # world/turf.gd: which crew, and where it comes from
## xz (Vector2) -> true where a crew member can be put down (main.gd's can_place_crew).
var can_stand := func(_p: Vector2) -> bool: return true

var _rng := RandomNumberGenerator.new()

func _init() -> void:
	_rng.seed = World.rng_for("job_spawns").seed

## The nodes for one spawn entry of `def` at `at`, already in the world.
func make(entry: Dictionary, at: Vector2, def: Dictionary) -> Array:
	match entry.what:
		&"car":
			return [_car(entry, at)]
		&"crew":
			return _crew(entry, at, def)
	return []

func _car(entry: Dictionary, at: Vector2) -> Node3D:
	var car := CarTarget.new()
	car.model = ORDER_MODEL
	holder.add_child(car)
	car.global_position = Vector3(at.x, 0.0, at.y)
	holder.get_tree().call_group("dressing", "clear_around", at)  # no other car is parked in its place
	var spot = placed.get(entry.place)
	if spot is Node3D:
		car.rotation.y = spot.rotation.y
	car.custom_paint(ORDER_PAINT, ORDER_STRIPE)
	if player is CharacterBody3D and player.is_inside_tree():
		Solid.let_out(player)  # it may have come where they stand
	return car

## The crew a job's people come from: the crew it is against, else the crew holding the
## zone there or next to it, else the first crew.
func crew_for(def: Dictionary, zone: String) -> String:
	if def.has("against"):
		return str(def.against)
	if turf != null and zone != "":
		if turf.crew_held(zone):
			return turf.owner_of(zone)
		var next: String = turf.crew_next_to(zone)
		if next != "":
			return next
	return str(CrewCatalog.ALL[0].id)

func _crew(entry: Dictionary, at: Vector2, def: Dictionary) -> Array:
	var zone: String = turf.zone_at(at) if turf != null else ""
	var crew := crew_for(def, zone)
	var from := at
	var off := float(entry.get("off", 0.0))
	if off > 0.0:
		from = _approach(at, off, crew)
	var out := []
	var n := int(entry.count)
	var taken: Array[Vector2] = []
	for k in n:
		var g: Node3D = Pushes.make_member(crew, zone, _rng, player)
		var p := from if k == 0 else from + Vector2.RIGHT.rotated(TAU * k / maxf(n, 2)) * 1.6
		p = _free_spot(p, taken)
		taken.append(p)
		g.position = Vector3(p.x, 0.1, p.y)
		g.home = Vector3(at.x, 0.0, at.y)  # left idle, he walks to the job's spot
		holder.add_child(g)
		g.hostile_to_player = true
		if entry.has("name"):
			_name_tag(g, str(entry.name), crew)
		if off > 0.0:
			g.join_fight()  # sent to fight: he comes at once
		out.append(g)
	return out

## The free spot nearest p: where can_stand allows it, APART from the player and from the
## spots `taken`. Searched in rings out to 8 m; p itself if there is none.
func _free_spot(p: Vector2, taken: Array[Vector2]) -> Vector2:
	var keep_off := taken.duplicate()
	if player != null and player.is_inside_tree():
		keep_off.append(Vector2(player.global_position.x, player.global_position.z))
	for ring in 9:
		var around := 1 if ring == 0 else maxi(8, ring * 6)
		for k in around:
			var q := p + Vector2.RIGHT.rotated(TAU * k / around) * ring
			if keep_off.all(func(o): return o.distance_to(q) >= APART) and can_stand.call(q):
				return q
	return p

## Ground `dist` metres from `at` that a person can stand on, on the side the crew's
## nearest zone lies; trying round the circle from there; `at` itself if none.
func _approach(at: Vector2, dist: float, crew: String) -> Vector2:
	var toward := Vector2.RIGHT
	if turf != null and turf.zones != null:
		var best := INF
		for z in turf.zones.zones:
			if turf.owner_of(z.id) == crew and z.center.distance_to(at) < best:
				best = z.center.distance_to(at)
				toward = (z.center - at).normalized() if z.center != at else Vector2.RIGHT
	for r in [dist, dist * 0.75, dist * 0.5]:
		for k in 16:
			var turn := floorf((k + 1) * 0.5) * (1.0 if k % 2 == 1 else -1.0) * TAU / 16.0
			var p: Vector2 = at + toward.rotated(turn) * r
			if can_stand.call(p):
				return p
	return at

func _name_tag(g: Node3D, text: String, crew: String) -> void:
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 36
	l.pixel_size = 0.007
	l.outline_size = 8
	l.modulate = Color(CrewCatalog.by_id(crew).get("color", Color.WHITE)).lightened(0.4)
	l.position = Vector3(0, NAME_HEIGHT, 0)
	l.no_depth_test = true  # ui/titles.gd hides it behind buildings, as in interactable.gd
	l.render_priority = 4
	l.outline_render_priority = 3
	l.visibility_range_end = 45.0
	l.add_to_group("titles")
	g.add_child(l)
	g.set_meta("job_name", text)
