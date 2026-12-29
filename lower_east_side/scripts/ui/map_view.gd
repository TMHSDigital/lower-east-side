extends Control
## The neighborhood drawn flat, in this game's own look: pale ink streets on a dark
## paper ground, blocks washed in the colour of whoever holds them, and small plain
## marks for what is on the street. The full map screen (map_screen.gd) shows one of
## these; the corner minimap (minimap.gd) extends it.
##
## The streets (from road_grid.gd) and the block tints are one ArrayMesh in world metres,
## built once and rebuilt only when a zone changes hands (turf.gd's `flipped`), and drawn
## with one draw_mesh under a transform, so zooming, panning and turning cost nothing.
## Everything else (marks, the player, the waypoint) is worked out each frame in view
## pixels, all in this node's one _draw.
##
## Coordinates: world xz is map metres, x east and y south (as road_grid.gd and
## zones.gd use them). A view shows the world point `center` at its middle, `px_per_m`
## pixels to the metre, turned by `rot` radians (0: north up).

const BusinessCatalog := preload("res://scripts/catalog/businesses.gd")
const ContactCatalog := preload("res://scripts/catalog/contacts.gd")
const CrewCatalog := preload("res://scripts/catalog/crews.gd")
const Waterfront := preload("res://scripts/world/waterfront.gd")
const Strings := preload("res://scripts/ui/strings.gd")
const Garage := preload("res://scripts/world/garage.gd")

const PLAYER := "player"  # turf.gd's owner id for the player

## The palette: ink on dark paper, matched to the HUD's warm golds and creams.
const PAPER := Color(0.075, 0.078, 0.09)
const WATER := Color(0.10, 0.16, 0.20)
const BRIDGE_INK := Color(0.45, 0.62, 0.66)  # the footbridges over the FDR
const GRID := Color(0.85, 0.8, 0.68, 0.045)
## Street ink by size: alleys and service roads, ordinary streets, the wide avenues.
const STREET_INK := [Color(0.36, 0.35, 0.32), Color(0.6, 0.57, 0.5), Color(0.8, 0.76, 0.65)]
const HELD := Color(0.96, 0.7, 0.28)  # your turf, the HUD's gold
const NEUTRAL := Color(0.85, 0.82, 0.75, 0.05)  # nobody's blocks: barely there
const OWNED_BIZ := Color(0.98, 0.82, 0.32)
const SALE_BIZ := Color(0.72, 0.84, 0.95)
const CONTACT_INK := Color(0.82, 0.58, 0.95)
const JOB_INK := Color(1.0, 0.56, 0.22)
const PUSH_INK := Color(1.0, 0.26, 0.22)
const PROTECT_INK := Color(0.48, 0.92, 0.52)
const SHOP_INK := Color(1.0, 0.62, 0.7)
const LOCKUP_INK := Color(0.62, 0.8, 1.0)
const WAYPOINT_INK := Color(1.0, 0.92, 0.32)
const OUTLINE := Color(0.02, 0.02, 0.03, 0.9)

var roads  # road_grid.gd: the streets
var turf: Node  # world/turf.gd: zones and who holds them; may be null
var places := {}  # main.gd's placed objects: businesses, contacts, "jobs", "pushes", "safe_spot"
var player: Node3D
var waypoint: Node  # waypoint.gd: the map waypoint lives there

var center := Vector2.ZERO  # the world point at the middle of the view
var px_per_m := 1.0
var rot := 0.0
## The streets' extent, for keeping a pan on the map.
var bounds := Rect2()
## A small cross at the middle: where a controller's A sets the waypoint (map screen).
var crosshair := false

var _mesh: ArrayMesh
var _streets: Array = []  # [verts, colors, indices] in world metres, built once
var _dirty := true  # the block tints need rebuilding

## Where a world point lands, in pixels from the middle of a view centred on `center`,
## `scale` pixels to the metre, turned by `rot`.
static func world_to_map(xz: Vector2, center: Vector2, scale: float, rot: float) -> Vector2:
	return (xz - center).rotated(rot) * scale

