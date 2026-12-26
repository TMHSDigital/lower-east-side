extends Node3D
## The people who are always there: groups of two to four on stoops and crates
## (catalog/regulars.gd), who talk to each other and to whoever comes by
## (catalog/street_talk.gd). Which of them are out goes by the hour.
##
## The steps and crates stand from the start, where nothing the game places is near. The people
## are only there while the player is about: their files are read on other threads as the
## player comes up the street, one is put together a frame, and out of sight they hold still.
##
## Nobody talks during a fight or to a car going past, one speaks at a time, and a line that was
## heard isn't heard again for AGAIN seconds.

const Catalog := preload("res://scripts/catalog/regulars.gd")
const Talk := preload("res://scripts/catalog/street_talk.gd")
const Regular := preload("res://scripts/regular.gd")
const Stoop := preload("res://scripts/world/stoop.gd")
const Crowd := preload("res://scripts/crowd.gd")
const Pedestrian := preload("res://scripts/pedestrian.gd")
const Spray := preload("res://scripts/world/spray.gd")
const Neighbor := preload("res://scripts/neighbor.gd")
const CoffeeBox := preload("res://scripts/coffee_box.gd")
const DayNight := preload("res://scripts/day_night.gd")

const COME := 75.0  # meters: this near, a group is put on the street
const GO := 105.0  # and this far, taken off it
const SEES := 60.0  # as far as they move
const COMPANY := 6.0  # as near as the player is with them
const HEARS := 13.0  # as far as they can be heard
const LOOK := 0.25  # seconds between two looks at who is where
const PAUSE := [14.0, 25.0]  # seconds between one remark and the next
const HELLO := [1.2, 3.0]  # after the player walks up
const AGAIN := 480.0  # seconds until a line may be heard again
const FRESH := {"crashed": 25.0, "lost_them": 40.0, "busted": 120.0, "downed": 120.0, "bought": 240.0, "tagged": 90.0, "worked": 90.0,
	"pushed": 150.0, "clothes": 240.0, "back": 45.0, "cold": 420.0, "wet": 60.0}
const ABOUT_IT := 0.65  # how often they talk about what is going on, if anything is
const TIP := 90.0  # seconds the minimap shows the patrol car after a coffee
const SIP := 150.0  # seconds a coffee lasts

var player: Node3D
var cops: Node
var turf: Node
var groups: Array = []
var rng := RandomNumberGenerator.new()
var speaker: Node3D  # who is talking now
var said := {}  # line -> when, in seconds of this visit
var tags_now: Array = []  # what else is going on, from elsewhere (world/hydrants.gd)
var _bubble: Label3D
var _bubble_t := 0.0
var _now := 0.0  # seconds, whatever GameState.elapsed does
var _when := {}  # what happened -> when
var _look := 0.0
var _speak_in := 3.0
var _by: Dictionary = {}  # the group the player is with
var _queue: Array = []  # what is still to be said of a talk: [who, line]
var _gone := {}  # who was killed -> the day of play until which they are missed
var _asked := {}  # files asked for
var _kept: Array = []
var _seats: Array = []  # crates and chairs: [kind, it, its shape, group, who sits there]
var _was := {}
var _streets: Array = []  # [{name, p, dir}] ends of the streets
var _sip := 0.0

func _ready() -> void:
	add_to_group("regulars_street")
	rng.randomize()
	_bubble = make_bubble()
	_bubble.add_to_group("bubble")
	add_child(_bubble)
	GameState.busted.connect(func(_l): happened("busted"))
	GameState.player_downed.connect(func(_o): happened("downed"))
	GameState.business_added.connect(func(_id): happened("bought"))

static func make_bubble() -> Label3D:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.fixed_size = true
	l.pixel_size = 0.00096
	l.font = Art.font(true)
	l.font_size = 38
	l.outline_size = 14
	l.outline_modulate = Color(0.03, 0.03, 0.04, 0.92)
	l.modulate = Color(1.0, 0.97, 0.88)
	l.width = 620.0
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	l.no_depth_test = true
	l.render_priority = 6  # over the titles (interactable.gd)
	l.outline_render_priority = 5
	l.visible = false
	return l

