extends RefCounted
## The character animation set (Art.play, assets/anims/actions_crowd_*.res): every clip the
## fighting, gun and driving code asks for by name is on a person's AnimationPlayer;
## the retargeted clips keep the body upright and the feet on the floor; Art.play on an
## unknown name warns instead of crashing; Art.animate leaves a punch alone until it ends.

const Crowd := preload("res://scripts/crowd.gd")
const GROUP := "anims"
const NAMES: Array[StringName] = [&"idle", &"walk", &"run", &"punch_1", &"punch_2", &"punch_3",
	&"swing_1", &"swing_2", &"block", &"hit", &"fall_ko", &"get_up", &"fall_dead",
	&"pistol_idle", &"pistol_aim", &"pistol_fire", &"pistol_reload", &"car_enter", &"car_exit", &"sit_drive"]
const LOOPS: Array[StringName] = [&"idle", &"walk", &"run", &"pistol_idle", &"pistol_aim", &"sit_drive"]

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
	for n in [&"walk", &"punch_1", &"swing_1", &"block", &"pistol_aim", &"pistol_reload"]:
		ap.play(n, 0.0)
		ap.seek(ap.get_animation(n).length * 0.5, true)
		var hy := (sk.global_transform * sk.get_bone_global_pose(head)).origin.y
		var py := (sk.global_transform * sk.get_bone_global_pose(pelvis)).origin.y
		var fy := minf((sk.global_transform * sk.get_bone_global_pose(balls[0])).origin.y, (sk.global_transform * sk.get_bone_global_pose(balls[1])).origin.y)
		t._check(hy > py + 0.4 and py > 0.45 and absf(fy) < 0.15,
			"'%s' stands upright with a foot on the floor (head %.2f, hips %.2f, toe %.2f)" % [n, hy, py, fy])
	for n in [&"fall_ko", &"fall_dead"]:
		ap.play(n, 0.0)
		ap.seek(ap.get_animation(n).length, true)
		var hy := (sk.global_transform * sk.get_bone_global_pose(head)).origin.y
		t._check(hy < 0.5, "'%s' ends lying down (head at %.2f m)" % [n, hy])
