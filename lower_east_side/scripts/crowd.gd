extends Node
## Everybody but the player: ready-made people from the Microsoft Rocketbox avatar library
## (assets/people/crowd, MIT License in assets/people/LICENSE-Rocketbox.txt). person() makes
## the same kind of holder as Look.person(), with the same clip names.
##
## main.gd adds one of these before it builds the city. It reads the files on other threads
## meanwhile, and keeps them for as long as the game runs, so a cop who turns up in the middle
## of a chase is only put together, not read. Without it (tests) person() reads what it needs.

const Look := preload("res://scripts/look.gd")
const DIR := "res://assets/people/crowd/"
const CLIPS := "res://assets/anims/actions_crowd_%s.res"

## The people on the sidewalks: eight women and eight men, each different.
const PEDESTRIANS: Array[String] = ["Business_Female_01", "Male_Adult_02", "Female_Adult_02", "Business_Male_05",
	"Female_Adult_03", "Male_Adult_03", "Female_Adult_05", "Male_Adult_05", "Female_Adult_06", "Male_Adult_08",
	"Female_Adult_07", "Male_Adult_09", "Female_Adult_11", "Male_Adult_14", "Female_Adult_13", "Wood_Male_01"]
## Who stands at the hustles and hands out the jobs.
const STREET := {"lenny": "Delivery_Male_01", "dot": "Business_Female_02", "fence": "Business_Male_04",
	"dice": "Male_Adult_12", "dealer": "Male_Adult_13", "job": "Male_Adult_07"}
## The rival crew, in its teal.
const CREW: Array[String] = ["Male_Adult_18", "Male_Adult_17", "Male_Adult_04", "Male_Adult_10",
	"Male_Adult_18_b", "Male_Adult_17_b", "Male_Adult_04_b", "Male_Adult_10_b"]
## At the end of a name: the same model in a second look (other clothes, skin and hair).
const SECOND := "_b"
## The police who come for someone Wanted, Hunted, and in a Manhunt.
const BEAT: Array[String] = ["Security_Male_01", "Security_Female_01"]
const CHASE: Array[String] = ["Police_Male_06", "Police_Male_07", "Police_Male_06_b", "Police_Male_07_b"]
const MANHUNT: Array[String] = ["Police_Male_02"]

var _coming: Array[String] = []
var _kept: Array[Resource] = []

static func everybody() -> Array[String]:
	var all := PEDESTRIANS.duplicate()
	for more in [STREET.values(), CREW, BEAT, CHASE, MANHUNT]:
		all.append_array(more)
	return all

## Who of `them` stands least among `near`, counting a second look of somebody there as half of
## them; `i` is where to start, so that not every group begins with the same one.
static func least_seen(them: Array[String], near: Array, i: int) -> String:
	var best := ""
	var fewest := INF
	for k in them.size():
		var id := them[posmod(i + k, them.size())]
		var seen := 0.0
		for other: String in near:
			seen += 1.0 if other == id else (0.5 if other.trim_suffix(SECOND) == id.trim_suffix(SECOND) else 0.0)
		if seen < fewest:
			fewest = seen
			best = id
	return best

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # the title pauses the city
	for id in everybody():
		if not id.ends_with(SECOND):
			_coming.append(DIR + id + ".glb")
	for f in _coming:
		if ResourceLoader.exists(f):
			ResourceLoader.load_threaded_request(f)

## Dresses one more person whose file has arrived, a frame each, until all are kept.
func _process(_delta: float) -> void:
	for f in _coming:
		if ResourceLoader.exists(f) and ResourceLoader.load_threaded_get_status(f) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		_coming.erase(f)
		var s := ResourceLoader.load_threaded_get(f) as PackedScene if ResourceLoader.exists(f) else null
		if s:
			_kept.append(s)
			var model := s.instantiate()
			var id := f.get_file().get_basename()
			_dress(id, model)
			if id + SECOND in CREW + CHASE:
				_dress(id + SECOND, model)
			model.free()
		break
	if _coming.is_empty():
		set_process(false)

func still_coming() -> int:
	return _coming.size()

## A person of the crowd, `height` meters tall (0: as tall as they were made). If the file
## isn't there, Art.stand_in() takes their place.
static func person(id: String, height := 0.0) -> Node3D:
	var path := DIR + id.trim_suffix(SECOND) + ".glb"
	var s := load(path) as PackedScene if ResourceLoader.exists(path) else null
	if s == null:
		push_warning("Crowd: nobody called '%s'; showing a stand-in" % id)
		return Art.stand_in(height if height > 0.0 else 1.8)
	var model := s.instantiate() as Node3D
	_dress(id, model)
	if height > 0.0:
		model.scale = Vector3.ONE * height / tall(model)
	return Look._holder(model, CLIPS % ("f" if id.contains("Female") else "m"))

## How tall a model is as it was made, hat and hair included.
static func tall(model: Node3D) -> float:
	var box: AABB = model.find_children("*", "MeshInstance3D", true, false)[0].mesh.get_aabb()
	return box.end.y

## Puts the pictures on the mesh itself, once: everyone made from the same file shares it.
## Its surfaces are called after their pictures (body, head, opacity: hair and lashes, ...).
## A second look goes over that on the one model, its materials kept in _second.
static func _dress(id: String, model: Node) -> void:
	if id.ends_with(SECOND):
		_dress(id.trim_suffix(SECOND), model)
		for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			for i in mi.mesh.get_surface_count():
				var key := "%s %s %d" % [id, mi.name, i]
				if not _second.has(key):
					_second[key] = _in_second_look(id, mi.mesh.surface_get_material(i))
				mi.set_surface_override_material(i, _second[key])
		return
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var was := mi.mesh.surface_get_material(i)
			if was == null or was.has_meta("crowd"):
				continue
			var m := StandardMaterial3D.new()
			m.set_meta("crowd", id)
			m.resource_name = was.resource_name
			m.albedo_texture = _pic(id + "_" + was.resource_name)
			m.roughness = 0.85
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			var bumps := _pic(id + "_" + was.resource_name + "_n")
			if bumps:
				m.normal_enabled = true
				m.normal_texture = bumps
			var glow := _pic(id + "_" + was.resource_name + "_glow")
			if glow:  # the lettering on a uniform shines back a little, as reflective print does
				m.emission_enabled = true
				m.emission_texture = glow
				m.emission_energy_multiplier = 0.45
			if was.resource_name in ["opacity", "glasses"]:
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
				m.render_priority = -1  # see_through.gd
			mi.mesh.surface_set_material(i, m)

static var _second := {}

static func _in_second_look(id: String, first: Material) -> Material:
	var pic := _pic(id + "_" + first.resource_name) if first else null
	if pic == null:
		return first
	var m := first.duplicate() as StandardMaterial3D
	m.set_meta("crowd", id)
	m.albedo_texture = pic
	return m

static func _pic(n: String) -> Texture2D:
	var path := DIR + "tex/" + n + ".webp"
	return load(path) if ResourceLoader.exists(path) else null