# ---------------------------------------------------------------- where they are

## Puts up the steps and crates of every group whose wall is really there.
func setup(builder, places, who: Node3D, the_cops: Node, the_turf: Node, placed: Dictionary) -> void:
	player = who
	cops = the_cops
	turf = the_turf
	_streets = builder.sign_spots
	for def in Catalog.GROUPS + Catalog.WATERS:
		var g := frame(def)
		if fits(g, builder, places) and _apart(g, get_parent()):
			_build(g, places)
			groups.append(g)
	Pedestrian.groups = groups.filter(func(g): return not g.def.has("hydrant")).map(func(g): return bend(g))
	for id in SPOTS:
		if placed.get(id) is Node3D:
			var n: Node3D = placed[id]
			Pedestrian.groups.append_array(past(n.global_transform, SPOTS[id], -builder.ground.to_curb(Vector2(n.global_position.x, n.global_position.z))))
	var bodega = placed.get("bodega")
	if bodega is Node3D:
		var box := CoffeeBox.new()
		bodega.get_parent().add_child(box)
		box.global_transform = Transform3D((bodega as Node3D).global_basis, (bodega as Node3D).to_global(Vector3(-2.35, 0, -0.2)))
	print("REGULARS groups=%d of %d" % [groups.size(), Catalog.GROUPS.size() + Catalog.WATERS.size()])

## A group with its own axes: x along the wall, z out to the street.
static func frame(def: Dictionary) -> Dictionary:
	var n: Vector2 = def.n.normalized()
	var turn := atan2(n.x, n.y)
	var front: float = Stoop.DEEP if def.seat == "stoop" else 0.85
	return {"def": def, "id": def.id, "origin": Vector3(def.at.x, 0.0, def.at.y), "basis": Basis(Vector3.UP, turn), "turn": turn,
		"walk": def.walk, "front": front, "reach": [25.0, 25.0], "people": {}, "node": null, "hit": -INF, "left": 0.0, "on": not def.has("hydrant")}

static func spot(g: Dictionary, x: float, z: float) -> Vector2:
	var p: Vector3 = g.origin + (g.basis as Basis) * Vector3(x, 0, z)
	return Vector2(p.x, p.z)

## Whether there is a wall behind it and a free sidewalk in front, as measured.
static func fits(g: Dictionary, builder, places) -> bool:
	for x in [-1.3, 0.0, 1.3]:
		if not builder.in_building(spot(g, x, -0.9)):
			return false
		for z in [0.7, g.front + 0.3, g.walk - 0.6]:
			if builder.in_building(spot(g, x, z)) or not places.walkable(spot(g, x, z)):
				return false
	return absf(-builder.ground.to_curb(spot(g, 0.0, 0.0)) - g.walk) < 0.8

## Nothing to use within reach: no door, job or shop is blocked, and no two prompts fight.
static func _apart(g: Dictionary, city: Node) -> bool:
	var c := spot(g, 0.0, 1.0)
	for n in city.get_children() if city else []:
		if n is Interactable and Vector2(n.global_position.x, n.global_position.z).distance_to(c) < 4.5:
			return false
	return true

