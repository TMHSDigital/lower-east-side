extends Control
## HUD arrow at the top of the screen that points to where the loop goes next:
## the next step of the job on (jobs/job_runner.gd), the fence while you carry goods, the bodega when you can buy it or its
## register is worth collecting, then the laundromat the same way once the bodega
## is yours, then the pizzeria once the laundromat is, otherwise the nearest car to break into while money is short,
## or the card table or a gate to tag, in turn, so it is never the same twice running,
## and failing all that the nearest gate left to tag. A rival push on your turf comes
## before everything, even a job; a protection point worth collecting comes after
## the businesses, before a car or a tag. A waypoint the player sets on the map screen
## (ui/map_screen.gd) outranks all of it, push and job included, until the player gets
## within MAP_CLEAR_DIST of it or clears it; it isn't saved. Hidden when the target is on
## screen and close, where its floating title takes over, and when the "Top arrow"
## setting is off; the target is still worked out then, for the minimap (ui/minimap.gd).

const BusinessCatalog := preload("res://scripts/catalog/businesses.gd")
const Settings := preload("res://scripts/settings.gd")
const Strings := preload("res://scripts/ui/strings.gd")
const Fence := preload("res://scripts/fence.gd")
const Fit := preload("res://scripts/ui/fit.gd")
const MAP_CLEAR_DIST := 10.0  # metres: a map waypoint this close is reached and cleared
const COLLECT_AT := 100  # register cash worth walking back for...
const COLLECT_SHARE := 0.25  # ...or this much of what a bigger register holds
const COLLECT_PROTECTION_AT := 40  # the same for a protection point, which holds less
const NEAR := 40.0  # metres; floating titles show up to 45 m
const TOP := 100.0  # pixels from the top of the screen
const WIDE := 480.0  # pixels; clear of the figures at the right (hud.gd)

var player: Node3D  # player.gd
var places := {}  # main.gd's placed objects: "fence", "bodega", "laundromat", "pizzeria", "cars"

var _arrow: Polygon2D
var _label: Label
const ODD_JOBS := ["car", "cards", "tag"]  # what to do while money is short, in turn
var last_job := ""  # the one done last (choose)
var target_was := ""  # the frame before's target
var _had := ""
var _tags_left := 0
var _hands := 0
var target := ""  # "map", "job", "push", "fence", "bodega", "laundromat", "pizzeria", "protect", "car", "tag" or ""
## The waypoint set on the map screen (a world xz Vector2), or null.
var map_target = null
## Where the arrow points this frame (a world xz Vector2), or null: the minimap's target.
var target_xz = null

## Sets the map waypoint; it replaces any earlier one.
func set_map_target(xz: Vector2) -> void:
	map_target = xz

## Takes the map waypoint away.
func clear_map_target() -> void:
	map_target = null

## True once the player stands within MAP_CLEAR_DIST of the map waypoint.
static func map_reached(player_xz: Vector2, at) -> bool:
	return at != null and player_xz.distance_to(at) <= MAP_CLEAR_DIST

## Which place the player should head for next, or "" for none. car_ready says
## there is a car left to break into; it is the fallback while money is short.
## businesses are every catalog business in catalog order, each {"id", "owned",
## "price", "register"}, optionally "cap" (its level 1 register), and "placed": false for one that found no spot on
## the map: one is pointed to when it is the next to buy (the one before it is owned)
## and affordable, or when it is owned and its register is worth collecting. An
## unplaced one is never pointed to but still counts for the order: the one after
## it is next only once it is owned, exactly as if it were on the map.
## tag_ready says there is a spot left to tag (graffiti.gd); it comes last of all.
## cards_ready says the card table will take a hand. `last` is the odd job done last: the next one
## offered is another kind if there is one, in the order of ODD_JOBS, so the arrow never sends the
## player from car to car to car.
static func choose(carrying: String, cash: int, businesses: Array, car_ready := false, tag_ready := false, cards_ready := false, last := "") -> String:
	if carrying != "":
		return "fence"
	var prev_owned := true
	for b in businesses:
		if not b.get("placed", true):
			prev_owned = b.owned
			continue
		if not b.owned and prev_owned and cash >= b.price:
			return b.id
		if b.owned and b.register >= maxf(COLLECT_AT, float(b.get("cap", 0)) * COLLECT_SHARE):
			return b.id
		prev_owned = b.owned
	var short: bool = not businesses.is_empty() and cash < businesses[0].price
	var ready := {"car": car_ready and short, "cards": cards_ready and short and last != "", "tag": tag_ready}
	var from := ODD_JOBS.find(last) + 1
	for i in ODD_JOBS.size():
		var job: String = ODD_JOBS[(from + i) % ODD_JOBS.size()]
		if ready[job]:
			return job
	return ""

