extends RefCounted
## The white ball of light at dusk: with MSAA a pixel on a triangle's edge can be shaded for a
## point just outside the triangle, where a colour that varies across it runs past its ends. On a
## pigeon's wing seen edge-on it went below 0, pow() of that is not a number, and the bloom
## spread that one pixel into a ball. The same with the shine of trash bags far off, whose normals
## ran past 1. No GPU here, so this reads the shaders and the meshes; tools/test.ps1 -Glare looks.

const GROUP := "shader_colors"
const DIR := "res://shaders/"

static func run(t: SceneTree) -> void:
	_rule(t)
	_shaders(t)
	_facades(t)
	t._finished.append(GROUP)

## The first arguments of the pow() calls in a shader that can run past their ends: all but those
## that are clamped, right there or where the name was given its value. For a power of 2.2 or less,
## max() will do, which keeps it from being less than 0; a higher one of a little more than 1
## is more than a pixel holds, and that makes a ball just the same.
static func unsafe_pows(code: String) -> Array[String]:
	var src := RegEx.create_from_string("//[^\n]*").sub(code, "", true)
	var out: Array[String] = []
	for m in RegEx.create_from_string("\\bpow\\s*\\(").search_all(src):
		var args: Array[String] = [""]
		var depth := 0
		for i in range(m.get_end(), src.length()):
			var c := src[i]
			if depth == 0 and c == ")":
				break
			if depth == 0 and c == ",":
				args.append("")
				continue
			depth += int(c == "(") - int(c == ")")
			args[-1] += c
		var arg := args[0].strip_edges()
		var from := arg
		if RegEx.create_from_string("^\\w+$").search(arg):
			var given := RegEx.create_from_string("\\b%s\\s*=\\s*([^;]+);" % arg).search_all(src.left(m.get_start()))
			from = given[-1].get_string(1) if not given.is_empty() else arg
		var power := args[-1].strip_edges().trim_prefix("vec3(").to_float()
		if not (from.begins_with("clamp(") or from.begins_with("1.0 - clamp(") or from.begins_with("max(") and power > 0.0 and power <= 2.2):
			out.append(arg)
	return out

static func _rule(t: SceneTree) -> void:
	t._check(unsafe_pows("ALBEDO = pow(COLOR.rgb, vec3(2.2));") == ["COLOR.rgb"], "a bare vertex colour in pow() is found")
	t._check(unsafe_pows("varying vec3 tint;\nx = pow(mix(tint, b, 0.5), e);") == ["mix(tint, b, 0.5)"], "so is a varying")
	t._check(unsafe_pows("x = pow(clamp(COLOR.rgb, 0.0, 1.0), e); // pow(COLOR, e)").is_empty(), "a clamped one is fine")
	t._check(unsafe_pows("float s = max(dot(n, h), 0.0);\nx = 0.02 * pow(s, 7.0) + pow(s, 60.0);") == ["s", "s"], "a shine that can be more than 1 is found, by the name it goes by")
	t._check(unsafe_pows("float s = clamp(dot(n, h), 0.0, 1.0);\nx = pow(s, 60.0) + pow(max(v, 0.0) / 3.2, 2.0);").is_empty(), "one that can't is fine, and so is the square of what is not below 0")

static func _shaders(t: SceneTree) -> void:
	var seen := 0
	for f in DirAccess.get_files_at(DIR):
		if not (f.ends_with(".gdshader") or f.ends_with(".gdshaderinc")):
			continue
		seen += 1
		var bad := unsafe_pows(FileAccess.get_file_as_string(DIR + f))
		t._check(bad.is_empty(), "%s clamps an interpolated colour before pow() (%s)" % [f, ", ".join(bad)])
	t._check(seen >= 5, "the shaders were found (%d)" % seen)

## facade.gdshader raises the buildings' colour to a power too, unclamped: that is safe only
## while the colour is the same all over each triangle, so there is nothing to run past.
static func _facades(t: SceneTree) -> void:
	var cb = load("res://scripts/city_builder.gd").new()
	var ring := [Vector2(0, 0), Vector2(20, 0), Vector2(20, 10), Vector2(0, 10), Vector2(0, 0)]
	var city := Node3D.new()
	cb.build({"elements": [t._way(cb, "building", {}, ring, 11)]}, city)
	var node: Node = cb.tiles.get(Vector2i(0, 0))
	var mi: MeshInstance3D = node.get_node_or_null("Buildings") if node != null else null
	t._check(mi != null, "a building is built")
	if mi != null:
		var cols: PackedColorArray = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var even := cols.size() >= 3
		for i in range(0, cols.size() - 2, 3):
			even = even and cols[i] == cols[i + 1] and cols[i] == cols[i + 2]
		t._check(even, "each triangle of a building has one colour (%d triangles)" % (cols.size() / 3))
	city.free()
