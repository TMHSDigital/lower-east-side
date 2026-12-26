extends RefCounted
## The character animation set (Art.play, assets/anims/actions_crowd_*.res): every clip the
## fighting, gun and driving code asks for by name is on a person's AnimationPlayer;
## the retargeted clips keep the body upright and the feet on the floor; Art.play on an
## unknown name warns instead of crashing; Art.animate leaves a punch alone until it ends.

const Crowd := preload("res://scripts/crowd.gd")
const GROUP := "anims"
const NAMES: Array[StringName] = [&"idle", &"walk", &"run", &"punch_1", &"punch_2", &"punch_3",
	&"swing_1", &"swing_2", &"baton_1", &"baton_2", &"idle_fight", &"idle_bat", &"block", &"hit", &"hit_head", &"fall_ko", &"get_up", &"fall_dead",
	&"fall_front", &"get_up_front",
	&"pistol_idle", &"pistol_aim", &"pistol_fire", &"pistol_reload", &"car_enter", &"car_exit", &"sit_drive"]
const LOOPS: Array[StringName] = [&"idle", &"walk", &"run", &"idle_fight", &"idle_bat", &"pistol_idle", &"pistol_aim", &"sit_drive"]

static func run(t: SceneTree) -> void:
	var holder := Crowd.person("Male_Adult_07")
	t._check(holder != null, "the person model loads")
	if holder == null:
		t._finished.append(GROUP)
		return
	t.root.add_child(holder)
	var ap := Art.anim_player(holder)
	for n in NAMES:
		t._check(ap.has_animation(n), "the person model has the '%s' animation" % n)
	for n in LOOPS:
		t._check(ap.has_animation(n) and ap.get_animation(n).loop_mode == Animation.LOOP_LINEAR, "'%s' loops" % n)
	for n in [&"punch_1", &"fall_ko", &"car_enter"]:
		t._check(ap.has_animation(n) and ap.get_animation(n).loop_mode == Animation.LOOP_NONE, "'%s' plays once" % n)
	var cop := Crowd.person("Security_Female_01", 1.85)
	t._check(Art.anim_player(cop).has_animation(&"pistol_fire"), "a cop's model, a woman's, has them too")
	cop.free()

	_poses(t, holder, ap)
	_loose_hands(t, holder, ap)
	_street_moves(t)

	Art.play(holder, &"punch_1")
	t._check(ap.current_animation == "punch_1", "Art.play starts a clip by name")
	Art.animate(holder, false)
	t._check(ap.current_animation == "punch_1", "Art.animate doesn't cut off a punch still playing")
	ap.seek(0.5, true)
	Art.play(holder, &"punch_1")
	t._check(ap.current_animation == "punch_1" and ap.current_animation_position < 0.1, "a punch asked for again starts over")
	Art.play(holder, &"no_such_move")
	t._check(ap.current_animation == "punch_1", "an unknown name is ignored with a warning, not a crash")
	Art.play(holder, &"idle")
	Art.animate(holder, true, 1.2)
	t._check(ap.current_animation == "run", "Art.animate still switches idle to run when moving")
	holder.free()
	t._finished.append(GROUP)

