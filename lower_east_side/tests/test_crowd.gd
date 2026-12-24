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
				var m := mi.mesh.surface_get_material(i) as StandardMaterial3D
				if m == null or m.albedo_texture == null:
					bare.append(i)
		t._check(not parts.is_empty() and bare.is_empty(), "%s is there, with a picture on every surface (bare: %s)" % [id, bare])
		var ap := Art.anim_player(who)
		var missing := Anims.NAMES.filter(func(n): return not ap.has_animation(n))
		t._check(missing.is_empty(), "%s has every clip (missing: %s)" % [id, missing])
		var high: float = Crowd.tall(who.get_child(0)) * (who.get_child(0) as Node3D).scale.y
		t._check(absf(high - 1.7) < 0.01, "%s is as tall as asked (%.2f m)" % [id, high])
		who.free()
	t._check(Cop.figure_for(0, 0) in Crowd.BEAT and Cop.figure_for(1, 1) in Crowd.BEAT, "the beat walks in uniform")
	t._check(Cop.figure_for(2, 0) in Crowd.BEAT and Cop.figure_for(3, 0) in Crowd.CHASE and Cop.figure_for(4, 3) in Crowd.MANHUNT, "Hunted and a Manhunt bring others")
	t._check(FileAccess.get_file_as_string("res://assets/people/LICENSE-Rocketbox.txt").contains("Permission is hereby granted"), "Microsoft's license lies next to them")
	t._finished.append(GROUP)
