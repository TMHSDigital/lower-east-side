extends Control
## Draws the character creator's screen (creator.gd) over the 3D picture: the shops' frames and
## words on the street, the rails of clothes, and the bar with the keys. Whatever is drawn that
## can be clicked or dragged notes where it is (_hits), so the mouse reaches exactly what is
## seen.

const Controls := preload("res://scripts/controls.gd")
const Strings := preload("res://scripts/ui/strings.gd")
const Choices := preload("res://scripts/creator/choices.gd")

const BAR := 64.0
const CREAM := Color(0.97, 0.94, 0.86)
const YELLOW := Color(1.0, 0.82, 0.2)
const DARK := Color(0.07, 0.08, 0.1)
const INK := Color(0.12, 0.13, 0.16)
const GREEN := Color(0.05, 0.4, 0.2)
const FRONT_HALF := 2.8  # meters from the middle of a shop front to its side
const FRONT_LOW := 0.55
const FRONT_HIGH := 3.35

var creator: Node  # creator.gd
var _hits: Array[Dictionary] = []  # {rect, click: Callable} or {rect, drag: Callable(where 0..1)}
var _drag := Callable()
var _drag_rect := Rect2()
var _turning := false
var _big: Font
var _text: Font
var _bold: Font

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text = Art.font() if Art.font() != null else ThemeDB.fallback_font
	_bold = Art.font(true) if Art.font(true) != null else _text
	_big = Art.display_font() if Art.display_font() != null else _bold

# ---------------------------------------------------------------- where things are

## Where on screen the person stands in a shop, how many meters that picture is high, and how
## high up its middle is.
func shot() -> Dictionary:
	return {"rect": Rect2(0, 0, size.x * 0.36, size.y - BAR), "tall": 2.35, "up": 0.98}

func panel() -> Rect2:
	var left := size.x * 0.36
	return Rect2(left, 24, size.x - left - 28, size.y - BAR - 48)

# ---------------------------------------------------------------- the mouse

func mouse(event: InputEventMouse) -> void:
	if event is InputEventMouseMotion:
		if _drag.is_valid():
			_drag.call(_part_of(_drag_rect, event.position))
		elif _turning:
			creator.turned = wrapf(creator.turned + event.relative.x * 0.01, -PI, PI)
		return
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
		return
	if not event.pressed:
		_drag = Callable()
		_turning = false
		creator._gesture = ""
		return
	for i in range(_hits.size() - 1, -1, -1):  # what was drawn last lies on top
		var hit := _hits[i]
		if not hit.rect.has_point(event.position):
			continue
		if hit.has("drag"):
			_drag = hit.drag
			_drag_rect = hit.rect
			_drag.call(_part_of(_drag_rect, event.position))
		else:
			hit.click.call()
		return
	_turning = not creator.asking and event.position.y < size.y - BAR

static func _part_of(r: Rect2, p: Vector2) -> Vector2:
	return ((p - r.position) / r.size).clamp(Vector2.ZERO, Vector2.ONE)

func _click(r: Rect2, what: Callable) -> void:
	_hits.append({"rect": r, "click": what})

# ---------------------------------------------------------------- drawing

func _draw() -> void:
	_hits.clear()
	if not creator.ready_to_use:
		draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
		_words(_text, Strings.t("title_loading"), Vector2(0, size.y * 0.5), 24, CREAM, size.x, HORIZONTAL_ALIGNMENT_CENTER)
		if creator.note != "":  # the map couldn't be had
			_words(_text, creator.note, Vector2(0, size.y * 0.5 + 40), 20, CREAM, size.x, HORIZONTAL_ALIGNMENT_CENTER)
		return
	if creator.place == "":
		_street()
	else:
		_rails()
	_bar()
	if creator.asking:
		_question()
	if creator._black > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, creator._black))

func _words(font: Font, text: String, at: Vector2, px: int, color: Color, width := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT, edge := 0) -> void:
	if edge > 0:
		draw_string_outline(font, at, text, align, width, px, edge, Color(0, 0, 0, 0.75))
	draw_string(font, at, text, align, width, px, color)

func _wide(font: Font, text: String, px: int) -> float:
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x

# ---------------------------------------------------------------- the street

