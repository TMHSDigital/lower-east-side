extends RefCounted
## Whoever stands at a spot and the things about them stop the player (scripts/world/solid.gd):
## from the front and the sides, without shutting anybody in or keeping them from the prompt.
## Walkers go round them, cars don't notice them, and a player caught inside one gets out.

const GROUP := "solid"
const Solid := preload("res://scripts/world/solid.gd")
const Regulars := preload("res://scripts/world/regulars.gd")
const Pedestrian := preload("res://scripts/pedestrian.gd")
const PlaceCatalog := preload("res://scripts/catalog/places.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const Thrown := preload("res://scripts/thrown.gd")
const StreetDice := preload("res://scripts/street_dice.gd")
const Taker := preload("res://scripts/taker.gd")
const Stoop := preload("res://scripts/world/stoop.gd")
const AT := Vector3(-200, 0, -300)  # as far out as the spots are: much further and the physics is less exact
const APART := 22.0
const CELL := 0.1
const ROUND := 34  # cells to each side of a spot

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var rep: int = gs.rep
	gs.rep = 100000
	var world := Node3D.new()
	t.root.add_child(world)
	_box(world, AT + Vector3(100, -0.5, 0), Vector3(400, 1, 60))
	var spots := {}
	for id in ["cards", "dice", "fence", "bodega", "laundromat", "pizzeria", "courier", "dot"]:
		var at := AT + Vector3(APART * spots.size(), 0, 0)
		var n := _make(id)
		world.add_child(n)
		n.global_position = at
		var gap: float = PlaceCatalog.by_id(id).gap
		_box(world, at + Vector3(0, 2, -gap - 0.5), Vector3(20, 4, 1))
		spots[id] = [n, gap]
	var p: CharacterBody3D = load("res://scripts/player.gd").new()
	t.root.add_child(p)
	p.global_position = AT + Vector3(0, 0.1, 6)
	for i in 4:
		await t.physics_frame
	_layers(t, p, spots)
	for id in spots:
		_room(t, p, id, spots[id][0])
	await _walk(t, world, p, spots)
	await _forward(t, p, spots.courier[0])
	await _caught(t, p, spots)
	await _kneel(t, p, spots.dice[0])
	await _shows_up(t, gs, p, spots.dot[0])
	await _others(t, world, p)
	_walkers(t)
	gs.rep = rep
	p.free()
	world.free()
	t._finished.append(GROUP)

static func _make(id: String) -> Node3D:
	match id:
		"cards":
			return load("res://scripts/card_table.gd").new()
		"dice":
			return StreetDice.new()
		"fence":
			return load("res://scripts/fence.gd").new()
		"courier":
			return load("res://scripts/courier.gd").new()
		"dot":
			var c = load("res://scripts/jobs/contact.gd").new()
			c.configure("dot")
			return c
	var b = load("res://scripts/business.gd").new()
	b.configure(id)
	return b

static func _box(parent: Node3D, at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	parent.add_child(body)
	body.global_position = at

static func _shapes(n: Node) -> Array:
	var body := n.get_node_or_null("Solid")
	return body.get_children() if body else []

static func _layers(t: SceneTree, p: CharacterBody3D, spots: Dictionary) -> void:
	t._check(p.collision_mask & Solid.LAYER != 0, "people and things at the spots stop the player")
	t._check((DrivableCar.SOLID | Thrown.HARD | p._arm.collision_mask | 1 | 2) & Solid.LAYER == 0, "but no car, nobody thrown, no camera, and no shot")
	var most := {"cards": 4, "dice": 2, "fence": 1, "bodega": 1, "laundromat": 0, "pizzeria": 1, "courier": 2, "dot": 1}
	for id in most:
		var there := _shapes(spots[id][0])
		t._check(there.size() == most[id] and there.all(func(s): return s.shape is BoxShape3D or s.shape is CapsuleShape3D), "%s has %d plain shapes (%d)" % [id, most[id], there.size()])

## All the room round a spot can be walked out of, and the prompt is within reach from the front
## and from both sides.
static func _room(t: SceneTree, p: CharacterBody3D, id: String, n: Node3D) -> void:
	var free := {}
	for x in range(-ROUND, ROUND + 1):
		for z in range(-ROUND, ROUND + 1):
			var at := n.global_position + Vector3(x, 0, z) * CELL
			if Solid._room(p, at, Solid.BODY, p.collision_mask):
				free[Vector2i(x, z)] = true
	var seen := {Vector2i(0, ROUND): true}
	var next: Array[Vector2i] = [Vector2i(0, ROUND)]
	while not next.is_empty():
		var c: Vector2i = next.pop_back()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if free.has(c + d) and not seen.has(c + d):
				seen[c + d] = true
				next.append(c + d)
	var wall: float = PlaceCatalog.by_id(id).gap
	var shut := free.keys().filter(func(c): return not seen.has(c) and c.y * CELL > -wall)
	t._check(free.has(Vector2i(0, ROUND)) and shut.is_empty(), "nobody gets stuck at %s (%s)" % [id, shut.slice(0, 5)])
	for way in [0.0, -45.0, 45.0, -80.0, 80.0]:
		var ok := seen.keys().any(func(c):
			var v := Vector2(c) * CELL
			return v.length() < 2.0 and v.length() > 0.2 and absf(rad_to_deg(atan2(v.x, v.y)) - way) < 12.0)
		t._check(ok, "the prompt at %s can be reached from %d degrees" % [id, way])

## Bodies like the player's, sent straight at everything that is solid from the front and the sides.
static func _walk(t: SceneTree, world: Node3D, p: CharacterBody3D, spots: Dictionary) -> void:
	var out := []  # [body, way, spot id, shape, where it began]
	for id in spots:
		for s: CollisionShape3D in _shapes(spots[id][0]):
			for way in [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(-1, 0, 0)]:
				var b := CharacterBody3D.new()
				b.collision_layer = 0
				b.collision_mask = p.collision_mask & ~1  # not the walls: only what this is about
				var cs := CollisionShape3D.new()
				cs.shape = p._shape.shape
				b.add_child(cs)
				world.add_child(b)
				var at: Vector3 = Vector3(s.global_position.x, 0.95, s.global_position.z) - way * 2.0
				var clear := true
				for o: CollisionShape3D in _shapes(spots[id][0]):  # one thing may stand before the other
					clear = clear and (o == s or Vector2(o.global_position.x - at.x, o.global_position.z - at.z).length() > 0.9)
				b.global_position = at
				if clear:
					out.append([b, way, id, s])
				else:
					b.free()
	var deepest := {}
	for i in 90:
		await t.physics_frame
		for o in out:
			var b: CharacterBody3D = o[0]
			b.velocity = o[1] * 4.0
			b.move_and_slide()
			var local: Vector3 = (o[3] as CollisionShape3D).global_transform.affine_inverse() * b.global_position
			var half: Vector3 = o[3].shape.size * 0.5 if o[3].shape is BoxShape3D else Vector3(0.2, 9, 0.2)
			if absf(local.x) < half.x + 0.1 and absf(local.z) < half.z + 0.1:
				deepest["%s %s" % [o[2], o[1]]] = [i, local]
	t._check(out.size() > 20 and deepest.is_empty(), "%d walks at them, and none goes through (%s)" % [out.size(), deepest])
	for o in out:
		o[0].free()

## The player on the keys, at Lenny.
static func _forward(t: SceneTree, p: CharacterBody3D, lenny: Node3D) -> void:
	p.global_position = lenny.global_position + Vector3(0, 0.1, 3.0)
	p.velocity = Vector3.ZERO
	p.face_yaw(0.0)
	Input.action_press("move_forward")
	for i in 90:
		await t.physics_frame
	Input.action_release("move_forward")
	var z := p.global_position.z - lenny.global_position.z
	t._check(z > 0.4 and z < 1.0, "walking at Lenny ends in front of him (%.2f m)" % z)
	for i in 20:
		await t.physics_frame

static func _caught(t: SceneTree, p: CharacterBody3D, spots: Dictionary) -> void:
	for id in spots:
		for s: CollisionShape3D in _shapes(spots[id][0]):
			var at := Vector3(s.global_position.x, 0.05, s.global_position.z)
			p.global_position = at
			p.velocity = Vector3.ZERO
			await Solid.let_out(p)
			await t.physics_frame
			var n: Node3D = spots[id][0]
			t._check(Solid._room(p, p.global_position, Solid.BODY - 0.02, p.collision_mask) and p.global_position.distance_to(at) < 1.6 \
					and p.global_position.z - n.global_position.z > -spots[id][1] and p.global_position.y < 0.3, "a save from inside %s puts the player beside it (%s)" % [id, n.to_local(p.global_position)])
	var dice: Node3D = spots.dice[0]
	p.global_position = dice.to_global(Vector3(0, 0.05, -0.2))
	await Solid.let_out(p)
	t._check(dice.to_local(p.global_position).z > 0.4, "and one from the steps by the dice in front of them (%s)" % dice.to_local(p.global_position))
	var open := AT + Vector3(0, 0.02, 8)
	p.global_position = open
	await Solid.let_out(p)
	t._check(p.global_position.distance_to(open) < 0.05, "and one from the open street leaves them there")

## From wherever the prompt shows, the player gets to the dice in time.
static func _kneel(t: SceneTree, p: CharacterBody3D, dice: Node3D) -> void:
	var goal := dice.to_global(StreetDice.KNEEL_AT)
	t._check(Solid._room(p, goal, Solid.BODY + 0.1, p.collision_mask), "there is room to kneel")
	p.frozen = true
	for from: Vector3 in [Vector3(0, 0, 2.1), Vector3(2.0, 0, 0.9), Vector3(1.9, 0, 0.1), Vector3(1.4, 0, -0.9), Vector3(-1.9, 0, 0.2), Vector3(-1.3, 0, -1.2), Vector3(0.9, 0, 1.6)]:
		p.global_position = dice.to_global(from) + Vector3(0, 0.02, 0)
		p.velocity = Vector3.ZERO
		var e = p.send(func(): return dice.to_global(StreetDice.way_in(dice.to_local(p.global_position))), func(): return dice.to_global(StreetDice.DICE_AT), 2.4)
		while p.global_position.distance_to(goal) > 0.3 and e.secs < StreetDice.WALK_UP:
			await t.physics_frame
		t._check(p.global_position.distance_to(goal) < 0.31, "from %s the player gets to the dice (%.2f s, at %s)" % [from, e.secs, dice.to_local(p.global_position)])
		p.let_go()
		for i in 10:
			await t.physics_frame
		t._check(p.global_position.distance_to(goal) < 0.35, "and nothing pushes them off")
	p.frozen = false

static func _shows_up(t: SceneTree, gs: Node, p: CharacterBody3D, dot: Node3D) -> void:
	gs.rep = 0
	dot._show_for_rep()
	t._check(dot.get_node("Solid").collision_layer == 0, "a contact who isn't about yet is in nobody's way")
	var at := dot.to_global(Vector3(0, 0.02, -0.1))
	p.global_position = at
	for i in 5:
		await t.physics_frame
	t._check(p.global_position.distance_to(at) < 0.05, "the player can stand there")
	gs.rep = 100000
	dot._show_for_rep()
	for i in 5:
		await t.physics_frame
	t._check(dot.get_node("Solid").collision_layer == Solid.LAYER and Solid._room(p, p.global_position, Solid.BODY - 0.02, Solid.LAYER), "until they turn up, and the player stands beside them")
	t._check(Taker.NEAR.values().all(func(m): return m > Solid.PERSON + Solid.BODY + 0.1), "things change hands from further off than a person is wide")

## What had shapes of its own before: the regulars' seats, their steps and the coffee.
static func _others(t: SceneTree, world: Node3D, p: CharacterBody3D) -> void:
	var holder := Node3D.new()
	world.add_child(holder)
	holder.global_position = AT + Vector3(-30, 0, 0)
	Stoop.seat_box(holder, Vector3.ZERO)
	var urn := Stoop.urn()
	holder.add_child(urn)
	urn.position.x = 4.0
	var steps := Stoop.steps(Color.GRAY, Color.GRAY)
	holder.add_child(steps)
	steps.position.x = 9.0
	_box(world, holder.global_position + Vector3(0, -0.5, 0), Vector3(60, 1, 20))
	for x in [0.0, 4.0, 9.0]:
		p.global_position = holder.global_position + Vector3(x, 0.05, 3.0)
		p.velocity = Vector3.ZERO
		p.face_yaw(0.0)
		Input.action_press("move_forward")
		for i in 80:
			await t.physics_frame
		Input.action_release("move_forward")
		t._check(p.global_position.z - holder.global_position.z > 0.5, "nobody walks through a seat, the coffee or the steps (%.2f m)" % (p.global_position.z - holder.global_position.z))
	holder.free()

## The fence and the dice stand on the walkers' line, 1.8 meters from the curb.
static func _walkers(t: SceneTree) -> void:
	var kept := Pedestrian.groups
	for c in [["fence", 1.87, 0.9, 0.6], ["dice", 0.93, 0.0, 0.7]]:
		var line: float = c[1] - Pedestrian.CURB
		Pedestrian.groups = Regulars.past(Transform3D(), Regulars.SPOTS[c[0]], c[1])
		var z := func(x: float) -> float: return line + Pedestrian.round_groups(Vector2(x, line)).y
		t._check(z.call(c[2]) > c[3], "a walker goes round %s (%.2f m out)" % [c[0], z.call(c[2])])
		t._check(is_equal_approx(z.call(8.9), line) and is_equal_approx(z.call(-8.9), line), "and is back on the line after it")
		var steep := 0.0
		for i in 180:
			steep = maxf(steep, absf(z.call(i * 0.1 - 8.9) - z.call(i * 0.1 - 9.0)) / 0.1)
		t._check(steep < 0.85, "without a sharp turn (%.2f)" % steep)
	t._check(Regulars.past(Transform3D(), Regulars.SPOTS.cards, 4.0).is_empty(), "nobody makes a detour round what isn't in the way")
	Pedestrian.groups = kept