func _build(g: Dictionary, places) -> void:
	var node := Node3D.new()
	node.name = "Group_" + g.id
	node.transform = Transform3D(g.basis, g.origin)
	add_child(node)
	g.node = node
	var def: Dictionary = g.def
	if def.seat == "stoop":
		node.add_child(Stoop.steps(def.stone, def.door))
	var colors := [Color(0.5, 0.09, 0.07), Color(0.08, 0.2, 0.42), Color(0.1, 0.33, 0.18), Color(0.55, 0.36, 0.06)]
	for i in def.people.size():
		var p: Dictionary = def.people[i]
		if p.seat in ["crate", "chair"]:
			var s := Stoop.crate(colors[(i + def.id.length()) % 4]) if p.seat == "crate" else Stoop.chair()
			var b := Basis(Vector3.UP, deg_to_rad(p.get("turn", 0.0)))
			s.transform = Transform3D(b, Vector3(p.x, 0, p.z) + b * Vector3(0, 0, -0.12))
			node.add_child(s)
			var solid := Stoop.seat_box(node, Vector3(p.x, 0, p.z))
			_seats.append([p.seat, s, solid.get_child(0), g, p.who])
	if def.get("skully", false):
		var board := Stoop.skully()
		board.position = Vector3(1.2, 0.0, g.walk - 1.12)  # clear of the lamp
		node.add_child(board)
	if def.get("radio", false):
		var radio := Stoop.radio()
		radio.position = Vector3(0.62, Stoop.RISE * 2.0, Stoop.front_of(2) - 0.12)
		node.add_child(radio)
		g.radio = _music(radio)
	# How far down the sidewalk they could run, each way.
	for i in 2:
		var x := 1.0
		while x < 26.0 and places.walkable(spot(g, x * (1.0 if i == 1 else -1.0), g.walk - Regular.LANE)):
			x += 1.0
		g.reach[i] = x - 1.0

## What a car does to the crates and chairs: whoever sits there has run by then, and picks it up
## when they come back.
func loosen(knocks: Node3D) -> void:
	for s in _seats:
		var t = knocks.add_node(s[0], s[1], s[2], self)
		t.back = _back_at.bind(s[3], s[4])

static func _back_at(g: Dictionary, who: String) -> bool:
	var r = g.people.get(who)
	if not is_instance_valid(r):
		return false
	return r.in_place() or r.state == Regular.BACK and r._at.distance_to(r._home) < 2.0

static func _music(radio: Node3D) -> AudioStreamPlayer3D:
	var path := Art.SFX + "stoop_radio.wav"
	if not ResourceLoader.exists(path) or DisplayServer.get_name() == "headless":
		return null
	var p := AudioStreamPlayer3D.new()
	p.stream = load(path)
	p.unit_size = 3.0
	p.max_distance = 38.0
	p.volume_db = -7.0
	p.attenuation_filter_cutoff_hz = 3800.0
	radio.add_child(p)
	return p

## What a walker needs to know to go round them.
static func bend(g: Dictionary) -> Dictionary:
	var line: float = g.walk - Pedestrian.CURB  # the walkers' line, from the wall
	var by := clampf(g.front + 0.5 - line, 0.0, 1.0)
	var out: Vector3 = (g.basis as Basis).z * by
	var x: Vector3 = (g.basis as Basis).x
	return {"at": spot(g, 0.0, line), "along": Vector2(x.x, x.z), "half": 2.2, "by": Vector2(out.x, out.z)}

## The spots where somebody stands or things lie on the sidewalk: [the middle along the wall,
## half as wide as it is with a shoulder to spare, how far out a walker is clear of it], in meters.
const SPOTS := {"fence": [0.9, 0.7, 0.95], "dice": [0.0, 1.9, 1.2], "courier": [0.5, 1.2, 0.75], "dot": [0.0, 0.7, 0.45], "cards": [0.0, 1.5, 0.65]}

## The same for one of those, `at` where it is and `curb` meters from the curb: nothing if the
## walkers' line is clear of it. In two steps, so that a long way round isn't a sharp one.
static func past(at: Transform3D, spot_is: Array, curb: float) -> Array:
	var line := curb - Pedestrian.CURB
	var by: float = (spot_is[2] - line) * 0.5
	if by <= 0.0:
		return []
	var p := at * Vector3(spot_is[0], 0, line)
	var x := at.basis.x
	var out := at.basis.z * by
	var one := {"at": Vector2(p.x, p.z), "along": Vector2(x.x, x.z), "half": spot_is[1], "by": Vector2(out.x, out.z)}
	var two := one.duplicate()
	two.half += 2.0
	return [one, two]

