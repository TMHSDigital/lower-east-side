extends Control
## Draws the character creator's screen (creator.gd) over the 3D picture: the shops' frames and
## words on the street, the rails of clothes, and the bar with the keys. Whatever is drawn that
## can be clicked or dragged notes where it is (_hits), so the mouse reaches exactly what is
## seen.

const Controls := preload("res://scripts/controls.gd")
const Strings := preload("res://scripts/ui/strings.gd")
const Choices := preload("res://scripts/creator/choices.gd")
const Shops := preload("res://scripts/catalog/shops.gd")

const BAR := 64.0
const BILL := 46.0  # the line over it with what a shop's things come to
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
var _pics := {}
var _pulling := false  # dragging on the face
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

## How much of the bottom the bar takes, with the bill over it in a shop.
func low() -> float:
	return BAR + (BILL if creator.visit == "shop" else 0.0)

## Where on screen the person stands in a shop, how many meters that picture is high, and how
## high up its middle is.
func shot() -> Dictionary:
	if creator.in_mirror():
		match creator.tabs()[creator.tab]:
			"build": return {"rect": mirror(), "tall": 2.15, "up": 0.99}
			"hair": return {"rect": mirror(), "tall": 0.6, "up": creator.head_up() - 0.05}
		return {"rect": mirror(), "tall": 0.42, "up": creator.head_up()}
	return {"rect": Rect2(0, 0, size.x * 0.36, size.y - low()), "tall": 2.35, "up": 0.98}

func mirror() -> Rect2:
	var side := minf(size.y - low() - 56, size.x * 0.46)
	return Rect2(size.x * 0.395 - side * 0.5, 28, side, size.y - low() - 56)

func panel() -> Rect2:
	if creator.in_mirror():
		var from := mirror().end.x + (118 if not creator.spots().is_empty() else 40)
		return Rect2(from, 16, size.x - from - 20, size.y - low() - 32)
	var left := size.x * 0.36
	return Rect2(left, 24, size.x - left - 28, size.y - low() - 48)

# ---------------------------------------------------------------- the mouse

func mouse(event: InputEventMouse) -> void:
	if event is InputEventMouseMotion:
		if _drag.is_valid():
			_drag.call(_part_of(_drag_rect, event.position))
		elif _pulling:
			creator.pull(event.relative / 160.0)
		elif _turning:
			creator.turned = wrapf(creator.turned + event.relative.x * 0.01, -PI, PI)
		return
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
		return
	if not event.pressed:
		_drag = Callable()
		_turning = false
		_pulling = false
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
		elif hit.has("pull"):
			_pulling = true
		else:
			hit.click.call()
		return
	_turning = not creator.asking and event.position.y < size.y - low()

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
	elif creator.in_mirror():
		_mirror()
	else:
		_rails()
	_bar()
	if creator.visit == "shop":
		_bill()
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
		r = r.intersection(Rect2(Vector2(8, 8), Vector2(size.x - 16, size.y - low() - 16)).abs())
		if not r.has_area():
			continue
		var on: bool = i == creator.at
		if on:
			draw_rect(r, DARK, false, 14.0)
			draw_rect(r, YELLOW, false, 9.0)
		var open: bool = Choices.TABS.has(Choices.SHOPS[i])
		var lines := Strings.t("make_" + Choices.SHOPS[i] if open else "make_closed").split("\n")
		var px := int(size.y * 0.062)
		for k in lines.size():
			var at := Vector2(r.position.x + 26, r.position.y + r.size.y * 0.6 + k * px * 1.1)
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
	draw_rect(p, Color(DARK, 0.97))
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
		var room := box.size.y - 30
		var side := minf(box.size.x - 8, room)
		if pic != null:
			draw_texture_rect(pic, Rect2(box.get_center().x - side * 0.5, box.position.y + 4 + (room - side) * 0.5, side, side), false)
		_fit(Strings.t("part_" + part), Rect2(box.position.x + 3, box.end.y - 24, box.size.x - 6, 20), 16)
		if creator.visit == "shop" and all[i] != "":
			_price(box, Shops.CLOTHES.get(part, 0) if not GameState.closet.has(part) else 0)
		_click(box, creator.choose.bind(r, i))