## Pose checks in skeleton space: standing clips keep the head well above the hips and
## a foot near the floor; the falls end with the head down near the floor.
static func _poses(t: SceneTree, holder: Node3D, ap: AnimationPlayer) -> void:
	var sk: Skeleton3D = holder.find_children("*", "Skeleton3D", true, false)[0]
	var head := sk.find_bone("Bip01 Head")
	var pelvis := sk.find_bone("Bip01 Pelvis")
	var balls := [sk.find_bone("Bip01 L Toe0"), sk.find_bone("Bip01 R Toe0")]
	for n in [&"walk", &"punch_1", &"swing_1", &"swing_2", &"baton_1", &"baton_2", &"idle_fight", &"idle_bat", &"block", &"pistol_aim", &"pistol_reload"]:
		ap.play(n, 0.0)
		ap.seek(ap.get_animation(n).length * 0.5, true)
		var hy := (sk.global_transform * sk.get_bone_global_pose(head)).origin.y
		var py := (sk.global_transform * sk.get_bone_global_pose(pelvis)).origin.y
		var fy := minf((sk.global_transform * sk.get_bone_global_pose(balls[0])).origin.y, (sk.global_transform * sk.get_bone_global_pose(balls[1])).origin.y)
		t._check(hy > py + 0.4 and py > 0.45 and absf(fy) < 0.15,
			"'%s' stands upright with a foot on the floor (head %.2f, hips %.2f, toe %.2f)" % [n, hy, py, fy])
	for n in [&"fall_ko", &"fall_dead", &"fall_front"]:
		ap.play(n, 0.0)
		ap.seek(ap.get_animation(n).length, true)
		var hy := (sk.global_transform * sk.get_bone_global_pose(head)).origin.y
		t._check(hy < 0.5, "'%s' ends lying down (head at %.2f m)" % [n, hy])
	var toes := (_at(sk, ap, &"fall_ko", 1.0, balls[0]) + _at(sk, ap, &"fall_ko", 1.0, balls[1])) * 0.5
	t._check(toes.y > 0.1 and _at(sk, ap, &"fall_ko", 1.0, head).z < toes.z, "knocked out: on the back, toes up")
	toes = (_at(sk, ap, &"fall_dead", 1.0, balls[0]) + _at(sk, ap, &"fall_dead", 1.0, balls[1])) * 0.5
	t._check(_at(sk, ap, &"fall_dead", 1.0, head).z > toes.z, "dead: forward, on the face")
	toes = (_at(sk, ap, &"fall_front", 1.0, balls[0]) + _at(sk, ap, &"fall_front", 1.0, balls[1])) * 0.5
	t._check(_at(sk, ap, &"fall_front", 1.0, head).z > toes.z + 1.0, "struck from behind: forward, on the face")
	for b in [head, pelvis]:
		t._check(_at(sk, ap, &"fall_front", 1.0, b).distance_to(_at(sk, ap, &"get_up_front", 0.0, b)) < 0.15, "...and up from there")
		t._check(_at(sk, ap, &"fall_ko", 1.0, b).distance_to(_at(sk, ap, &"get_up", 0.0, b)) < 0.15, "getting up starts where the fall ended")
	# No move is another one over again, forward or backward.
	var hands := [sk.find_bone("Bip01 L Hand"), sk.find_bone("Bip01 R Hand"), head]
	for pair in [[&"punch_1", &"punch_2"], [&"punch_1", &"punch_3"], [&"punch_2", &"punch_3"], [&"swing_1", &"swing_2"],
			[&"baton_1", &"baton_2"], [&"fall_ko", &"fall_dead"], [&"fall_ko", &"get_up"]]:
		var same := 0.0
		var back := 0.0
		for k in 11:
			for b in hands:
				var p := _at(sk, ap, pair[0], k / 10.0, b)
				same = maxf(same, p.distance_to(_at(sk, ap, pair[1], k / 10.0, b)))
				back = maxf(back, p.distance_to(_at(sk, ap, pair[1], 1.0 - k / 10.0, b)))
		t._check(same > 0.3 and back > 0.3, "'%s' and '%s' are different moves (%.2f m apart, %.2f backward)" % [pair[0], pair[1], same, back])

## Nobody walks with fists: the fingers are as open as when standing about, not as in a fight.
static func _loose_hands(t: SceneTree, holder: Node3D, ap: AnimationPlayer) -> void:
	var sk: Skeleton3D = holder.find_children("*", "Skeleton3D", true, false)[0]
	var hand := sk.find_bone("Bip01 R Hand")
	var tip := sk.find_bone("Bip01 R Finger22")
	var open := {}
	for clip in [&"idle", &"idle_fight", &"walk", &"run"]:
		open[clip] = _at(sk, ap, clip, 0.3, hand).distance_to(_at(sk, ap, clip, 0.3, tip))
	var fist: float = open[&"idle_fight"]
	t._check(open[&"walk"] > lerpf(fist, open[&"idle"], 0.6), "walking, the hands hang open (%s)" % open)
	t._check(open[&"run"] > lerpf(fist, open[&"idle"], 0.2), "running, they are no hard fists (%s)" % open)

## Every one-time move of the people on the street ends in the pose it began in.
static func _street_moves(t: SceneTree) -> void:
	for sex in ["m", "f"]:
		var lib: AnimationLibrary = load("res://assets/anims/actions_street_%s.res" % sex)
		for clip in lib.get_animation_list():
			var a := lib.get_animation(clip)
			var off := 0.0
			for i in a.get_track_count():
				if a.track_get_type(i) == Animation.TYPE_ROTATION_3D:
					off = maxf(off, a.rotation_track_interpolate(i, 0.0).angle_to(a.rotation_track_interpolate(i, a.length)))
			t._check(off < 0.05, "'%s' (%s) ends as it began (%.2f rad off)" % [clip, sex, off])

## Where a bone is in the world, `part` of the way through a clip.
static func _at(sk: Skeleton3D, ap: AnimationPlayer, clip: StringName, part: float, bone: int) -> Vector3:
	ap.play(clip, 0.0)
	ap.seek(ap.get_animation(clip).length * part, true)
	return (sk.global_transform * sk.get_bone_global_pose(bone)).origin