## What must keep off: no trash, no fence and no parked car in front of them.
func keep_off() -> Array:
	var out := []
	for g in groups:
		for x in [-2.0, 0.0, 2.0]:
			var p := spot(g, x, 1.2)
			out.append(Vector3(p.x, p.y, 3.4))
	return out

# ---------------------------------------------------------------- who is out

func _process(delta: float) -> void:
	_now += delta
	_talk(delta)
	if _sip > 0.0:
		_sip -= delta
		if _sip <= 0.0:
			var a := someone(Catalog.ADELE)
			if a:
				a.hold_cup(false)
	_look -= delta
	if _look > 0.0:
		return
	_look = LOOK
	_notice()
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var from := cam.global_position
	var hour := Catalog.clock(GameState.elapsed)
	var made := false
	for g in groups:
		var d := Vector2(from.x - g.origin.x, from.z - g.origin.z).length()
		if d > GO:
			for w in g.people.keys():
				_send_off(g, w)
			_play_radio(g, false)
			g.met = false
			continue
		var seen := cam.is_position_in_frustum(g.origin + Vector3(0, 1, 0)) and d < 60.0
		for p in g.def.people:
			var there: bool = g.people.has(p.who) and is_instance_valid(g.people[p.who])
			var out: bool = ((g.on and Catalog.out_at(p, hour)) or g.has("all")) and float(_gone.get(p.who, -1.0)) < GameState.elapsed
			if there and not out and not seen and d > 14.0 and g.people[p.who].state == Regular.IN_PLACE:
				_send_off(g, p.who)
			elif not there and out and d < COME and not made and (not seen or not g.get("met", false)):
				if _ready_for(p.who):
					_put_out(g, p)
					made = true
		if g.def.people.all(func(p): return g.people.has(p.who) or not Catalog.out_at(p, hour)):
			g.met = true
		if d > COME:
			g.met = false
		var anyone := false
		for w in g.people.keys():
			var r = g.people[w]
			if not is_instance_valid(r):
				g.people.erase(w)
				continue
			anyone = anyone or r.in_place()
			r.set_near(d < 9.0 or (d < SEES and cam.is_position_in_frustum(r.global_position + Vector3(0, 1, 0))))
		_play_radio(g, anyone and d < 45.0)
		if d < 22.0:
			_glances(g)

func _play_radio(g: Dictionary, on: bool) -> void:
	var p = g.get("radio")
	if p and p.playing != on:
		if on:
			p.play()
		else:
			p.stop()

## Asks for someone's files; true once all are read.
func _ready_for(who: String) -> bool:
	var files := [Crowd.DIR + who + ".glb", Regular.MOVES % ("f" if who.contains("Female") else "m")]
	for part in ["body", "head", "opacity", "tools"]:
		for n in ["", "_n"]:
			files.append(Crowd.DIR + "tex/%s_%s%s.webp" % [who, part, n])
	var all := true
	for f in files:
		if not _asked.has(f):
			_asked[f] = ResourceLoader.exists(f)
			if _asked[f]:
				ResourceLoader.load_threaded_request(f)
				all = false
		elif _asked[f] is bool and _asked[f]:
			if ResourceLoader.load_threaded_get_status(f) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				all = false
			else:
				_asked[f] = ResourceLoader.load_threaded_get(f)  # kept from now on
	return all

func _put_out(g: Dictionary, p: Dictionary) -> Node3D:
	var r := Regular.new()
	r.setup(g, p, Catalog.TALL.get(p.who, 1.7))
	r.player = player
	add_child(r)
	g.people[p.who] = r
	if p.has("holds"):
		r.hold_cup(true)
	r.health.downed.connect(func(_k, source): _hurt(g, p.who, source, true))
	r.health.hurt.connect(func(_a, _k, source): _hurt(g, p.who, source, false))
	if p.who in [Catalog.ADELE, Catalog.CURTIS]:
		var ear := Neighbor.new()
		ear.street = self
		ear.who = r
		g.node.add_child(ear)
		ear.position = Vector3(0.2, 0, g.front + 0.45) if p.who == Catalog.ADELE else Vector3(p.x, 0, p.z)
		r.tree_exiting.connect(ear.queue_free)
	return r