## What a thing costs, in the corner of its box: "Yours" for 0.
func _price(box: Rect2, price: int) -> void:
	var text := "$%d" % price if price > 0 else Strings.t("shop_yours")
	var w := _wide(_bold, text, 15) + 10
	var tag := Rect2(box.end.x - w - 2, box.position.y + 2, w, 21)
	draw_rect(tag, Color(DARK, 0.85))
	_words(_bold, text, tag.position + Vector2(5, 16), 15, YELLOW if price > 0 else CREAM)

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
			var own: Texture2D = creator.picture("%s_%s" % [kind, creator.look.wear[kind][0]])
			if own != null:
				draw_rect(box, Color(0.3, 0.3, 0.3))
				draw_texture_rect_region(own, box, Rect2(own.get_size() * 0.3, own.get_size() * 0.4))
		else:
			draw_rect(box, Color(all[i]))
		draw_rect(box, Color(1, 1, 1, 0.35), false, 1.0)
		if i == now and creator.visit == "shop":
			var slot: String = line.pick.trim_prefix("color:")
			var part := "%s_%s" % [slot, creator.look.wear[slot][0]]
			var price := Shops.garment(part, all[i], GameState.closet)
			_words(_text, Strings.t("shop_yours") if price == 0 else Strings.t("shop_color" if GameState.closet.has(part) else "shop_new") % price,
				Vector2(at.x + all.size() * (side + 8) + 10, at.y + side * 0.5 + 6), 17, CREAM if price == 0 else YELLOW)
		if i == now:
			draw_rect(box.grow(4), YELLOW if r == creator.row else Color(YELLOW, 0.6), false, 4.0 if r == creator.row else 2.0)
		_click(box.grow(3), creator.choose.bind(r, i))

const Look := preload("res://scripts/look.gd")

# ---------------------------------------------------------------- the mirror

const WALL := Color(0.24, 0.07, 0.065)
const JOINT := Color(0.13, 0.035, 0.035)
const GOLD := Color(0.72, 0.53, 0.24)
const PALE := Color(1.0, 0.85, 0.5)

## A tiled wall with a hole in it, through which the 3D picture shows the person.
func _mirror() -> void:
	var m := mirror()
	var h := size.y - low()
	var wall := [Rect2(0, 0, m.position.x, h), Rect2(m.end.x, 0, size.x - m.end.x, h),
		Rect2(m.position.x, 0, m.size.x, m.position.y), Rect2(m.position.x, m.end.y, m.size.x, h - m.end.y)]
	for r in wall:
		draw_rect(r, WALL)
		for x in range(int(ceilf(r.position.x / 100.0)) * 100, int(r.end.x) + 1, 100):
			draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), JOINT, 2.0)
		for y in range(int(ceilf(r.position.y / 50.0)) * 50, int(r.end.y) + 1, 50):
			draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), JOINT, 2.0)
	draw_rect(m.grow(6), Color(0, 0, 0, 0.5), false, 22.0)
	draw_rect(m.grow(4), GOLD, false, 14.0)
	var tab: String = creator.tabs()[creator.tab]
	_words(_big, Strings.t("make_title_" + creator.place), Vector2(28, 78), 56, PALE)
	if tab == "face":
		_hits.append({"rect": m, "pull": true})
		_dots(m)
	var p := panel()
	var y := _tabs(p) if creator.tabs().size() > 1 else p.position.y + 20
	_lines(p, y)

func _dots(m: Rect2) -> void:
	var names: Array = creator.spots()
	var next := {-1: 0.0, 1: 0.0}
	var at := {}
	for i in names.size():
		if Choices.DOTS.m.has(names[i]):
			at[i] = creator.dot(names[i])
	var order := at.keys()
	order.sort_custom(func(a, b): return at[a].y < at[b].y)
	for i in order:
		var on: bool = i == creator.spot
		var to: int = -1 if names[i] in ["brows", "cheeks", "jaw"] else 1
		var word := Strings.t("make_spot_" + names[i])
		var w := _wide(_text, word, 18) + 22
		var y := maxf(at[i].y, next[to])
		next[to] = y + 38
		var edge := m.position.x - 14 if to < 0 else m.end.x + 14
		var box := Rect2(edge - w if to < 0 else edge, y - 16, w, 32)
		draw_line(Vector2(edge, y), at[i], PALE, 2.0, true)
		draw_circle(at[i], 9.0, PALE)
		draw_circle(at[i], 6.0, PALE if on else Color(0.15, 0.05, 0.04))
		if on:
			draw_circle(at[i], 13.0, PALE, false, 2.0, true)
		draw_rect(box, PALE if on else Color(0.13, 0.07, 0.06))
		_words(_bold if on else _text, word, Vector2(box.position.x, y + 6), 18, Color(0.15, 0.05, 0.04) if on else CREAM, w, HORIZONTAL_ALIGNMENT_CENTER)
		_click(box, creator.choose_spot.bind(i))
		_click(Rect2(at[i] - Vector2(16, 16), Vector2(32, 32)), creator.choose_spot.bind(i))

