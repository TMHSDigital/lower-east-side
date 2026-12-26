extends RefCounted
## What the player carries, as it is seen (scripts/carrying.gd): stolen goods in a duffel bag, a
## package on the shoulder, each somewhere sensible whatever they do, and gone when it is gone.

const GROUP := "carrying"
const Player := preload("res://scripts/player.gd")
const Carrying := preload("res://scripts/carrying.gd")
const Taker := preload("res://scripts/taker.gd")
const Crowd := preload("res://scripts/crowd.gd")
const Credits := preload("res://scripts/ui/credits.gd")
const Spot := Carrying.Spot
const KB := {"bag.glb": 300, "parcel.glb": 80, "bag.webp": 80, "bag_n.webp": 120, "parcel.webp": 60, "parcel_n.webp": 80}

static func run(t: SceneTree) -> void:
	_files(t)
	var job: Dictionary = GameState.job
	GameState.job = {}
	for base in ["m", "f"]:
		await _carried(t, base)
	GameState.job = job
	t._finished.append(GROUP)

static func _files(t: SceneTree) -> void:
	var credits := FileAccess.get_file_as_string("res://assets/CREDITS.md")
	for f: String in KB:
		var path := Carrying.DIR + f
		t._check(ResourceLoader.exists(path), "%s is there" % path)
		t._check(FileAccess.get_file_as_bytes(path).size() < KB[f] * 1024, "%s is under %d KB" % [f, KB[f]])
		t._check(("carry/" + f) in credits, "%s has its source and license in CREDITS.md" % f)
	for want in [["bag", 2700], ["parcel", 1200]]:
		var n := 0
		var thing := Carrying.piece(want[0])
		for mi: MeshInstance3D in thing.find_children("*", "MeshInstance3D", true, false):
			n += mi.mesh.get_faces().size() / 3
		thing.free()
		t._check(n > 500 and n <= want[1], "the %s has at most %d triangles (%d)" % [want[0], want[1], n])
	var all := ""
	for e in Credits.ENTRIES:
		all += e[1] + "\n"
	for need in ["RichArtCG", "\"Handbag\""]:
		t._check(need in all, "the credits page has '%s'" % need)

static func _frames(t: SceneTree, secs := 0.0) -> void:
	for i in 3:
		await t.process_frame
	if secs > 0.0:
		await t.create_timer(secs).timeout

static func _carried(t: SceneTree, base: String) -> void:
	var p: Node3D = Player.new()
	t.root.add_child(p)
	p.set_physics_process(false)
	p.set_process(false)
	var look: Dictionary = p.Look.DEFAULT.duplicate(true)
	look.base = base
	p.dress(look)
	await _frames(t)
	var c = p._load  # another one with each figure
	t._check(c != null, "the figure can carry (%s)" % base)
	if c == null:
		p.free()
		return
	var seen := func() -> Array: return [c.bag.node.visible, c.box.node.visible]
	t._check(seen.call() == [false, false], "nothing is seen with nothing carried (%s)" % base)
	p.carry("pager")
	await _frames(t, 0.4)
	t._check(seen.call() == [true, false] and c.bag.spot == Spot.HAND, "goods are in the bag, in the hand (%s)" % base)
	var sk: Skeleton3D = c.get_skeleton()
	var wrist := BoneAttachment3D.new()  # it follows the pose as drawn, with the arm over the move
	wrist.bone_name = "hand_l"
	sk.add_child(wrist)
	await _frames(t)
	var gap: float = _grip(c, wrist).distance_to(c.bag.node.global_position)
	t._check(gap < 0.03, "and the hand is at its grips (%s, %.3f m)" % [base, gap])
	t._check(_grip(c, wrist).x > 0.2, "the left one, clear of the leg (%s)" % base)
	p.dress(look)
	c = p._load
	await _frames(t, 0.1)
	t._check(c.bag.node.visible, "new clothes don't lose it (%s)" % base)
	p.blocking = true
	await _frames(t, 0.4)
	t._check(c.bag.spot == Spot.BACK and c.bag.node.global_position.z < 0.0, "it is on the back while both hands guard (%s)" % base)
	p.blocking = false
	GameState.job = {"package": true}
	await _frames(t, 0.4)
	t._check(c.box.node.visible and c.box.spot == Spot.SHOULDER and c.bag.spot == Spot.BACK, "a package is on the left shoulder and the bag goes on the back (%s)" % base)
	t._check(c.box.node.global_position.y > 1.4 and c.box.node.global_position.x > 0.15, "up beside the head, where it is seen from behind (%s)" % base)
	p._in_hand = "handgun"
	await _frames(t, 0.4)
	t._check(c.box.spot == Spot.ARM and c.box.node.global_position.x > 0.15, "and under the left arm with a gun out (%s)" % base)
	p._in_hand = ""
	GameState.job = {}
	p.carry("")
	await _frames(t)
	t._check(not c.bag.node.visible and not c.box.node.visible, "sold and delivered, they are gone from the figure (%s)" % base)
	await _given(t, p, c, base)
	t._check(t.root.find_children("*", "SkeletonModifier3D", true, false).filter(func(n): return n is Carrying and n.player == p and not n.is_queued_for_deletion()).size() == 1, "one figure, one set of things (%s)" % base)
	p.free()
	await _frames(t)

## Sold: somebody a step away comes for it, and has it in their own hand; and one who is passed
## by gets it off the sidewalk.
static func _given(t: SceneTree, p: Node3D, c, base: String) -> void:
	for far in [1.6, 2.6]:
		var guy := Crowd.person(Crowd.STREET.fence)
		t.root.add_child(guy)
		guy.global_position = Vector3(0, 0, far)
		guy.rotation.y = PI
		p.carry("pager")
		await _frames(t, 0.35)
		p.carry("", guy)
		var taker = guy.get_meta("taker")
		if far > 2.0:  # they run on
			p.velocity = Vector3(0, 0, -5)
			p.global_position = Vector3(0, 0, -0.4)
		await _frames(t, 0.1)
		t._check(c.bag.node.visible or is_instance_valid(taker.thing), "it doesn't vanish when it is sold (%s, %.1f m)" % [base, far])
		await _frames(t, 1.6 if far < 2.0 else 4.2)
		var got: bool = not c.bag.node.visible and is_instance_valid(taker.thing) and taker.state == Taker.HAVE
		t._check(got, "and whoever buys it has it (%s, %.1f m)" % [base, far])
		if got:
			t._check(taker.thing.global_position.distance_to(guy.global_position) < 1.0 and taker.thing.global_position.y > 0.5, "in the hand (%s, %.1f m)" % [base, far])
		if far > 2.0:  # left lying, and then nobody is near any more
			taker._to(Taker.FETCH)
			p.global_position = Vector3(0, 0, -60)
			taker.thing.global_position = Vector3(0, 0, -50)
			await _frames(t, 0.3)
			t._check(taker.thing == null or not is_instance_valid(taker.thing), "and it is cleared away once the player is far off (%s)" % base)
		p.velocity = Vector3.ZERO
		p.global_position = Vector3.ZERO
		guy.free()
		await _frames(t)

static func _grip(c, wrist: Node3D) -> Vector3:
	var f: Basis = c._frame_of(wrist.global_transform, "l")
	return wrist.global_position + f.x * Carrying.FIST + f.z * Carrying.PALM