func _send_off(g: Dictionary, who: String) -> void:
	var r = g.people.get(who)
	g.people.erase(who)
	if is_instance_valid(r):
		if speaker == r:
			_hush()
		r.queue_free()

## Puts out everybody of a group now, whatever the hour if `all` (pictures, tests).
func fill(id: String, all := false) -> Dictionary:
	for g in groups:
		if g.id != id:
			continue
		if all:
			g.all = true
		for p in g.def.people:
			if not g.people.has(p.who) and (all or Catalog.out_at(p, Catalog.clock(GameState.elapsed))):
				_put_out(g, p)
		return g
	return {}

func someone(who: String) -> Node3D:
	for g in groups:
		var r = g.people.get(who)
		if r != null and is_instance_valid(r):
			return r
	return null

## Whether somebody at `at` is with any of them: at a stoop or round a hydrant.
static func company(tree: SceneTree, at: Vector3) -> bool:
	return tree.get_nodes_in_group("regulars").any(func(r): return r.in_place() and r.global_position.distance_to(at) < COMPANY)

# ---------------------------------------------------------------- trouble

## Shots, or a fight right beside them.
func trouble(at: Vector3, dist: float) -> void:
	for g in groups:
		for r in g.people.values():
			if is_instance_valid(r) and r.global_position.distance_to(at) < dist:
				if r.in_place():
					g.left = _now
				r.scare(at)

## A car hit something at `hard` m/s.
func crash(at: Vector3, hard: float, driver) -> void:
	if hard < 4.0:
		return
	trouble(at, clampf(hard * 0.6, 3.5, 9.0))
	if driver != null and driver == player:
		happened("crashed")

func _hurt(g: Dictionary, who: String, source, down: bool) -> void:
	if source == player and player != null:
		g.hit = _now
	var r = g.people.get(who)
	if is_instance_valid(r):
		trouble(r.global_position, 8.0)
		if down and r.health.outcome() == &"killed":
			_gone[who] = GameState.elapsed + DayNight.CYCLE

func happened(what: String) -> void:
	_when[what] = _now

## Looks for what nobody tells them: that they are being chased no more, the paint, the clothes.
func _notice() -> void:
	if player == null:
		return
	var hot := GameState.heat_level() >= 2
	var now := {"hot": hot, "tags": GameState.tags.size(), "jobs": GameState.jobs_done.size() + GameState.deliveries,
		"wear": hash(GameState.look.get("wear", {})), "won": GameState.since_defense < 5.0}
	if not _was.is_empty():
		if _was.hot and not hot and now.hot == false and float(_when.get("busted", -INF)) < _now - 10.0 and float(_when.get("downed", -INF)) < _now - 10.0:
			happened("lost_them")
		if now.tags > _was.tags:
			happened("tagged")
		if now.jobs > _was.jobs:
			happened("worked")
		if now.wear != _was.wear:
			happened("clothes")
		if now.won and not _was.won:
			happened("pushed")
	_was = now