## The inverse of world_to_map: the world point under a pixel offset from the middle.
static func map_to_world(p: Vector2, center: Vector2, scale: float, rot: float) -> Vector2:
	return (p / scale).rotated(-rot) + center

## The turn that puts a world direction straight up the view: how the minimap follows
## the camera.
static func rot_for_heading(fwd: Vector2) -> float:
	return -PI / 2.0 - fwd.angle()

## The way a camera looks, flat on the ground (north when there is no camera).
static func camera_forward(cam: Camera3D) -> Vector2:
	if cam == null or not cam.is_inside_tree():
		return Vector2(0, -1)
	var f := -cam.global_basis.z
	var flat := Vector2(f.x, f.z)
	return flat.normalized() if flat.length_squared() > 1e-6 else Vector2(0, -1)

## The wash over a zone's blocks for its owner: your gold, the crew's own colour, or a
## faint paper tone for nobody's.
static func zone_tint(owner: String) -> Color:
	if owner == PLAYER:
		return Color(HELD, 0.3)
	if owner != "":
		var c := CrewCatalog.by_id(owner)
		var col: Color = c.get("color", Color(0.7, 0.3, 0.3))
		return Color(col, 0.38)
	return NEUTRAL

## Which ink a street gets from its half width: 0 alley, 1 street, 2 avenue.
static func street_class(half_width: float) -> int:
	if half_width < 4.5:
		return 0
	return 1 if half_width < 7.0 else 2

## The streets as quads in world metres: [verts, colors, indices]. Each segment runs on
## past its ends by its half width, so corners join without gaps. Narrow streets come
## first, so the wide ones are drawn over them.
static func street_arrays(segs: Array) -> Array:
	var verts := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for cls in 3:
		for s in segs:
			var hw: float = s[2]
			if street_class(hw) != cls:
				continue
			var a: Vector2 = s[0]
			var b: Vector2 = s[1]
			var d := b - a
			if d.length_squared() < 1e-6:
				continue
			d = d.normalized()
			var n := Vector2(-d.y, d.x) * hw
			a -= d * hw
			b += d * hw
			var i := verts.size()
			verts.append_array([a + n, b + n, b - n, a - n])
			for k in 4:
				cols.append(STREET_INK[cls])
			idx.append_array([i, i + 1, i + 2, i, i + 2, i + 3])
	return [verts, cols, idx]

## The city blocks as triangles in world metres, each in its zone's tint: [verts,
## colors, indices]. `owner_of` maps a zone id to its owner. A block's outline may bend
## (zones.gd's extend()), so each is cut into triangles.
static func block_arrays(blocks: Array, zones: Array, owner_of: Callable) -> Array:
	var verts := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for b in blocks:
		var poly: PackedVector2Array = b.poly
		var zi: int = b.zone
		if poly.size() < 3 or zi < 0 or zi >= zones.size():
			continue
		var col := zone_tint(String(owner_of.call(zones[zi].id)))
		var i := verts.size()
		verts.append_array(poly)
		for k in poly.size():
			cols.append(col)
		for k in Geometry2D.triangulate_polygon(poly):
			idx.append(i + k)
	return [verts, cols, idx]

## The river, and the footbridges to it.
static func river_arrays() -> Array:
	var area := Waterfront.water_area()
	var cols := PackedColorArray()
	cols.resize(area.size())
	cols.fill(WATER)
	var out := [area.duplicate(), cols, Geometry2D.triangulate_polygon(area)]
	var bridges := []
	for line in Waterfront.Data.FOOTBRIDGES:
		for i in 3:
			bridges.append([line[i], line[i + 1], Waterfront.Data.FOOTBRIDGE_WIDTH * 0.5])
	var over := street_arrays(bridges)
	var base: int = out[0].size()
	out[0].append_array(over[0])
	for i in over[0].size():
		out[1].append(BRIDGE_INK)
	for i in over[2]:
		out[2].append(base + i)
	return out

