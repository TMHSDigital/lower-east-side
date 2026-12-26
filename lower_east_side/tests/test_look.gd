extends RefCounted
## The new figure (look.gd): its parts share the body's bones, it has every clip the game
## plays, and an unknown part is a warning and not a crash.

const GROUP := "look"
const Look := preload("res://scripts/look.gd")
const Cars := preload("res://scripts/cars.gd")
const CLIPS := ["idle", "idle_fight", "walk", "run", "sprint", "punch_1", "punch_2", "punch_3", "swing_1", "swing_2", "block", "hit",
	"hit_head", "fall_ko", "get_up", "fall_dead", "pistol_idle", "pistol_aim", "pistol_fire", "pistol_reload",
	"car_enter", "car_exit", "sit_drive"]

static func run(t: SceneTree) -> void:
	var dressed: Dictionary = Look.clean({"base": "f", "hair": "bob01", "wear": {"top": ["tee", "7a2f2b"]}})
	Look.fetch(dressed)
	t._check(Look._coming.size() > 10, "a look's files can be read ahead (%d)" % Look._coming.size())
	var early := Look.person(dressed)
	t._check(early != null and Look._coming.is_empty() and early.find_child("hair_bob01", true, false) != null, "and the person made of them is whole")
	if early != null:
		early.free()
	var who := Look.person(Look.DEFAULT)
	t._check(who != null, "the default look makes a person")
	if who == null:
		t._finished.append(GROUP)
		return
	t.root.add_child(who)
	var sk: Skeleton3D = who.find_children("*", "Skeleton3D", true, false)[0]
	var parts := sk.find_children("*", "MeshInstance3D", true, false)
	t._check(parts.size() == 8, "a body and seven parts (%d)" % parts.size())
	for mi: MeshInstance3D in parts:
		var fits := mi.skin != null and mi.get_node_or_null(mi.skeleton) == sk and mi.skin.get_bind_count() == sk.get_bone_count()
		for i in mi.skin.get_bind_count() if mi.skin else 0:
			var n := mi.skin.get_bind_name(i)
			fits = fits and (sk.find_bone(n) == i if n != &"" else mi.skin.get_bind_bone(i) == i)
		t._check(fits, "'%s' hangs on the body's bones, in the same order" % mi.name)
	t._check(who.find_child("ContactShadow", true, false) != null, "it has a contact shadow, as everyone has")
	var ap := Art.anim_player(who)
	for n in CLIPS:
		t._check(ap != null and ap.has_animation(n), "it has the clip '%s'" % n)
	if ap:
		_poses(t, sk, ap)
		Art.play(who, &"punch_1")
		Art.animate(who, true)
		t._check(ap.current_animation == "punch_1", "Art.play and Art.animate treat it like any person")
	who.free()
	_every_part(t)
	_seats(t)
	_gaits(t)
	var odd := Look.DEFAULT.duplicate(true)
	odd.wear.top[0] = "no_such_thing"
	odd.hair = "no_such_hair"
	odd.sliders["no-such-slider"] = 1.0
	var other := Look.person(odd)
	t._check(other != null and other.find_children("*", "MeshInstance3D", true, false).size() == 7, "unknown parts are left out with a warning, and the rest is there")
	if other:
		other.free()
	t._check(Look.person({"base": "no_such_body"}) == null, "an unknown body gives nothing, so the caller shows a stand-in")
	t._finished.append(GROUP)

## Every part and picture named in data/people.json is there, for both bodies, on the same bones.
static func _every_part(t: SceneTree) -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Look.DATA))
	t._check(data.keys() == ["m", "f"], "there are two bodies")
	for base in data:
		var body := Look._part(Look.DIR + base + "/body.glb")
		var bad: Array[String] = []
		for n in data[base].parts:
			var part: Dictionary = data[base].parts[n]
			var mi := Look._part(Look.DIR + base + "/" + n + ".glb")
			if mi == null or mi.skin.get_bind_count() != body.skin.get_bind_count():
				bad.append(n)
			for key in ["own", "tint", "bumps"]:
				if part.has(key) and Look._pic(part[key]) == null:
					bad.append("%s (%s)" % [n, key])
			if mi:
				mi.free()
		body.free()
		t._check(bad.is_empty(), "body %s: every part and its pictures are there (%s)" % [base, ", ".join(bad)])

