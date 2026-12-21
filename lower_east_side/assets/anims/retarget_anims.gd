extends SceneTree
## Rebuilds res://assets/anims/actions.res: the fighting, gun, fall and car animations,
## retargeted from Quaternius' Universal Animation Library (CC0) onto the GDQuest
## mannequin's skeleton (assets/chars/mannequiny.glb), so Art.person() rigs can play them.
##
## The source library is not in the repo (about 4 MB of glTF). To rebuild:
##   git clone --depth 1 https://github.com/J-Ponzo/gltf-universal-animation-library <dir>
##   godot --headless --audio-driver Dummy --path lower_east_side -s res://assets/anims/retarget_anims.gd -- <dir>/glTF/AnimationLibrary_Godot_Standard.gltf
## (that repo mirrors the free "Standard" pack from quaternius.itch.io/universal-animation-library.)
##
## How: the two rigs have different rest poses (the source rests in a T-pose, the
## mannequin in a mid-jump pose), so first the mannequin is posed to match the source's
## rest bone by bone (each bone turned so it points the same way, and for the hips, chest
## and hands also rolled the same way). That gives a per-bone offset; each frame, the
## source bone's skeleton-space rotation times that offset is the mannequin bone's. The
## hips' position is scaled by the leg-length ratio. Bones only the mannequin has keep rest.

const OUT := "res://assets/anims/actions.res"
const FPS := 30.0

## Mannequin bone -> [source bone, mannequin child it points at, source child it points at,
## optional roll pair (mannequin a, b, source a, b): the a->b vector sets the roll].
const MAP := {
	"pelvis": ["DEF-hips", "spine_01", "DEF-spine.001", "thigh.r", "thigh.l", "DEF-thigh.R", "DEF-thigh.L"],
	"spine_01": ["DEF-spine.001", "spine_02", "DEF-spine.003"],
	"spine_02": ["DEF-spine.003", "neck_01", "DEF-neck", "clavicle.r", "clavicle.l", "DEF-shoulder.R", "DEF-shoulder.L"],
	"neck_01": ["DEF-neck", "head", "DEF-head"],
	"head": ["DEF-head"],
	"thigh.l": ["DEF-thigh.L", "calf.l", "DEF-shin.L"],
	"calf.l": ["DEF-shin.L", "foot.l", "DEF-foot.L"],
	"foot.l": ["DEF-foot.L", "ball.l", "DEF-toe.L"],
	"ball.l": ["DEF-toe.L"],
	"thigh.r": ["DEF-thigh.R", "calf.r", "DEF-shin.R"],
	"calf.r": ["DEF-shin.R", "foot.r", "DEF-foot.R"],
	"foot.r": ["DEF-foot.R", "ball.r", "DEF-toe.R"],
	"ball.r": ["DEF-toe.R"],
	"clavicle.l": ["DEF-shoulder.L", "upperarm.l", "DEF-upper_arm.L"],
	"upperarm.l": ["DEF-upper_arm.L", "lowerarm.l", "DEF-forearm.L"],
	"lowerarm.l": ["DEF-forearm.L", "hand.l", "DEF-hand.L"],
	"hand.l": ["DEF-hand.L", "middle_01.l", "DEF-f_middle.01.L", "ring_01.l", "index_01.l", "DEF-f_ring.01.L", "DEF-f_index.01.L"],
	"clavicle.r": ["DEF-shoulder.R", "upperarm.r", "DEF-upper_arm.R"],
	"upperarm.r": ["DEF-upper_arm.R", "lowerarm.r", "DEF-forearm.R"],
	"lowerarm.r": ["DEF-forearm.R", "hand.r", "DEF-hand.R"],
	"hand.r": ["DEF-hand.R", "middle_01.r", "DEF-f_middle.01.R", "ring_01.r", "index_01.r", "DEF-f_ring.01.R", "DEF-f_index.01.R"],
}
const FINGERS := ["thumb", "index", "middle", "ring"]