func _street() -> void:
	var cam: Camera3D = creator.camera
	for i in 3:
		var f: Dictionary = creator.fronts[i]
		var mid: Vector3 = Vector3(f.xz.x, creator._middle.y, f.xz.y) + creator._n * 0.1
		var corners := PackedVector2Array()
		for c in [[-1, FRONT_HIGH], [1, FRONT_HIGH], [1, FRONT_LOW], [-1, FRONT_LOW]]:
			corners.append(cam.unproject_position(mid + creator._side * FRONT_HALF * c[0] + Vector3(0, c[1], 0)))
		var r := Rect2(corners[0], Vector2.ZERO)
		for p in corners:
			r = r.expand(p)
		r = r.intersection(Rect2(Vector2(8, 8), Vector2(size.x - 16, size.y - BAR - 16)))
		var on: bool = i == creator.at
		if on:
			draw_rect(r, DARK, false, 14.0)
			draw_rect(r, YELLOW, false, 9.0)
		var open: bool = Choices.TABS.has(Choices.SHOPS[i])
		var lines := Strings.t("make_" + Choices.SHOPS[i] if open else "make_closed").split("\n")
		var px := int(size.y * 0.062)
		for k in lines.size():
			var at := Vector2(r.position.x + 26, r.position.y + r.size.y * 0.42 + k * px * 1.1)
			_words(_big, lines[k], at, px, CREAM if on else Color(CREAM, 0.85), r.size.x - 52,
				HORIZONTAL_ALIGNMENT_RIGHT if i == 2 else HORIZONTAL_ALIGNMENT_LEFT, 10)
		_click(r, func() -> void:
			if creator.at == i:
				creator.enter(i)
			else:
				creator.walk_to(i))

# ---------------------------------------------------------------- the rails

func _rails() -> void:
	var p := panel()
	draw_rect(p, Color(DARK, 0.9))
	var x := p.position.x + 24
	var y := _tabs(p)
	var lines: Array = creator.rows()
	var colors := 44.0
	var left := p.end.y - y - 16
	var card := (left - 2 * (colors + 26)) * 0.5
	for i in lines.size():
		var line: Dictionary = lines[i]
		if line.pick.begins_with("wear:"):
			draw_rect(Rect2(p.position.x, y, p.size.x, 5), Color(0.75, 0.75, 0.74))
			_cards(i, line, Rect2(x, y + 5, p.size.x - 48, card - 5), 7)
			y += card + 8
		else:
			_swatches(i, line, Vector2(x, y), 34.0)
			y += colors + 18

## The names of the pages along the top of a panel; returns where the rest may begin.
func _tabs(p: Rect2) -> float:
	var x := p.position.x + 24
	var tabs: Array = creator.tabs()
	for i in tabs.size():
		var text := Strings.t("make_" + tabs[i])
		var w := _wide(_big, text, 32)
		var on: bool = i == creator.tab
		_words(_big, text, Vector2(x, p.position.y + 44), 32, YELLOW if on else CREAM)
		if on:
			draw_rect(Rect2(x, p.position.y + 54, w, 4), YELLOW)
		_click(Rect2(x - 10, p.position.y + 8, w + 20, 52), creator.show_tab.bind(i))
		x += w + 30
	return p.position.y + 74

## A row of things as pictures with their names, `across` of them at most in one line.
func _cards(r: int, line: Dictionary, area: Rect2, across: int) -> void:
	var all := Choices.options(line, creator.look)
	var now := Choices.chosen(line, creator.look)
	var down := ceili(all.size() / float(across))
	var w := area.size.x / across
	var h := area.size.y / down
	var kind: String = line.pick.trim_prefix("wear:")
	for i in all.size():
		var box := Rect2(area.position + Vector2(i % across * w, i / across * h), Vector2(w, h)).grow(-3)
		var part := "%s_%s" % [kind, all[i]]
		_chosen_box(box, i == now, r == creator.row)
		var pic: Texture2D = creator.picture(part)
		var side := minf(box.size.x - 8, box.size.y - 30)
		if pic != null:
			draw_texture_rect(pic, Rect2(box.get_center().x - side * 0.5, box.position.y + 4, side, side), false)
		_fit(Strings.t("part_" + part), Rect2(box.position.x + 3, box.end.y - 24, box.size.x - 6, 20), 16)
		_click(box, creator.choose.bind(r, i))

## Text in the middle of a box, smaller if it has to be.
func _fit(text: String, box: Rect2, px: int, color := CREAM) -> void:
	while px > 9 and _wide(_text, text, px) > box.size.x:
		px -= 1
	_words(_text, text, Vector2(box.position.x, box.get_center().y + px * 0.35), px, color, box.size.x, HORIZONTAL_ALIGNMENT_CENTER)

## What is chosen has a frame, a thick one on the row the keys are on.
func _chosen_box(box: Rect2, on: bool, row_on: bool) -> void:
	if on:
		draw_rect(box, Color(YELLOW, 0.22))
		draw_rect(box, YELLOW if row_on else Color(YELLOW, 0.55), false, 4.0 if row_on else 2.0)