## What can be talked about here and now: keys of Talk.ABOUT, the pressing ones first.
func going_on(g: Dictionary) -> Array:
	var out := []
	if _now - float(g.hit) < FRESH.cold:
		return ["cold"]
	if g.left > 0.0 and _now - float(g.left) < 120.0 and _now - float(g.left) > 15.0:
		out.append("back")
	var car = player.get("vehicle") if player else null
	if GameState.heat_level() >= 2:
		out.append("wanted")
		if _cop_near():
			out.push_front("cops_near")
	for k in ["crashed", "lost_them", "busted", "downed", "pushed", "bought", "clothes", "tagged", "worked"]:
		if _now - float(_when.get(k, -INF)) < FRESH[k]:
			out.append(k)
	var inv = player.get("inventory") if player else null
	if inv != null and car == null:
		if inv.current == "bat":
			out.append("bat")
		elif inv.current == "handgun":
			out.append("gun")
	if car != null and is_instance_valid(car):
		if "health" in car and car.health < 65.0:
			out.append("dented")
	elif player is CharacterBody3D and Vector2(player.velocity.x, player.velocity.z).length() > 6.0:
		out.append("running")
	if GameState.cash > 1500:
		out.append("rich")
	if turf != null and turf.has_method("zone_at"):
		var o: String = turf.owner_of(turf.zone_at(Vector2(g.origin.x, g.origin.z)))
		if o == "player":
			out.append("held")
		elif o != "" and o != "neutral":
			out.append("rivals")
	if Pedestrian.rain_in(get_tree()) > 0.25:
		out.append("rain")
	out.append_array(tags_now)
	if Spray.now.get("at", Vector2.INF).distance_to(Vector2(g.origin.x, g.origin.z)) < 65.0:
		out.append("hydrant")
	var h := Catalog.clock(GameState.elapsed)
	if h < 9.5:
		out.append("morning")
	elif h >= 18.0 and h < 21.5:
		out.append("evening")
	elif h >= 23.0 or h < 5.0:
		out.append("night")
	return out

func _cop_near() -> bool:
	for c in get_tree().get_nodes_in_group("cops"):
		if c is Node3D and c.global_position.distance_to(player.global_position) < 45.0:
			return true
	return false

## Nobody makes remarks while blows are landing.
func _fighting() -> bool:
	for f in get_tree().get_nodes_in_group("fighters"):
		if f is Node3D and f.global_position.distance_to(player.global_position) < 14.0 and (f.get("hostile_to_player") == true or f.is_in_group("cops")):
			return true
	return false

# ---------------------------------------------------------------- talk

func _talk(delta: float) -> void:
	if _bubble_t > 0.0:
		_bubble_t -= delta
		if speaker == null or not is_instance_valid(speaker) or not speaker.in_place():
			_hush()
			_queue.clear()
		else:
			_bubble.global_position = speaker.global_position + Vector3(0, speaker._height * (0.79 if speaker.seated() else 1.0) + 0.26, 0)
			_bubble.modulate.a = clampf(_bubble_t * 3.0, 0.0, 1.0)
			_bubble.outline_modulate.a = _bubble.modulate.a * 0.92
			if _bubble_t <= 0.0:
				_hush()
		return
	if player == null or not is_instance_valid(player) or GameState.on_title:
		return
	var g := group_near()
	if g.is_empty():
		_by = {}
		_queue.clear()
		return
	if _by.get("id") != g.id:
		_by = g
		_speak_in = rng.randf_range(HELLO[0], HELLO[1])
	_speak_in -= delta
	if _speak_in > 0.0:
		return
	if _fighting():
		_speak_in = 2.0
		return
	if not _queue.is_empty():
		var next: Array = _queue.pop_front()
		var r = g.people.get(next[0])
		if is_instance_valid(r) and r.in_place():
			say(r, next[1])
			_speak_in = 0.35 if not _queue.is_empty() else rng.randf_range(PAUSE[0], PAUSE[1])
		else:
			_queue.clear()
		return
	remark(g)

## The group the player can hear.
func group_near() -> Dictionary:
	var best := {}
	var near := HEARS
	for g in groups:
		var d := Vector2(player.global_position.x - g.origin.x, player.global_position.z - g.origin.z).length()
		if d < near and g.people.values().any(func(r): return is_instance_valid(r) and r.in_place()):
			near = d
			best = g
	return best

func fresh(line) -> bool:
	return _now - float(said.get(Talk.text_of(line), -INF)) > AGAIN