## Output name -> [source animation, reversed, speed, loop].
const CLIPS := {
	"walk": ["Walk_Loop", false, 1.0, true],
	"punch_1": ["Punch_Jab", false, 1.0, false],
	"punch_2": ["Punch_Cross", false, 1.0, false],
	"swing_1": ["Sword_Attack", false, 1.0, false],
	"block": ["Punch_Enter", false, 1.0, false],
	"hit": ["Hit_Chest", false, 1.0, false],
	"hit_head": ["Hit_Head", false, 1.0, false],
	"fall_ko": ["Death01", false, 1.0, false],
	"get_up": ["Death01", true, 1.4, false],
	"fall_dead": ["Death01", false, 1.25, false],
	"pistol_idle": ["Pistol_Idle_Loop", false, 1.0, true],
	"pistol_aim": ["Pistol_Aim_Neutral", false, 1.0, true],
	"pistol_fire": ["Pistol_Shoot", false, 1.0, false],
	"pistol_reload": ["Pistol_Reload", false, 1.0, false],
	"car_enter": ["Sitting_Enter", false, 1.0, false],
	"car_exit": ["Sitting_Exit", false, 1.0, false],
	"sit_drive": ["Driving_Loop", false, 1.0, true],
	"swing_2": ["Sword_Attack", true, 1.3, false],
}

var _map := {}

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: ... -s res://assets/anims/retarget_anims.gd -- <AnimationLibrary_Godot_Standard.gltf>")
		quit(1)
		return
	_map = MAP.duplicate()
	for side in ["l", "r"]:
		var S: String = side.to_upper()
		for f in FINGERS:
			var src_name: String = "DEF-thumb" if f == "thumb" else "DEF-f_" + f
			for i in [1, 2, 3]:
				var entry: Array = [src_name + ".0%d.%s" % [i, S]]
				if i < 3:
					entry.append_array(["%s_0%d.%s" % [f, i + 1, side], src_name + ".0%d.%s" % [i + 1, S]])
				_map["%s_0%d.%s" % [f, i, side]] = entry
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(args[0], st) != OK:
		push_error("could not read " + args[0])
		quit(1)
		return
	var src_root := doc.generate_scene(st)
	var src: Skeleton3D = src_root.find_children("*", "Skeleton3D", true, false)[0]
	var src_ap: AnimationPlayer = src_root.find_children("*", "AnimationPlayer", true, false)[0]
	var tgt_root: Node = (load("res://assets/chars/mannequiny.glb") as PackedScene).instantiate()
	var tgt: Skeleton3D = tgt_root.find_children("*", "Skeleton3D", true, false)[0]

	var src_rest := _rest_globals(src)
	var calib := _calibrate(src, tgt, src_rest)
	var offsets := {}
	for tb in _map:
		var sb: int = src.find_bone(_map[tb][0])
		var ti := tgt.find_bone(tb)
		assert(sb >= 0 and ti >= 0, "missing bone " + tb)
		offsets[ti] = src_rest[sb].basis.get_rotation_quaternion().inverse() * calib[ti].basis.get_rotation_quaternion()
	# Hips height: scale by leg length, then shift so the toes meet the floor where the source's do.
	var ratio := _leg(tgt, ["thigh.l", "calf.l", "foot.l"]) / _leg(src, ["DEF-thigh.L", "DEF-shin.L", "DEF-foot.L"])
	var hips := src.find_bone("DEF-hips")
	var ball_below_pelvis: float = calib[tgt.find_bone("pelvis")].origin.y - calib[tgt.find_bone("ball.l")].origin.y
	var lift: float = (src_rest[hips].origin.y - src_rest[src.find_bone("DEF-toe.L")].origin.y) * ratio - ball_below_pelvis
	print("ratio=", ratio, " lift=", lift)

	var lib := AnimationLibrary.new()
	for out_name in CLIPS:
		var c: Array = CLIPS[out_name]
		var a := src_ap.get_animation(c[0])
		assert(a != null, "no source animation " + c[0])
		lib.add_animation(out_name, _bake(a, src, tgt, offsets, hips, ratio, lift, c[1], c[2], c[3]))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT.get_base_dir()))
	var err := ResourceSaver.save(lib, OUT, ResourceSaver.FLAG_COMPRESS)
	print("saved ", OUT, " err=", err, " anims=", lib.get_animation_list())
	src_root.free()
	tgt_root.free()
	quit(0 if err == OK else 1)

func _leg(sk: Skeleton3D, names: Array) -> float:
	var total := 0.0
	for i in names.size() - 1:
		total += sk.get_bone_global_rest(sk.find_bone(names[i])).origin.distance_to(sk.get_bone_global_rest(sk.find_bone(names[i + 1])).origin)
	return total

func _rest_globals(sk: Skeleton3D) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for i in sk.get_bone_count():
		out.append(sk.get_bone_global_rest(i))
	return out

