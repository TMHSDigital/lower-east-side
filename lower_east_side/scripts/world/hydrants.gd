extends Node3D
## Open hydrants. When a day is hot (weather.gd), Curtis Boone opens the one nearer to the player
## of his two; anybody with a wrench can open any other, but there is pressure for only one at a
## time. Without a spray cap the city shuts it after a while; with one it is legal, and runs
## until evening. Rain puts an end to it as well.
##
## The water itself, what it does to cars and where it wets is world/spray.gd.

const Spray := preload("res://scripts/world/spray.gd")
const Tap := preload("res://scripts/hydrant.gd")
const Neighbor := preload("res://scripts/neighbor.gd")
const Regulars := preload("res://scripts/world/regulars.gd")
const Catalog := preload("res://scripts/catalog/regulars.gd")
const Talk := preload("res://scripts/catalog/street_talk.gd")
const Knocks := preload("res://scripts/world/knocks.gd")
const Dressing := preload("res://scripts/world/dressing.gd")
const DayNight := preload("res://scripts/day_night.gd")
const Pedestrian := preload("res://scripts/pedestrian.gd")
const Cars := preload("res://scripts/cars.gd")
const Look := preload("res://scripts/look.gd")

const OPENS := 11.0  # o'clock on a hot day
const CLOSES := 21.0
const CITY := 130.0  # seconds of play until the city shuts one without a cap
const HEAT := 6.0  # for opening one, and that only without a cap
const HEAT_AGAIN := 240.0  # seconds of play until opening the same one costs that again
const HOT := 0.5
const TICK := 0.2
const FIND := 5.0  # meters to a hydrant that can be used
const DRIES := 75.0  # seconds until someone soaked is dry
const PUSH := 3.2  # m/s the hard water pushes
const FROM_CURB := 0.55
const KEEP := 6.5  # meters round one of his that no car parks

var player: Node3D
var street: Node  # world/regulars.gd
var water: Node3D  # world/spray.gd
var tap: Interactable
var spots: Array = []  # his: {"id", "p", "out", "name", "group"}
var at := {}  # the one that runs: {"p", "out", "name", "mine"}
var wet := 0.0  # how wet the player is
var hot := false
var _left := 0.0
var _tick := 0.0
var _done := -1  # the day he has opened one already
var _heated := {}  # hydrant -> when the player last paid heat for it
var _overlay: StandardMaterial3D
var _wetted: Node
var _drip: GPUParticles3D

func setup(who: Node3D, the_street: Node, street_names: Callable) -> void:
	player = who
	street = the_street
	add_to_group("hydrants")
	water = Spray.new()
	add_child(water)
	tap = Tap.new()
	tap.house = self
	add_child(tap)
	tap.position = Vector3(0, -50, 0)
	for g in street.groups:
		if not g.def.has("hydrant"):
			continue
		var p: Vector2 = Regulars.spot(g, g.def.hydrant, g.walk - FROM_CURB)
		var out3: Vector3 = (g.basis as Basis).z
		var s := {"id": g.id, "p": p, "out": Vector2(out3.x, out3.z).normalized(), "name": street_names.call(p), "group": g}
		spots.append(s)
		var mi := MeshInstance3D.new()
		mi.mesh = Dressing._prop("hydrant")
		mi.transform = _stand(s)
		mi.visibility_range_end = 110.0
		add_child(mi)
		if Knocks.now:
			Knocks.now.add_node("hydrant", mi, null, self)
	print("HYDRANTS his=%d" % spots.size())

func _stand(s: Dictionary) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, atan2(s.out.x, s.out.y)), Vector3(s.p.x, 0.0, s.p.y))

func keep_off() -> Array:
	return spots.map(func(s): return Vector3(s.p.x, s.p.y, KEEP))

# ---------------------------------------------------------------- open and shut

static func day_of(elapsed: float) -> int:
	return floori(elapsed / DayNight.CYCLE)

func running() -> bool:
	return not at.is_empty()

func is_at(p: Vector2) -> bool:
	return running() and (at.p as Vector2).distance_to(p) < 0.5