## Picks what is said next, and by whom, and says it. False if there is nothing left to say.
func remark(g: Dictionary) -> bool:
	_speak_in = rng.randf_range(PAUSE[0], PAUSE[1])
	var here: Array = g.people.values().filter(func(r): return is_instance_valid(r) and r.in_place())
	if here.is_empty():
		return false
	var car = player.get("vehicle") if player else null
	if car != null and is_instance_valid(car) and "speed" in car and absf(car.speed) > 5.0:
		if absf(car.speed) > 13.0 and rng.randf() < 0.5:
			return _say_one(here, Talk.ABOUT.driving, g)
		_speak_in = 1.0
		return false
	var on := going_on(g)
	if on == ["cold"]:
		return _say_one(here, Talk.ABOUT.cold, g)
	# What is new comes first, then the rest of what is going on.
	if not on.is_empty() and rng.randf() < ABOUT_IT:
		var first: Array = on.slice(0, 3)
		first.shuffle()
		for k in first:
			if _say_one(here, Talk.ABOUT[k], g):
				return true
	var talks := Talk.BETWEEN.filter(func(t): return fresh(t[1]) and _all_here(t, here))
	if not talks.is_empty() and rng.randf() < 0.4:
		var t: Array = talks[rng.randi() % talks.size()]
		for i in range(2, t.size(), 2):
			_queue.append([t[i], t[i + 1]])
		say(_who(here, t[0]), t[1])
		_speak_in = 0.35
		return true
	here.shuffle()
	for r in here:
		if _say_one([r], Talk.OWN.get(r.who, []), g):
			return true
	for k in on:
		if _say_one(here, Talk.ABOUT[k], g):
			return true
	return false

func _all_here(t: Array, here: Array) -> bool:
	for i in range(0, t.size(), 2):
		if _who(here, t[i]) == null:
			return false
	return true

func _who(here: Array, who: String) -> Node3D:
	for r in here:
		if r.who == who:
			return r
	return null

func _say_one(here: Array, lines: Array, _g: Dictionary) -> bool:
	var left := lines.filter(fresh)
	if left.is_empty() or here.is_empty():
		return false
	say(here[rng.randi() % here.size()], left[rng.randi() % left.size()])
	return true

## Says one line, with the move that goes with it, while the others look.
func say(r: Node3D, line, fill := {}) -> void:
	if speaker != null:
		_hush()
	speaker = r
	said[Talk.text_of(line)] = _now
	var text := Talk.text_of(line, fill)
	var secs := 1.7 + text.length() * 0.058
	_bubble.text = text
	_bubble_t = secs
	_bubble.visible = true
	_bubble.modulate.a = 1.0
	if not r.cup.visible:
		r.act(&"talk2" if text.contains("!") or rng.randf() < 0.3 else &"talk", secs)
	r.look(player if player else null)
	for g in groups:
		if g.people.get(r.who) == r:
			for o in g.people.values():
				if is_instance_valid(o) and o != r and o.in_place():
					o.look(r, r._height * (0.72 if r.seated() else 0.93))
					o.set_meta("until", _now + secs * rng.randf_range(0.5, 1.2))

func _hush() -> void:
	_bubble.visible = false
	_bubble_t = 0.0
	if speaker != null and is_instance_valid(speaker):
		for g in groups:
			if g.people.get(speaker.who) == speaker and rng.randf() < 0.3:
				for o in g.people.values():
					if is_instance_valid(o) and o != speaker and o.in_place() and not o.acting() and not o.cup.visible and rng.randf() < 0.5:
						o.act(&"laugh" if o.seated() or rng.randf() < 0.5 else &"nod")
						break
	speaker = null