## The rows of a page under each other, in the panel beside the mirror.
func _lines(p: Rect2, y: float) -> void:
	var lines: Array = creator.rows()
	var x := p.position.x + 24
	var w := p.size.x - 40
	for r in lines.size():
		var line: Dictionary = lines[r]
		var on: bool = r == creator.row
		var from := y
		if line.has("slide"):
			_words(_text, Strings.t("slide_" + line.slide[-1]), Vector2(x, y + 18), 18, YELLOW if on else CREAM)
			_slider(r, line, Rect2(x, y + 28, w, 14), on)
			y += 58
		elif line.pick == "spot":
			var name: String = creator.spots()[creator.spot]
			_words(_big, Strings.t("make_spot_" + name), Vector2(x, y + 36), 38, YELLOW if on else PALE)
			_arrows(Rect2(x + w - 84, y + 6, 84, 34), creator.choose_spot.bind(posmod(creator.spot - 1, creator.spots().size())),
				creator.choose_spot.bind(posmod(creator.spot + 1, creator.spots().size())))
			y += 58
		else:
			var word := Strings.t("make_pick_" + line.pick)
			if creator.visit == "shop" and line.pick != "hair":
				word += "   $%d" % (Shops.HAIR_COLOR if line.pick == "hair_color" else Shops.BROWS)
			_words(_text, word, Vector2(x, y + 18), 18, YELLOW if on else CREAM)
			y = _options(r, line, Rect2(x, y + 28, w, p.end.y - y - 28)) + 16
		if on:
			draw_rect(Rect2(x - 14, from + 4, 5, y - from - 16), YELLOW)

func _arrows(box: Rect2, back: Callable, on: Callable) -> void:
	for i in 2:
		var b := Rect2(box.position + Vector2(i * 44, 0), Vector2(40, box.size.y))
		draw_rect(b, Color(0.13, 0.07, 0.06))
		var c := b.get_center()
		var to := 1.0 if i == 1 else -1.0
		draw_colored_polygon(PackedVector2Array([c + Vector2(7 * to, 0), c + Vector2(-5 * to, -9), c + Vector2(-5 * to, 9)]), PALE)
		_click(b, on if i == 1 else back)

func _slider(r: int, line: Dictionary, bar: Rect2, on: bool) -> void:
	var least := Choices.least(line)
	var part := inverse_lerp(least, 1.0, Choices.value(line, creator.look))
	draw_rect(bar, Color(0.1, 0.05, 0.045))
	draw_rect(bar, YELLOW if on else GOLD, false, 3.0 if on else 2.0)
	if least < 0.0:
		draw_line(Vector2(bar.get_center().x, bar.position.y - 3), Vector2(bar.get_center().x, bar.end.y + 3), GOLD, 2.0)
	draw_rect(Rect2(bar.position.x + part * (bar.size.x - 14), bar.position.y - 8, 14, bar.size.y + 16), YELLOW if on else PALE)
	var reach := bar.grow_individual(0, 12, 0, 12)
	_hits.append({"rect": reach, "drag": func(where: Vector2) -> void:
		creator.row = r
		creator.change(Choices.slide(line, creator.look, lerpf(least, 1.0, where.x)), "drag %d" % r)})

## A picture that stays loaded while the creator is open; drawing alone doesn't hold on to it.
func _kept(name: String) -> Texture2D:
	if not _pics.has(name):
		_pics[name] = Look._pic(name)
	return _pics[name]

