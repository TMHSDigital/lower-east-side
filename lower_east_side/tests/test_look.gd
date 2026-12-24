extends RefCounted
## The new figure (look.gd): its parts share the body's bones, it has every clip the game
## plays, an unknown part is a warning and not a crash, and nothing shows it unasked.

const GROUP := "look"
const Look := preload("res://scripts/look.gd")
const CLIPS := ["idle", "walk", "run", "sprint", "punch_1", "punch_2", "punch_3", "swing_1", "swing_2", "block", "hit",
	"hit_head", "fall_ko", "get_up", "fall_dead", "pistol_idle", "pistol_aim", "pistol_fire", "pistol_reload",
	"car_enter", "car_exit", "sit_drive"]

static func run(t: SceneTree) -> void:
	t._check(Look.asked() == "", "without --look nobody asks for the new figure")
	var who := Look.person(Look.TEST)
	t._check(who != null, "the test look makes a person")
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
	t._check(who.find_child("ContactShadow", true, false) != null, "it has a contact shadow, as Art.person() has")
	var ap := Art.anim_player(who)
	for n in CLIPS:
		t._check(ap != null and ap.has_animation(n), "it has the clip '%s'" % n)
	if ap:
		_poses(t, sk, ap)
		Art.play(who, &"punch_1")
		Art.animate(who, true)
		t._check(ap.current_animation == "punch_1", "Art.play and Art.animate treat it like any person")
	who.free()
	var odd := Look.TEST.duplicate(true)
	odd.wear.top[0] = "no_such_thing"
	odd.hair = "no_such_hair"
	odd.sliders["no-such-slider"] = 1.0
	var other := Look.person(odd)
	t._check(other != null and other.find_children("*", "MeshInstance3D", true, false).size() == 7, "unknown parts are left out with a warning, and the rest is there")
	if other:
		other.free()
	t._check(Look.person({"base": "no_such_body"}) == null, "an unknown body gives nothing, so the caller keeps the mannequin")
	t._finished.append(GROUP)

## As in test_anims.gd: standing clips keep the head up and a foot near the floor, falls end lying down.
static func _poses(t: SceneTree, sk: Skeleton3D, ap: AnimationPlayer) -> void:
	var up := sk.global_transform
	var y := func(bone: String) -> float: return (up * sk.get_bone_global_pose(sk.find_bone(bone))).origin.y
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