## Whom they look at while nobody speaks: the player walking up, one another, or nobody.
func _glances(g: Dictionary) -> void:
	var here: Array = g.people.values().filter(func(r): return is_instance_valid(r) and r.in_place())
	for r in here:
		if r == speaker or float(r.get_meta("until", 0.0)) > _now:
			continue
		r.set_meta("until", _now + rng.randf_range(2.0, 5.5))
		var d: float = r.global_position.distance_to(player.global_position) if player else INF
		var roll := rng.randf()
		if d < 10.0 and roll < (0.75 if d < 5.0 else 0.5):
			r.look(player.vehicle if player.get("vehicle") != null else player, 1.55 if player.get("vehicle") == null else 0.9)
		elif roll < 0.85 and here.size() > 1:
			var o = here[rng.randi() % here.size()]
			r.look(o if o != r else null, o._height * (0.72 if o.seated() else 0.93))
		else:
			r.look(null)
		if not r.acting() and r.spot.has("does"):
			if rng.randf() < 0.55:
				r.act(StringName(r.spot.does[rng.randi() % r.spot.does.size()]))
		elif not r.acting() and not r.spot.has("base") and rng.randf() < 0.12:
			r.act(&"drink" if r.cup.visible and r.spot.get("holds", "cup") == "cup" else ([&"shrug", &"think", &"yawn"] if r.seated() else [&"nod", &"shrug", &"no"])[rng.randi() % 3])

## Somebody answers the player with one of these.
func tell(r: Node3D, lines: Array) -> void:
	_queue.clear()
	say(r, _pick(lines))
	_speak_in = rng.randf_range(PAUSE[0], PAUSE[1])

# ---------------------------------------------------------------- the coffee

## The player says hello to Mrs. Baptiste, or hands her the coffee.
func greet(r: Node3D) -> void:
	_queue.clear()
	if GameState.coffee:
		GameState.coffee = false
		r.hold_cup(true)
		_sip = SIP
		GameState.tip_until = GameState.elapsed + TIP
		say(r, _pick(Talk.COFFEE.thanks), {"way": patrol_word()})
		GameState.toast.emit("Mrs. Baptiste talks. The minimap shows the police for %d s, however far off." % int(TIP))
	elif _sip > 0.0:
		GameState.tip_until = maxf(GameState.tip_until, GameState.elapsed + 20.0)
		say(r, _pick(Talk.COFFEE.again), {"way": patrol_word()})
	elif not _say_one([r], Talk.COFFEE.ask, {}):
		say(r, _pick(Talk.COFFEE.ask))
	_speak_in = rng.randf_range(PAUSE[0], PAUSE[1])

func _pick(lines: Array):
	var left := lines.filter(fresh)
	return (left if not left.is_empty() else lines)[rng.randi() % (left.size() if not left.is_empty() else lines.size())]

## Where the nearest patrol car is, the way somebody on a stoop would say it.
func patrol_word() -> String:
	var cars: Array = cops.patrol_cars() if cops != null else []
	if cars.is_empty() or player == null:
		return "No car out there I can see."
	var me := Vector2(player.global_position.x, player.global_position.z)
	var at := Vector2.INF
	for c in cars:
		var p := Vector2(c.global_position.x, c.global_position.z)
		if p.distance_to(me) < at.distance_to(me):
			at = p
	return word_for(at, me, street_at(_streets, at))

static func word_for(at: Vector2, me: Vector2, street: String) -> String:
	var d := at - me
	var on := "on " + street if street != "" else "out there"
	if d.length() < 45.0:
		return "The car's %s, right here. Don't turn round." % on
	var way := ("east" if d.x > 0.0 else "west") if absf(d.x) > absf(d.y) else ("downtown" if d.y > 0.0 else "uptown")
	var n := maxi(1, roundi(d.length() / 90.0))
	return "The car's %s, %s %s of here." % [on, "a block" if n == 1 else "%d blocks" % n, way]

## The street a point is on, from the ends of the streets.
static func street_at(ends: Array, p: Vector2) -> String:
	var best := ""
	var near := 9.0
	for e in ends:
		var back: Vector2 = -e.dir
		var along: float = (p - e.p).dot(back)
		var off := absf((p - e.p).dot(back.orthogonal()))
		if along > -10.0 and along < 260.0 and off + along * 0.02 < near:
			near = off + along * 0.02
			best = e.name
	return best