## The choices of a row in as many lines as they need; returns where they end.
func _options(r: int, line: Dictionary, area: Rect2) -> float:
	var all := Choices.options(line, creator.look)
	var now := Choices.chosen(line, creator.look)
	var key: String = line.pick
	var side := 34.0
	match key:
		"hair": side = clampf((area.size.x - 4 * 8) / 5.0, 48.0, 96.0) if size.y < 800 else clampf((area.size.x - 3 * 8) / 4.0, 60.0, 96.0)
		"skin", "eyes": side = clampf((area.size.x - 4 * 8) / 5.0, 44.0, 64.0)
		"brow", "base": side = clampf((area.size.x - 2 * 8) / 3.0, 60.0, 110.0)
	var high := side * (0.45 if key in ["brow", "base"] else 1.0)
	var across := maxi(int((area.size.x + 8) / (side + 8)), 1)
	for i in all.size():
		var box := Rect2(area.position + Vector2(i % across * (side + 8), i / across * (high + 8)), Vector2(side, high))
		var pic: Texture2D = null
		match key:
			"hair", "brow":
				draw_rect(box, Color(0.42, 0.3, 0.26))
				pic = creator.picture("%s_%s" % [key, all[i]])
				if pic != null:
					draw_texture_rect_region(pic, box, Rect2(Vector2(0, pic.get_size().y * (0.275 if key == "brow" else 0.0)), pic.get_size() * Vector2(1, 0.45 if key == "brow" else 1.0)))
				elif all[i] == "":
					_fit(Strings.t("make_shaved"), box.grow(-4), 16)
			"skin":
				pic = _kept("skin_%s_%d" % [creator.look.base, all[i]])
				draw_texture_rect_region(pic, box, Rect2(pic.get_size() * Vector2(0.24, 0.12), pic.get_size() * 0.05), Color(creator.look.tone))
			"eyes":
				pic = _kept("eye_" + all[i])
				draw_texture_rect_region(pic, box, Rect2(pic.get_size() * Vector2(0.575, 0.167), pic.get_size() * 0.26))
			"base":
				draw_rect(box, Color(0.13, 0.07, 0.06))
				_fit(Strings.t("make_base_" + all[i]), box.grow(-4), 18)
			"tone":
				draw_rect(box, Color(0.93, 0.76, 0.64) * Color(all[i]))
			_:
				draw_rect(box, Color(all[i]))
		if key == "skin":
			_words(_bold, str(all[i]), Vector2(box.position.x + 5, box.end.y - 6), 14, CREAM, -1, HORIZONTAL_ALIGNMENT_LEFT, 4)
		if key == "hair" and creator.visit == "shop":
			_price(box, Shops.HAIR.get(all[i], 0) if all[i] != creator.first.hair else 0)
		draw_rect(box, Color(1, 1, 1, 0.3), false, 1.0)
		if i == now:
			draw_rect(box.grow(3), YELLOW if r == creator.row else Color(YELLOW, 0.65), false, 4.0 if r == creator.row else 2.0)
		_click(box.grow(3), creator.choose.bind(r, i))
	return area.position.y + ceilf(all.size() / float(across)) * (high + 8)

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
	draw_rect(button, GREEN if creator.visit != "shop" or Shops.total(creator.bill()) <= GameState.cash else Color(0.3, 0.3, 0.32))
	draw_rect(button, CREAM, false, 3.0)
	_words(_big, Strings.t(_go_word()).to_upper(), Vector2(button.position.x, button.position.y + 34), 32, CREAM, button.size.x, HORIZONTAL_ALIGNMENT_CENTER)
	_click(button, creator.start)
	x = button.position.x - 74
	_key("Menu" if Controls.using_pad else "Enter", x, r.position.y + 36)
	if creator.note != "":
		var box := Rect2(size.x * 0.5 - 360, size.y - low() - 84, 720, 64)
		draw_rect(box, Color(0.35, 0.05, 0.05, 0.95))
		draw_multiline_string(_text, box.position + Vector2(16, 26), creator.note, HORIZONTAL_ALIGNMENT_CENTER, box.size.x - 32, 18, 2, CREAM)