## Notes the odd job just done, from what changed since the last frame: goods in hand (a car), one
## gate fewer to tag, or a hand of cards played.
func _note_done(tags_left: int, hands: int) -> void:
	if player.carrying != "" and _had == "" and target_was == "car":
		last_job = "car"
	elif tags_left < _tags_left:
		last_job = "tag"
	elif hands > _hands:
		last_job = "cards"
	_had = player.carrying
	_tags_left = tags_left
	_hands = hands

## The target over choose()'s: a map waypoint (map_on) above all, then an active push,
## then the job on, then a protection point worth collecting (protect_ready) when
## choose() has nothing better than a car, a tag or nothing; otherwise base, choose()'s answer.
static func overlay(base: String, protect_ready: bool, job_on: bool, push_on: bool, map_on := false) -> String:
	if map_on:
		return "map"
	if push_on:
		return "push"
	if job_on:
		return "job"
	if protect_ready and base in ["", "car", "cards", "tag"]:
		return "protect"
	return base

## The closest tag spot that isn't tagged yet, or null.
static func nearest_tag(spots: Array, from: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for s in spots:
		if not is_instance_valid(s) or s.tagged:
			continue
		var d: float = from.distance_squared_to(s.global_position if s.is_inside_tree() else s.position)
		if d < best_d:
			best_d = d
			best = s
	return best

## The closest car that hasn't been broken into yet, or null.
static func nearest_car(cars: Array, from: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for car in cars:
		if not is_instance_valid(car) or car.looted:
			continue
		var d: float = from.distance_squared_to(car.global_position if car.is_inside_tree() else car.position)
		if d < best_d:
			best_d = d
			best = car
	return best

## Where the arrow and its line are on the screen (hud.gd, taken).
func words() -> Rect2:
	var half := _label.get_theme_font("font").get_string_size(_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, _label.get_theme_font_size("font_size")).x * 0.5
	return Rect2(global_position + Vector2(WIDE * 0.5 - half, -20), Vector2(half * 2.0, 70))

## Angle of a world point seen from a camera, in radians: 0 straight ahead,
## positive to the right, PI behind.
static func bearing(cam: Transform3D, point: Vector3) -> float:
	var local := cam.affine_inverse() * point
	return atan2(local.x, -local.z)

func _ready() -> void:
	add_to_group("waypoint")
	add_to_group("on_hud")
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_left = -WIDE * 0.5
	offset_right = WIDE * 0.5
	offset_top = TOP
	offset_bottom = TOP + 50
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arrow = Polygon2D.new()
	_arrow.polygon = PackedVector2Array([Vector2(0, -18), Vector2(13, 14), Vector2(0, 7), Vector2(-13, 14)])
	_arrow.color = Color(1, 0.85, 0.3)
	_arrow.position = Vector2(WIDE * 0.5, 2)
	add_child(_arrow)
	var outline := Polygon2D.new()  # dark edge so the arrow reads against bright facades
	outline.polygon = _arrow.polygon
	outline.color = Color(0, 0, 0, 0.8)
	outline.scale = Vector2(1.35, 1.35)
	outline.show_behind_parent = true
	_arrow.add_child(outline)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", Color(1, 0.92, 0.7))
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.position = Vector2(0, 20)
	_label.size = Vector2(WIDE, 30)
	add_child(_label)
	visible = false

func _process(_delta: float) -> void:
	target_was = target
	target = ""
	target_xz = null
	if player == null or not is_instance_valid(player):
		visible = false
		return
	var pxz := Vector2(player.global_position.x, player.global_position.z)
	if map_reached(pxz, map_target):
		clear_map_target()
		GameState.toast.emit(Strings.t("waypoint_reached"))
	var bodega = places.get("bodega")
	var node = null
	var pushes = places.get("pushes")
	var jobs = places.get("jobs")
	var pp = null
	if bodega != null:
		var car := nearest_car(places.get("cars", []), player.global_position)
		var biz_list: Array[Dictionary] = []
		for e in BusinessCatalog.ALL:
			var pb = places.get(e.id)
			if pb != null:
				biz_list.append({"id": e.id, "owned": pb.owned, "price": pb.price, "register": pb.register, "cap": pb.base_cap})
			else:
				biz_list.append({"id": e.id, "owned": GameState.owned.has(e.id), "price": e.price, "register": 0, "placed": false})
		var tag := nearest_tag(places.get("tags", []), player.global_position)
		var cards = places.get("cards")
		_note_done(places.get("tags", []).filter(func(s): return is_instance_valid(s) and not s.tagged).size(), cards.hands if cards != null else 0)
		target = choose(player.carrying, GameState.cash, biz_list, car != null, tag != null, cards != null, last_job)
		node = car if target == "car" else (tag if target == "tag" else places.get(target))
		pp = pushes.fullest_point(COLLECT_PROTECTION_AT) if pushes != null else null
	var push_on: bool = pushes != null and not pushes.active.is_empty() and pushes.marker != null
	var job_on: bool = jobs != null and jobs.active() and jobs.step_place() != null
	target = overlay(target, pp != null, job_on, push_on, map_target != null)
	match target:
		"protect":
			node = pp
		"push":
			node = pushes.marker
		"job":
			node = jobs.marker
	var pos: Vector3
	if target == "map":
		pos = Vector3(map_target.x, 1.5, map_target.y)
	elif node != null:
		pos = node.global_position + Vector3(0, 1.5, 0)
	else:
		visible = false
		return
	target_xz = Vector2(pos.x, pos.z)
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null or not Settings.get_value("top_arrow"):
		visible = false
		return
	var dist := pxz.distance_to(target_xz)
	var on_screen := not cam.is_position_behind(pos) and get_viewport().get_visible_rect().has_point(cam.unproject_position(pos))
	# A map waypoint has no floating title to take over, so its arrow stays up.
	visible = target == "map" or not (on_screen and dist < NEAR)
	if not visible:
		return
	_arrow.rotation = bearing(cam.global_transform, pos)
	var what := "BREAK INTO A CAR"
	if target == "map":
		what = Strings.t("arrow_waypoint")
	elif target == "job":
		what = jobs.objective().to_upper()
	elif target == "push":
		var secs := ceili(pushes.time_left())
		what = "HOLD YOUR TURF %d:%02d" % [floori(secs / 60.0), secs % 60]
	elif target == "protect":
		what = "COLLECT PROTECTION $%d" % node.register
	elif target == "cards":
		what = "PLAY A HAND OF CARDS"
	elif target == "tag":
		var spots: Array = places.get("tags", [])
		what = "TAG A GATE (%d LEFT)" % spots.filter(func(s): return is_instance_valid(s) and not s.tagged).size()
	elif target == "fence":
		what = "SELL AT %s" % Fence.TITLE.to_upper()
		if node.has_method("wanted") and player.carrying == node.wanted():
			what += " (WANTED)"
	elif not BusinessCatalog.by_id(target).is_empty():
		var biz = places[target]
		what = ("COLLECT AT %s" if biz.owned else "BUY %s") % biz.business_name.to_upper()
	Fit.say(_label, "%s  %d m" % [what, roundi(dist)], 22, WIDE)
	queue_redraw()

## Dark behind the words: the painted sign of the shop the player stands at can be right there.
func _draw() -> void:
	var r := words()
	if r.has_area():
		draw_rect(Rect2(r.position - global_position, r.size).grow_individual(10.0, 2.0, 10.0, 2.0), Color(0.03, 0.03, 0.035, 0.72))