func _swatches(r: int, line: Dictionary, at: Vector2, side: float) -> void:
	var all := Choices.options(line, creator.look)
	var now := Choices.chosen(line, creator.look)
	if r == creator.row and not all.is_empty():
		draw_rect(Rect2(at.x - 14, at.y - 2, 5, side + 4), YELLOW)
	for i in all.size():
		var box := Rect2(at + Vector2(i * (side + 8), 0), Vector2(side, side))
		if all[i] is String and all[i] == "":  # the garment's own picture
			var kind: String = line.pick.trim_prefix("color:")
			var own := Look.pic_of(creator.look, kind)
			if own != null:
				draw_texture_rect_region(own, box, Rect2(own.get_size() * Vector2(0.30, 0.55), own.get_size() * 0.1))
		else:
			draw_rect(box, Color(all[i]))
		draw_rect(box, Color(1, 1, 1, 0.35), false, 1.0)
		if i == now:
			draw_rect(box.grow(4), YELLOW if r == creator.row else Color(YELLOW, 0.6), false, 4.0 if r == creator.row else 2.0)
		_click(box.grow(3), creator.choose.bind(r, i))

const Look := preload("res://scripts/look.gd")

# ---------------------------------------------------------------- the bar

func _bar() -> void:
	var r := Rect2(0, size.y - BAR, size.x, BAR)
	draw_rect(r, INK)
	draw_rect(Rect2(0, r.position.y, size.x, 4), Color(0.74, 0.73, 0.7))
	var x := 24.0
	for h in hints():
		x = _key(h[0], x, r.position.y + 36)
		_words(_text, Strings.t(h[1]), Vector2(x, r.position.y + 42), 18, CREAM)
		var w := _wide(_text, Strings.t(h[1]), 18)
		if h.size() > 2:
			_click(Rect2(x - 40, r.position.y + 8, w + 48, BAR - 12), h[2])
		x += w + 22
	var button := Rect2(size.x - 150, r.position.y + 11, 130, BAR - 18)
	draw_rect(button, GREEN)
	draw_rect(button, CREAM, false, 3.0)
	_words(_big, Strings.t("make_start").to_upper(), Vector2(button.position.x, button.position.y + 34), 32, CREAM, button.size.x, HORIZONTAL_ALIGNMENT_CENTER)
	_click(button, creator.start)
	x = button.position.x - 74
	_key("Menu" if Controls.using_pad else "Enter", x, r.position.y + 36)
	if creator.note != "":
		var box := Rect2(size.x * 0.5 - 360, r.position.y - 84, 720, 64)
		draw_rect(box, Color(0.35, 0.05, 0.05, 0.95))
		draw_multiline_string(_text, box.position + Vector2(16, 26), creator.note, HORIZONTAL_ALIGNMENT_CENTER, box.size.x - 32, 18, 2, CREAM)

## The keys that work now: [keys, words, what a click on them does].
func hints() -> Array:
	var pad: bool = Controls.using_pad
	var undo := "make_undo_last" if creator.steps.is_empty() and not creator.last_time.is_empty() else "make_undo"
	var last := [["Y" if pad else "R", "make_random", creator.roll], ["X" if pad else "Z", undo, creator.undo],
		["B" if pad else "Esc", "make_back", creator._back]]
	if creator.place == "":
		return [["LB RB" if pad else "A D", "make_walk"], ["A" if pad else Controls.KeyBindings.key_name("interact"), "make_go_in", creator._go]] + last
	return [["L" if pad else "WASD", "make_choose"], ["LB RB" if pad else "Q E", "make_tab"], ["R" if pad else "T", "make_turn"]] + last

func _key(keys: String, x: float, y: float) -> float:
	for k in keys.split(" "):
		var w := maxf(_wide(_bold, k, 15) + 14, 28)
		var box := Rect2(x, y - 14, w, 28)
		if Controls.using_pad:
			draw_rect(box, CREAM, false, 2.0)
		else:
			draw_rect(box, CREAM)
		_words(_bold, k, Vector2(x, y + 5), 15, CREAM if Controls.using_pad else INK, w, HORIZONTAL_ALIGNMENT_CENTER)
		x += w + 5
	return x + 4

func _question() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.6))
	_hits.clear()
	_click(Rect2(Vector2.ZERO, size), func() -> void: pass)
	var box := Rect2(size * 0.5 - Vector2(330, 110), Vector2(660, 220))
	draw_rect(box, Color(0.05, 0.05, 0.06, 0.97))
	draw_rect(Rect2(box.position, Vector2(box.size.x, 4)), YELLOW)
	_words(_big, Strings.t("make_ask"), box.position + Vector2(28, 58), 40, CREAM)
	_words(_text, Strings.t("make_ask_body"), box.position + Vector2(28, 100), 19, CREAM)
	var names: Array = creator.answers()
	for i in 3:
		var b := Rect2(box.position + Vector2(28 + i * 204, 140), Vector2(194, 50))
		draw_rect(b, Color(0.2, 0.21, 0.25))
		if i == creator.answer:
			draw_rect(b, YELLOW, false, 4.0)
		_fit(Strings.t(names[i]), b, 20, YELLOW if i == creator.answer else CREAM)
		_click(b, creator.reply.bind(i))