func open(s: Dictionary, mine: bool, cap := false) -> void:
	at = {"p": s.p, "out": s.out, "name": s.get("name", ""), "mine": mine}
	_left = CITY
	if Knocks.now and Knocks.now.gone_from(s.p):  # a car had it: the city has put it back
		Knocks.now.put_back(Knocks.now.gone_from(s.p))
	water.open(_stand(s), cap)
	_gather(s)
	if mine:
		if GameState.elapsed - float(_heated.get(s.p, -INF)) >= HEAT_AGAIN:
			_heated[s.p] = GameState.elapsed
			GameState.add_heat(HEAT)
		_thank(&"hydrant")
		GameState.toast.emit("The hydrant's open. The city shuts it in a while, unless it gets a spray cap.")

## The cap goes on: from now on it is legal.
func fit_cap() -> void:
	GameState.spray_cap = false
	water.open(water.global_transform, true)
	_thank(&"spray_cap")
	GameState.toast.emit("Spray cap on. That makes it legal, and it runs until evening.")

func shut(why := "") -> void:
	if not running():
		return
	var near: bool = player != null and _xz(player).distance_to(at.p) < 60.0
	at = {}
	water.shut()
	_gather({})
	if near and why != "":
		GameState.toast.emit(why)

func capped() -> bool:
	return running() and water.capped

## The block likes it, once a day each. Saved with the run, or it would pay again after each load (#133).
func _thank(what: StringName) -> void:
	var day := day_of(GameState.elapsed)
	if GameState.thanked.get("day", -1) != day:
		GameState.thanked = {"day": day, "for": []}
	if not GameState.thanked["for"].has(String(what)):
		GameState.thanked["for"].append(String(what))
		GameState.add_rep_for(what)

## Who comes to stand by it: only his own hydrants have people.
func _gather(s: Dictionary) -> void:
	for mine in spots:
		mine.group.on = not s.is_empty() and (mine.p as Vector2).distance_to(s.p) < 0.5

static func _xz(n: Node3D) -> Vector2:
	return Vector2(n.global_position.x, n.global_position.z)

# ---------------------------------------------------------------- the day

func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player) or GameState.on_title:
		return
	_wet_step(delta)
	if running() and not water.capped:
		_left -= delta
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = TICK
	day_step(Catalog.clock(GameState.elapsed), _heat(), Pedestrian.rain_in(get_tree()))
	_wash()
	_reach()
	street.tags_now = tags()

func _heat() -> float:
	var w := get_tree().get_first_node_in_group("weather")
	return w.heat if w else 0.0

func day_step(hour: float, heat: float, rain: float) -> void:
	hot = heat > HOT
	if running():
		if rain > 0.3:
			if not at.mine:
				_done = -1  # and out again after it
			shut("Rain. The hydrant's shut, nobody needs it now.")
		elif hour >= CLOSES or hour < OPENS - 2.0:
			shut("Evening. Somebody shut the hydrant.")
		elif _left <= 0.0:
			shut("The city came by and shut the hydrant.")
		return
	var day := day_of(GameState.elapsed)
	if hot and rain < 0.05 and hour >= OPENS and hour < CLOSES - 1.0 and _done != day and not spots.is_empty():
		_done = day
		var near: Dictionary = spots[0]
		for s in spots:
			if _xz(player).distance_to(s.p) < _xz(player).distance_to(near.p):
				near = s
		open(near, false)
		GameState.toast.emit("Ninety-six in the shade. Curtis Boone has a hydrant open on %s." % near.name)

## What the people on the stoops can talk about because of it, for world/regulars.gd.
func tags() -> Array:
	var out := []
	if wet > 0.35:
		out.append("wet")
	if hot:
		out.append("heat")
	return out

func near_water(p: Vector2) -> bool:
	return running() and p.distance_to(at.p) < 70.0

# ---------------------------------------------------------------- the player and it