## One mesh from parts drawn in order, each [verts, colors, indices]; null if empty.
static func build_mesh(parts: Array) -> ArrayMesh:
	var verts := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for p in parts:
		var base := verts.size()
		verts.append_array(p[0])
		cols.append_array(p[1])
		for i in p[2]:
			idx.append(base + i)
	if idx.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

## Hands the view what it draws. Safe to call once the map and the gameplay are in.
func setup(the_roads, the_turf: Node, the_places: Dictionary, the_player: Node3D, the_waypoint: Node) -> void:
	roads = the_roads
	turf = the_turf
	places = the_places
	player = the_player
	waypoint = the_waypoint
	bounds = Rect2()
	if roads != null and not roads.segs.is_empty():
		bounds = Rect2(roads.segs[0][0], Vector2.ZERO)
		for s in roads.segs:
			bounds = bounds.expand(s[0]).expand(s[1])
	_streets = street_arrays(roads.segs if roads != null else [])
	if turf != null and turf.has_signal("flipped") and not turf.flipped.is_connected(_on_flipped):
		turf.flipped.connect(_on_flipped)
	_dirty = true

func _on_flipped(_zone: String, _owner: String) -> void:
	_dirty = true

## Asks for the tints to be rebuilt before the next draw (a zone may have changed hands
## without a signal, such as a load).
func mark_dirty() -> void:
	_dirty = true

## The mesh of tints and streets, rebuilt if a zone changed hands.
func map_mesh() -> ArrayMesh:
	if _dirty or _mesh == null:
		_dirty = false
		var parts: Array = [river_arrays()]
		if turf != null and turf.zones != null:
			parts.append(block_arrays(turf.zones.blocks, turf.zones.zones, turf.owner_of))
		parts.append(_streets)
		_mesh = build_mesh(parts)
	return _mesh

## Pixels in this view for a world point.
func world_to_view(xz: Vector2) -> Vector2:
	return size * 0.5 + world_to_map(xz, center, px_per_m, rot)

## The world point under a pixel of this view.
func view_to_world(p: Vector2) -> Vector2:
	return map_to_world(p - size * 0.5, center, px_per_m, rot)

## The transform that draws world metres into this view.
func world_xform() -> Transform2D:
	return Transform2D(rot, Vector2(px_per_m, px_per_m), 0.0, size * 0.5 - center.rotated(rot) * px_per_m)

func player_xz() -> Vector2:
	if player == null or not is_instance_valid(player):
		return center
	return Vector2(player.global_position.x, player.global_position.z)

## The way the camera looks, which the player's mark points.
func heading() -> Vector2:
	return camera_forward(get_viewport().get_camera_3d() if is_inside_tree() else null)

## The map waypoint, or null.
func map_target():
	return waypoint.map_target if waypoint != null and is_instance_valid(waypoint) else null

static func _xz(n: Node3D) -> Vector2:
	var p := n.global_position if n.is_inside_tree() else n.position
	return Vector2(p.x, p.z)

## Every placed business: {at, name, owned}.
func businesses() -> Array:
	var out := []
	for e in BusinessCatalog.ALL:
		var b = places.get(e.id)
		if b != null and is_instance_valid(b):
			out.append({"at": _xz(b), "name": String(e.get("name", e.id)), "owned": bool(b.owned)})
	return out

## The contacts on the street at the player's rep: {at, name}.
func contacts() -> Array:
	var out := []
	for c in ContactCatalog.ALL:
		var n = places.get(c.place)
		if n != null and is_instance_valid(n) and (not n.has_method("available") or n.available()):
			out.append({"at": _xz(n), "name": String(c.name)})
	return out

## Where the job on wants the player next, or null.
func job_place():
	var jobs = places.get("jobs")
	if jobs == null or not is_instance_valid(jobs) or not jobs.active():
		return null
	return jobs.step_place()

## The zone a push is on, or "".
func push_zone() -> String:
	var pushes = places.get("pushes")
	if pushes == null or not is_instance_valid(pushes) or pushes.active.is_empty():
		return ""
	return String(pushes.active.get("zone", ""))