## The shortest and the tallest sit between the floor and the roof of every car.
static func _seats(t: SceneTree) -> void:
	const SEAT := 0.15
	for base in ["m", "f"]:
		for height in [1.55, 1.95]:
			var look := Look.DEFAULT.duplicate(true)
			look.base = base
			look.height = height
			var who := Look.person(look)
			t.root.add_child(who)
			Art.play(who, &"sit_drive", 1.0, 0.0)
			Art.anim_player(who).advance(0.0)
			var sk: Skeleton3D = who.find_children("*", "Skeleton3D", true, false)[0]
			var y := func(b: String) -> float: return SEAT + (sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b))).origin.y
			for id in Cars.MODELS:
				var cab: Dictionary = Cars.MODELS[id]
				Look.sit(who, SEAT, cab)
				t._check(y.call("ball_l") > cab.floor and y.call("ball_r") > cab.floor and y.call("head") + 0.13 < cab.floor + cab.room,
					"base %s, %.2f m tall, in %s: feet over the car's floor, head under its roof (%.2f to %.2f)" % [base, height, id, y.call("ball_l"), y.call("head")])
			Look.stand(who)
			t._check(who.position.y == 0.0 and who.scale == Vector3.ONE, "and stands up at full size again")
			who.free()

## The gait goes with the speed, and at the player's own speeds the feet keep up with the ground.
static func _gaits(t: SceneTree) -> void:
	var who := Look.person(Look.DEFAULT)
	t.root.add_child(who)
	var ap := Art.anim_player(who)
	for c in [[0.0, false, "idle"], [0.0, true, "idle_fight"], [1.2, false, "walk"], [4.5, false, "jog"], [6.0, false, "run"], [8.0, false, "sprint"]]:
		Look.move(who, c[0], c[1])
		t._check(ap.current_animation == c[2], "at %.1f m/s: '%s' (%s)" % [c[0], c[2], ap.current_animation])
	t._check(absf(ap.speed_scale - 8.0 / (8.2 * Look.size_of(who))) < 0.01, "a sprint is played at the speed of the ground (%.2f)" % ap.speed_scale)
	Art.play(who, &"punch_1")
	Look.move(who, 4.5)
	t._check(ap.current_animation == "punch_1", "a punch isn't cut off by moving")
	who.free()

## As in test_anims.gd: standing clips keep the head up and a foot near the floor, falls end lying down.
static func _poses(t: SceneTree, sk: Skeleton3D, ap: AnimationPlayer) -> void:
	var up := sk.global_transform
	var y := func(bone: String) -> float: return (up * sk.get_bone_global_pose(sk.find_bone(bone))).origin.y
	var high := 0.0  # the lowest part of them, at its highest, in the roll out of a car
	ap.play(&"roll", 0.0)
	for k in 30:
		ap.seek(ap.get_animation(&"roll").length * k / 30.0, true)
		var low := INF
		for b in range(1, sk.get_bone_count()):
			low = minf(low, (up * sk.get_bone_global_pose(b)).origin.y)
		high = maxf(high, low)
	t._check(high < 0.25, "a roll stays on the ground (%.2f m off it at most)" % high)
	for n in [&"idle", &"walk", &"punch_1", &"swing_1", &"block", &"pistol_aim", &"pistol_reload", &"fall_ko", &"fall_dead"]:
		var falls: bool = String(n).begins_with("fall")
		ap.play(n, 0.0)
		ap.seek(ap.get_animation(n).length * (1.0 if falls else 0.5), true)
		var head: float = y.call("head")
		var toe := minf(y.call("ball_l"), y.call("ball_r"))
		if falls:
			t._check(head < 0.5, "'%s' ends lying down (head at %.2f m)" % [n, head])
		else:
			t._check(head > y.call("pelvis") + 0.4 and absf(toe) < 0.15, "'%s' stands upright with a foot on the floor (head %.2f, toe %.2f)" % [n, head, toe])