## The thing to press E at goes to whichever hydrant the player stands by.
func _reach() -> void:
	var me := _xz(player)
	var best := {}
	var near := FIND
	for s in spots:
		if me.distance_to(s.p) < near:
			near = me.distance_to(s.p)
			best = s
	var d = Dressing.now
	if d != null and is_instance_valid(d):
		for s in d.hydrants_near(me):
			if me.distance_to(s.p) < near:
				near = me.distance_to(s.p)
				best = s
	if not best.is_empty() and Knocks.now and Knocks.now.gone_from(best.p):
		best = {}  # it lies in the street somewhere
	tap.spot = best
	var to := Vector3(0, -50, 0) if best.is_empty() else Vector3(best.p.x, 0, best.p.y)
	if tap.position != to:
		tap.position = to

func _wet_step(delta: float) -> void:
	var on_foot: bool = player.get("vehicle") == null
	var r := Spray.reach(_xz(player)) if on_foot and player.global_position.y < 1.5 else 0.0
	if r > 0.0:
		if wet < 0.35:
			street.happened("wet")
		wet = minf(1.0, wet + delta * (1.6 if water.capped else 4.0))
		if not water.capped and player.has_method("shove"):
			var o: Vector2 = Spray.now.out
			player.shove(Vector3(o.x, 0, o.y) * PUSH)
	elif wet > 0.0:
		wet = maxf(0.0, wet - delta / DRIES)
	_show_wet(r > 0.0)

## Wet clothes are darker and shine, and drip for a while.
func _show_wet(in_it: bool) -> void:
	var model = player.get("_model")
	if wet <= 0.0 and _wetted == null:
		return
	if _overlay == null:
		_overlay = StandardMaterial3D.new()
		_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_overlay.roughness = 0.16
		_overlay.metallic_specular = 0.7
		_drip = _drips()
		add_child(_drip)
	_overlay.albedo_color = Color(0.015, 0.018, 0.022, 0.55 * smoothstep(0.0, 0.5, wet))
	_drip.emitting = wet > 0.45 or in_it
	_drip.global_position = player.global_position + Vector3(0, 0.95, 0)
	var on = model if wet > 0.0 else null
	if on != _wetted or not is_instance_valid(_wetted):
		if _wetted != null and is_instance_valid(_wetted):
			_coat(_wetted, null)
		if on != null:
			_coat(on, _overlay)
		_wetted = on

static func _coat(model: Node, m: Material) -> void:
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		if mi.skin != null:  # the clothes and the skin, not the shadow under the feet
			mi.material_overlay = m

static func _drips() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 26
	p.lifetime = 0.5
	p.local_coords = false
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.24, 0.45, 0.2)
	pm.direction = Vector3.DOWN
	pm.spread = 12.0
	pm.initial_velocity_min = 0.2
	pm.initial_velocity_max = 0.7
	pm.gravity = Vector3(0, -9.8, 0)
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.008, 0.05)
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/drops.gdshader")
	m.set_shader_parameter("opacity", 0.75)
	q.material = m
	p.draw_pass_1 = q
	return p

## Cars that go through come out clean.
func _wash() -> void:
	if not running():
		return
	for kind in ["traffic", "drivable"]:
		for c in get_tree().get_nodes_in_group(kind):
			if c is Node3D and Spray.washes(_xz(c)):
				Cars.wash(c)

# ---------------------------------------------------------------- Curtis Boone

## What he has for the player now: "wrench", "cap" or "".
func gift() -> String:
	if not GameState.wrench:
		return "wrench"
	return "cap" if not GameState.spray_cap and not capped() else ""

## Talking to him gets you a wrench the first time, and a spray cap when you have none.
func greet(r: Node3D) -> void:
	var lines: Array = Talk.OWN[r.who]
	var gives := gift()
	if gives == "wrench":
		GameState.wrench = true
		lines = Talk.WATER.wrench
		GameState.toast.emit("You have a wrench. On a hot day it opens any hydrant.")
	elif gives == "cap":
		GameState.spray_cap = true
		lines = Talk.WATER.cap
		GameState.toast.emit("You have a spray cap. Fit it on an open hydrant and it's legal.")
	elif GameState.spray_cap and not capped():
		lines = Talk.WATER.fit
	street.tell(r, lines)
