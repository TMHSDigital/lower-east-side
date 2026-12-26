extends RefCounted
## Everybody but the player (crowd.gd): each file is there with its pictures, nobody has two
## jobs, sixteen different pedestrians, everyone has every clip the game plays, the cops
## who come fit the heat, and the license travels along.

const GROUP := "crowd"
const Crowd := preload("res://scripts/crowd.gd")
const Cop := preload("res://scripts/cop.gd")
const Anims := preload("res://tests/test_anims.gd")

static func run(t: SceneTree) -> void:
	var all := Crowd.everybody()
	var once := {}
	for id in all:
		once[id] = true
	t._check(once.size() == all.size(), "nobody has two parts to play (%d of %d)" % [once.size(), all.size()])
	var women := Crowd.PEDESTRIANS.filter(func(id): return id.contains("Female")).size()
	t._check(Crowd.PEDESTRIANS.size() == 16 and women == 8, "eight women and eight men on the sidewalks (%d of %d)" % [women, Crowd.PEDESTRIANS.size()])
	for id in all:
		var who := Crowd.person(id, 1.7)
		var parts := who.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.name != "ContactShadow")
		var bare := []
		for mi: MeshInstance3D in parts:
			for i in mi.mesh.get_surface_count():
				var m := mi.get_active_material(i) as StandardMaterial3D
				if m == null or m.albedo_texture == null:
					bare.append(i)
		t._check(not parts.is_empty() and bare.is_empty(), "%s is there, with a picture on every surface (bare: %s)" % [id, bare])
		var ap := Art.anim_player(who)
		var missing := Anims.NAMES.filter(func(n): return not ap.has_animation(n))
		t._check(missing.is_empty(), "%s has every clip (missing: %s)" % [id, missing])
		var high: float = Crowd.tall(who.get_child(0)) * (who.get_child(0) as Node3D).scale.y
		t._check(absf(high - 1.7) < 0.01, "%s is as tall as asked (%.2f m)" % [id, high])
		who.free()
	for id in Crowd.CREW + Crowd.CHASE:
		if not id.ends_with(Crowd.SECOND):
			var looks := [id, id + Crowd.SECOND].map(func(n):
				var who := Crowd.person(n)
				var mi: MeshInstance3D = who.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.name != "ContactShadow")[0]
				var pics := range(mi.mesh.get_surface_count()).filter(func(i): return mi.get_active_material(i).resource_name in ["body", "head"]).map(func(i): return mi.get_active_material(i).albedo_texture.resource_path)
				who.free()
				return pics)
			t._check(looks[0].size() == 2 and looks[0][0] != looks[1][0] and looks[0][1] != looks[1][1], "%s has other clothes and another head in their second look" % id)
	_groups(t)
	t._check(Cop.figure_for(0, []) in Crowd.BEAT and Cop.figure_for(1, [Crowd.BEAT[0]]) in Crowd.BEAT, "the beat walks in uniform")
	t._check(Cop.figure_for(2, []) in Crowd.BEAT and Cop.figure_for(3, []) in Crowd.CHASE and Cop.figure_for(4, []) in Crowd.MANHUNT, "Hunted and a Manhunt bring others")
	t._check(FileAccess.get_file_as_string("res://assets/people/LICENSE-Rocketbox.txt").contains("Permission is hereby granted"), "Microsoft's license lies next to them")
	t._finished.append(GROUP)

## As many as come in a push, and as many as hunt somebody, wherever the count begins: nobody
## twice, and nobody in both looks while somebody else is still to be had.
static func _groups(t: SceneTree) -> void:
	for them: Array[String] in [Crowd.CREW, Crowd.CHASE]:
		var models := them.size() / 2
		for start in them.size():
			var there: Array = []
			for k in mini(5, them.size()):
				there.append(Crowd.least_seen(them, there, start))
			var once := {}
			for id: String in there.slice(0, models):
				once[id.trim_suffix(Crowd.SECOND)] = true
			var twice := there.filter(func(id): return there.count(id) > 1)
			t._check(twice.is_empty() and once.size() == models, "a group is made of different people (%s)" % [there])
	var out := []
	for i in 5:
		var g: Node3D = load("res://scripts/npc/crew_member.gd").new()
		g.setup("vesper", "z01", {"melee": "", "gun": ""})
		g.position = Vector3(8000 + i, 0, 8000)
		t.root.add_child(g)
		out.append(g)
	var names := out.map(func(g): return g.figure)
	t._check(names.all(func(n): return names.count(n) == 1), "five rivals side by side are five people (%s)" % [names])
	for g in out:
		g.free()