## The middle of a zone, or null.
func zone_center(id: String):
	if turf == null or turf.zones == null or id == "":
		return null
	var z: Dictionary = turf.zones.by_id(id)
	return z.get("center")

## Protection points holding money: {at, amount}.
func protection() -> Array:
	var out := []
	var pushes = places.get("pushes")
	if pushes == null or not is_instance_valid(pushes):
		return out
	for id in pushes.points:
		var pp = pushes.points[id]
		if is_instance_valid(pp) and pp.register > 0:
			out.append({"at": _xz(pp), "amount": int(pp.register)})
	return out

## The barbers and thrift shops that are open, and the body shop: {at, name}.
func shops() -> Array:
	return places.get("shops", []).filter(func(d): return is_instance_valid(d) and d.kind != "pharmacy") \
		.map(func(d): return {"at": _xz(d), "name": Strings.t("make_title_" + d.kind)}) + _garage()

## Brisk Auto Body, for new tires.
func _garage() -> Array:
	var g = places.get("garage")
	return [{"at": _xz(g), "name": Garage.TITLE.to_upper()}] if g != null and is_instance_valid(g) else []

## The lockup, or null.
func lockup():
	var s = places.get("safe_spot")
	return _xz(s) if s != null and is_instance_valid(s) else null

## The outlines of the blocks in every zone a given owner holds (or in one zone, when
## `only` is given), as line pairs in world metres. Blocks rather than the zone's own
## outline, which is a looser hull that can reach over the street.
func zone_edges(owner: String, only := "") -> PackedVector2Array:
	var out := PackedVector2Array()
	if turf == null or turf.zones == null:
		return out
	for b in turf.zones.blocks:
		var zi: int = b.zone
		if zi < 0 or zi >= turf.zones.zones.size():
			continue
		var id: String = turf.zones.zones[zi].id
		if (only != "" and id == only) or (only == "" and turf.owner_of(id) == owner):
			out.append_array(_ring(b.poly))
	return out