## What the big button does.
func _go_word() -> String:
	if creator.visit == "":
		return "make_start"
	if creator.visit == "free":
		return "make_done"
	if creator.look == creator.first:
		return "shop_out"
	return "shop_wear" if creator.bill().is_empty() else "shop_buy"

## Everything on the bill in words, as one line.
func _bill_words(lines: Array[Dictionary]) -> String:
	var out: Array[String] = []
	for line in lines:
		var word := Strings.t("part_" + line.part) if line.part != "" else Strings.t("bill_" + line.what)
		if line.what == "color":
			word = Strings.t("bill_color") % word
		out.append("%s $%d" % [word, line.price])
	return "    ".join(out)

## The line over the bar: what the new things cost, the cash on you and what stays of it.
func _bill() -> void:
	var r := Rect2(0, size.y - low(), size.x, BILL)
	draw_rect(r, DARK)
	draw_rect(Rect2(r.position, Vector2(size.x, 2)), GOLD)
	var lines: Array[Dictionary] = creator.bill()
	var costs := Shops.total(lines)
	var left := GameState.cash - costs
	var sums := Strings.t("bill_sum") % [costs, GameState.cash]
	var end := Strings.t("bill_left") % left if left >= 0 else Strings.t("bill_short") % -left
	var w := _wide(_bold, end, 20)
	_words(_bold, end, Vector2(size.x - 24 - w, r.position.y + 31), 20, CREAM if left >= 0 else Color(1.0, 0.5, 0.42))
	var w2 := _wide(_text, sums, 20)
	_words(_text, sums, Vector2(size.x - 54 - w - w2, r.position.y + 31), 20, YELLOW if costs > 0 else CREAM)
	var text := _bill_words(lines) if costs > 0 else Strings.t("bill_none" if creator.look == creator.first else "bill_owned")
	var room := size.x - 110 - w - w2
	var px := 19
	while px > 12 and _wide(_text, text, px) > room:
		px -= 1
	draw_string(_text, Vector2(24, r.position.y + 30), text, HORIZONTAL_ALIGNMENT_LEFT, room, px, CREAM)

## The keys that work now: [keys, words, what a click on them does].
func hints() -> Array:
	var pad: bool = Controls.using_pad
	var undo := "make_undo_last" if creator.steps.is_empty() and not creator.last_time.is_empty() else "make_undo"
	var last := [["Y" if pad else "R", "make_random", creator.roll], ["X" if pad else "Z", undo, creator.undo],
		["B" if pad else "Esc", "shop_out" if creator.visit == "shop" else "make_back", creator._back]]
	if creator.place == "":
		return [["LB RB" if pad else "A D", "make_walk"], ["A" if pad else Controls.KeyBindings.key_name("interact"), "make_go_in", creator._go]] + last
	var out := [["L" if pad else "WASD", "make_choose"]]
	if creator.tabs().size() > 1:
		out.append(["LB RB" if pad else "Q E", "make_tab"])
	if not creator.spots().is_empty():
		out.append(["R" if pad else "Drag", "make_shape"])
	else:
		out.append(["R" if pad else "T", "make_turn"])
	return out + last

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
	var ask := Strings.t("make_ask")
	var body := Strings.t("make_ask_body")
	if creator.visit == "free":
		body = Strings.t("shop_ask_free")
	elif creator.visit == "shop":
		var lines: Array[Dictionary] = creator.bill()
		var costs := Shops.total(lines)
		ask = Strings.t("shop_ask") % costs if costs > 0 else Strings.t("shop_ask_wear")
		body = _bill_words(lines) if costs > 0 else Strings.t("bill_owned")
	_words(_big, ask, box.position + Vector2(28, 58), 40, CREAM)
	var px := 19
	while px > 11 and _wide(_text, body, px) > box.size.x - 56:
		px -= 1
	draw_string(_text, box.position + Vector2(28, 100), body, HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 56, px, CREAM)
	var names: Array = creator.answers()
	for i in 3:
		var b := Rect2(box.position + Vector2(28 + i * 204, 140), Vector2(194, 50))
		draw_rect(b, Color(0.2, 0.21, 0.25))
		if i == creator.answer:
			draw_rect(b, YELLOW, false, 4.0)
		_fit(Strings.t(names[i]), b, 20, YELLOW if i == creator.answer else CREAM)
		_click(b, creator.reply.bind(i))