## The mannequin posed like the source's rest pose: skeleton-space transform per bone.
func _calibrate(src: Skeleton3D, tgt: Skeleton3D, src_rest: Array[Transform3D]) -> Array[Transform3D]:
	var g: Array[Transform3D] = []
	g.resize(tgt.get_bone_count())
	for i in tgt.get_bone_count():
		var p := tgt.get_bone_parent(i)
		g[i] = tgt.get_bone_rest(i) if p < 0 else g[p] * tgt.get_bone_rest(i)
		var m = _map.get(tgt.get_bone_name(i))
		if m == null or m.size() < 3:
			continue
		var sb := src.find_bone(m[0])
		var td: Vector3 = g[i].basis * tgt.get_bone_rest(tgt.find_bone(m[1])).origin
		var sd: Vector3 = src_rest[src.find_bone(m[2])].origin - src_rest[sb].origin
		var turn: Basis
		if m.size() >= 7:
			var ta: Vector3 = g[i].basis * tgt.get_bone_rest(tgt.find_bone(m[4])).origin - g[i].basis * tgt.get_bone_rest(tgt.find_bone(m[3])).origin
			var sa: Vector3 = src_rest[src.find_bone(m[6])].origin - src_rest[src.find_bone(m[5])].origin
			turn = _frame(sd, sa) * _frame(td, ta).inverse()
		else:
			turn = Basis(Quaternion(td.normalized(), sd.normalized()))
		g[i].basis = (turn * g[i].basis).orthonormalized()
	return g

## An orthonormal frame whose Y is `up` and whose X lies along `side` (made square to up).
func _frame(up: Vector3, side: Vector3) -> Basis:
	var y := up.normalized()
	var x := (side - y * side.dot(y)).normalized()
	return Basis(x, y, x.cross(y))

func _bake(a: Animation, src: Skeleton3D, tgt: Skeleton3D, offsets: Dictionary, hips: int, ratio: float, lift: float, reverse: bool, speed: float, loop: bool) -> Animation:
	# Source tracks by bone index.
	var rot := {}
	var pos := {}
	for t in a.get_track_count():
		var bone := src.find_bone(String(a.track_get_path(t).get_concatenated_subnames()))
		if bone < 0:
			continue
		if a.track_get_type(t) == Animation.TYPE_ROTATION_3D:
			rot[bone] = t
		elif a.track_get_type(t) == Animation.TYPE_POSITION_3D:
			pos[bone] = t
	var out := Animation.new()
	var length := a.length / speed
	out.length = length
	out.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	var tracks := {}
	for ti in offsets:
		var tr := out.add_track(Animation.TYPE_ROTATION_3D)
		out.track_set_path(tr, NodePath("root/Skeleton3D:" + tgt.get_bone_name(ti)))
		tracks[ti] = tr
	var pelvis := tgt.find_bone("pelvis")
	var pos_track := out.add_track(Animation.TYPE_POSITION_3D)
	out.track_set_path(pos_track, NodePath("root/Skeleton3D:pelvis"))
	var frames := maxi(1, int(round(length * FPS)))
	for f in frames + 1:
		var t := minf(f / FPS, length)
		var st := (a.length - t * speed) if reverse else t * speed
		st = clampf(st, 0.0, a.length)
		# Source skeleton-space pose at st.
		var sg: Array[Transform3D] = []
		sg.resize(src.get_bone_count())
		for i in src.get_bone_count():
			var rest := src.get_bone_rest(i)
			var q := rest.basis.get_rotation_quaternion()
			var o := rest.origin
			if rot.has(i):
				q = a.rotation_track_interpolate(rot[i], st)
			if pos.has(i):
				o = a.position_track_interpolate(pos[i], st)
			var local := Transform3D(Basis(q), o)
			var p := src.get_bone_parent(i)
			sg[i] = local if p < 0 else sg[p] * local
		# Mannequin skeleton-space rotations, then local to the parent.
		var tg := {}
		for ti in offsets:
			tg[ti] = sg[src.find_bone(_map[tgt.get_bone_name(ti)][0])].basis.get_rotation_quaternion() * offsets[ti]
		for ti in offsets:
			var p := tgt.get_bone_parent(ti)
			var local_q: Quaternion = tg[ti] if p < 0 else (tg[p] as Quaternion).inverse() * tg[ti]
			out.rotation_track_insert_key(tracks[ti], t, local_q.normalized())
		var hp: Vector3 = sg[hips].origin * ratio
		hp.y -= lift
		out.position_track_insert_key(pos_track, t, hp)
	assert(tgt.get_bone_parent(pelvis) < 0)
	return out