static func _ring(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in poly.size():
		out.append(poly[i])
		out.append(poly[(i + 1) % poly.size()])
	return out

## One of the map's marks, drawn on any canvas item (the view, or the legend), centred
## on `at`, about `s` pixels across. Kinds: owned, for_sale, contact, job, push, protect,
## shop, lockup, waypoint, held, crew, neutral (the last three are swatches for the legend).
static func draw_mark(ci: CanvasItem, kind: String, at: Vector2, s: float, pulse := 0.0) -> void:
	var h := s * 0.5
	match kind:
		"owned":
			ci.draw_rect(Rect2(at - Vector2(h, h), Vector2(s, s)), OUTLINE)
			ci.draw_rect(Rect2(at - Vector2(h - 2, h - 2), Vector2(s - 4, s - 4)), OWNED_BIZ)
		"for_sale":
			ci.draw_rect(Rect2(at - Vector2(h, h), Vector2(s, s)), OUTLINE)
			ci.draw_rect(Rect2(at - Vector2(h - 1.5, h - 1.5), Vector2(s - 3, s - 3)), SALE_BIZ, false, 2.0)
		"contact":
			var d := PackedVector2Array([at + Vector2(0, -h - 2), at + Vector2(h + 2, 0), at + Vector2(0, h + 2), at + Vector2(-h - 2, 0)])
			ci.draw_colored_polygon(d, OUTLINE)
			var e := PackedVector2Array([at + Vector2(0, -h), at + Vector2(h, 0), at + Vector2(0, h), at + Vector2(-h, 0)])
			ci.draw_colored_polygon(e, CONTACT_INK)
		"job":
			ci.draw_circle(at, h + 2.0 + pulse * 4.0, Color(JOB_INK, 0.25 * (1.0 - pulse)))
			ci.draw_arc(at, h, 0.0, TAU, 20, JOB_INK, 3.0)
			ci.draw_circle(at, h * 0.35, JOB_INK)
		"push":
			ci.draw_arc(at, h + pulse * h, 0.0, TAU, 28, Color(PUSH_INK, 1.0 - pulse * 0.7), 3.0)
			ci.draw_line(at + Vector2(-h * 0.5, -h * 0.5), at + Vector2(h * 0.5, h * 0.5), PUSH_INK, 3.0)
			ci.draw_line(at + Vector2(h * 0.5, -h * 0.5), at + Vector2(-h * 0.5, h * 0.5), PUSH_INK, 3.0)
		"protect":
			ci.draw_circle(at, h + 1.5, OUTLINE)
			ci.draw_circle(at, h, PROTECT_INK)
			ci.draw_line(at + Vector2(0, -h * 0.6), at + Vector2(0, h * 0.6), OUTLINE, 2.0)
		"shop":
			ci.draw_circle(at, h, OUTLINE)
			ci.draw_circle(at, h - 2.0, SHOP_INK)
		"lockup":
			ci.draw_rect(Rect2(at - Vector2(h, h), Vector2(s, s)), OUTLINE)
			ci.draw_rect(Rect2(at - Vector2(h - 2, h - 2), Vector2(s - 4, s - 4)), LOCKUP_INK)
			ci.draw_rect(Rect2(at - Vector2(h * 0.3, h * 0.3 - 1), Vector2(h * 0.6, h + 1)), OUTLINE)
		"waypoint":
			var pin := pin_points(at, s)
			ci.draw_colored_polygon(pin_points(at, s + 4.0), OUTLINE)
			ci.draw_colored_polygon(pin, WAYPOINT_INK)
		"held", "crew", "neutral":
			var col := zone_tint(PLAYER if kind == "held" else (CrewCatalog.ALL[0].id if kind == "crew" else ""))
			ci.draw_rect(Rect2(at - Vector2(h, h * 0.7), Vector2(s, s * 0.7)), Color(col, maxf(col.a, 0.12) * 1.6))
			ci.draw_rect(Rect2(at - Vector2(h, h * 0.7), Vector2(s, s * 0.7)), Color(col, 0.9) if kind != "neutral" else Color(0.85, 0.82, 0.75, 0.4), false, 1.0)

## A map pin whose point sits on `at`, `s` pixels tall.
static func pin_points(at: Vector2, s: float) -> PackedVector2Array:
	var r := s * 0.32
	var c := at + Vector2(0, -s * 0.62)
	var out := PackedVector2Array([at])
	for k in 11:
		var a := deg_to_rad(-30.0 - k * 12.0)
		out.append(c + Vector2(cos(a), sin(a)) * r)
	return out

## The player's mark: an arrow pointing `angle` (radians, screen space, 0 = up).
static func arrow_points(at: Vector2, angle: float, s: float) -> PackedVector2Array:
	var pts := PackedVector2Array([Vector2(0, -s), Vector2(s * 0.7, s * 0.75), Vector2(0, s * 0.35), Vector2(-s * 0.7, s * 0.75)])
	for i in pts.size():
		pts[i] = at + pts[i].rotated(angle)
	return pts

## The player arrow's screen angle (0 up) for a world heading in this view.
func heading_angle(fwd: Vector2) -> float:
	var v := fwd.rotated(rot)
	return atan2(v.x, -v.y)

func _draw() -> void:
	var t := Time.get_ticks_msec() / 1000.0
	var pulse := fposmod(t, 1.2) / 1.2
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	draw_set_transform_matrix(world_xform())
	# A faint 100 m grid, for a sense of distance.
	if bounds.has_area():
		var grid := PackedVector2Array()
		var x0 := floorf(bounds.position.x / 100.0) * 100.0
		var y0 := floorf(bounds.position.y / 100.0) * 100.0
		var x := x0
		while x <= bounds.end.x:
			grid.append_array([Vector2(x, bounds.position.y), Vector2(x, bounds.end.y)])
			x += 100.0
		var y := y0
		while y <= bounds.end.y:
			grid.append_array([Vector2(bounds.position.x, y), Vector2(bounds.end.x, y)])
			y += 100.0
		draw_multiline(grid, GRID, 1.5 / px_per_m)
	var mesh := map_mesh()
	if mesh != null:
		draw_mesh(mesh, null)
	var held := zone_edges(PLAYER)
	if not held.is_empty():
		draw_multiline(held, Color(HELD, 0.75), 2.0 / px_per_m)
	var pz := push_zone()
	if pz != "":
		var w := (3.0 + 3.0 * (1.0 - pulse)) / px_per_m
		draw_multiline(zone_edges("", pz), Color(PUSH_INK, 0.55 + 0.45 * (1.0 - pulse)), w)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	_draw_marks(pulse)

## The marks, labels, waypoint and player, in view pixels.
func _draw_marks(pulse: float) -> void:
	var font := get_theme_default_font()
	_taken.assign(covered)
	var names: Array = []  # [at, text, colour], your businesses first, then contacts, the rest
	for p in protection():
		_mark("protect", world_to_view(p.at), 12.0)
	var lk = lockup()
	var sale: Array = []
	for b in businesses():
		var at := world_to_view(b.at)
		_mark("owned" if b.owned else "for_sale", at, 14.0)
		(names if b.owned else sale).append([at + Vector2(11, 5), String(b.name).to_upper(), OWNED_BIZ if b.owned else SALE_BIZ])
	for c in contacts():
		var at := world_to_view(c.at)
		_mark("contact", at, 14.0)
		names.append([at + Vector2(12, 5), c.name, CONTACT_INK])
	names.append_array(sale)
	for s in shops():
		var at := world_to_view(s.at)
		_mark("shop", at, 13.0)
		names.append([at + Vector2(11, 5), s.name, SHOP_INK])
	if lk != null:
		var at := world_to_view(lk)
		_mark("lockup", at, 14.0)
		names.append([at + Vector2(11, 5), Strings.t("lockup"), LOCKUP_INK])
	var pc = zone_center(push_zone())
	if pc != null:
		_mark("push", world_to_view(pc), 26.0, pulse)
	var jp = job_place()
	if jp != null:
		_mark("job", world_to_view(jp), 16.0, pulse)
	var mt = map_target()
	if mt != null:
		var at := world_to_view(mt)
		draw_mark(self, "waypoint", at, 26.0)
		_taken.append(Rect2(at - Vector2(9, 26), Vector2(18, 26)))
	var me := world_to_view(player_xz())
	var ang := heading_angle(heading())
	draw_colored_polygon(arrow_points(me, ang, 13.0), OUTLINE)
	draw_colored_polygon(arrow_points(me, ang, 9.5), Color.WHITE)
	_taken.append(Rect2(me - Vector2(12, 12), Vector2(24, 24)))
	if px_per_m >= 0.6:
		for n in names:
			_label(font, n[0], n[1], n[2])
	if crosshair:
		var c := size * 0.5
		for d in [Vector2(1, 0), Vector2(0, 1)]:
			draw_line(c - d * 11.0, c + d * 11.0, OUTLINE, 4.0)
			draw_line(c - d * 10.0, c + d * 10.0, Color(1, 0.95, 0.8, 0.85), 2.0)

## Draws a mark and keeps its square, so no name is written over it.
func _mark(kind: String, at: Vector2, s: float, pulse := 0.0) -> void:
	draw_mark(self, kind, at, s, pulse)
	_taken.append(Rect2(at - Vector2(s, s) * 0.5, Vector2(s, s)))

var covered: Array[Rect2] = []  # what stands on the map (map_screen.gd): no name goes under it
var _taken: Array[Rect2] = []  # the marks and names drawn so far this frame

## A name beside a mark, unless it would run into a mark or a name already drawn (busy
## corners keep the first; zooming in gives the rest room).
func _label(font: Font, at: Vector2, text: String, col: Color) -> void:
	if font == null:
		return
	var box := Rect2(at + Vector2(0, -13), font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14) + Vector2(4, 4))
	for r in _taken:
		if r.intersects(box):
			return
	_taken.append(box)
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, OUTLINE)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)
