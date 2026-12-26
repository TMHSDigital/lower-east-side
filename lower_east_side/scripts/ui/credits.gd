extends CanvasLayer
## The credits page: everything in the game that somebody else made and that has to be, or
## deserves to be, named. The title screen and the pause menu both open it (open()). The licenses
## of the map data, the people and the cars ask for it, so a new asset gets its line here as
## well as in assets/CREDITS.md. Esc, B or the Back button close it; the arrow keys, the D-pad
## or the mouse wheel scroll it.

const Strings := preload("res://scripts/ui/strings.gd")
const GOLD := Color(1, 0.85, 0.45)
const STEP := 60
## [heading, text] in the order shown.
const ENTRIES := [
	["The map", "Map data (c) OpenStreetMap contributors, available under the Open Database License (ODbL).\nopenstreetmap.org/copyright, opendatacommons.org/licenses/odbl/1-0"],
	["The people", "Microsoft Rocketbox Avatar Library, Copyright (c) 2020 Microsoft, MIT License. Changed for this game: clothes recolored, prints painted over, pictures made smaller. The license text comes with the game's files (licenses/LICENSE-Rocketbox.txt).\nYour own character: MakeHuman and its community, CC0."],
	["The cars", "By Daniel Zhabotinsky (sketchfab.com/DanielZhabotinsky), CC BY 4.0 (creativecommons.org/licenses/by/4.0): \"Fairheaven LT '80\", \"Fairheaven SW '84\", \"Riverside '88\", \"Kiri '86\", \"Shvan '92\", \"LCT 3000 '95\", \"Conquer '89 Pickup\". Changed for this game: badges and lettering removed or replaced, parts left out, simplified, repainted; the taxi and the patrol car are made from them."],
	["Movement", "Universal Animation Library 1 and 2 by Quaternius and Mesh2Motion (mesh2motion.org), CC0. Standing, sitting and talking: Microsoft Rocketbox, MIT License, as above."],
	["The bag you carry", "\"Handbag\" by RichArtCG (sketchfab.com/RichArtCG), CC BY 4.0 (creativecommons.org/licenses/by/4.0/). Changed for this game: simplified, handles and straps made new, end tabs left out, repainted as canvas."],
	["Sky, street and props", "Poly Haven (polyhaven.com) and ambientCG (ambientcg.com), CC0."],
	["Sound", "Kenney (kenney.nl), CC0. The radio on the steps and the hydrant: made for this game."],
	["Lettering", "League Gothic by The League of Moveable Type and Atkinson Hyperlegible by the Braille Institute, SIL Open Font License 1.1."],
	["The game", "Copyright (c) 2026 TMHSDigital. All rights reserved. The map data and the work of others named here keep their own licenses. Every shop, sign, crew and tag in it is made up."],
	["Code by others", "Where police officers start from: in part by flaviomartil (github.com/flaviomartil), Apache License 2.0 (apache.org/licenses/LICENSE-2.0), changed for this game. The license text comes with the game's files (licenses/LICENSE-APACHE-2.0.txt).\nMade with Godot Engine, Copyright (c) 2014-present Godot Engine contributors, Copyright (c) 2007-2014 Juan Linietsky, Ariel Manzur, MIT License (licenses/LICENSE-Godot.txt)."],
]

var _scroll: ScrollContainer
var _back: Button
var _closed := Callable()

## Shows the page over whatever `host` is; `closed` is called once it is gone again.
static func open(host: Node, closed: Callable) -> CanvasLayer:
	var page: CanvasLayer = load("res://scripts/ui/credits.gd").new()
	page._closed = closed
	host.add_child(page)
	return page

func _ready() -> void:
	layer = 12  # over the title and the pause menu
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("credits")
	var back := ColorRect.new()
	back.color = Color(0.03, 0.03, 0.035, 0.97)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 96
	col.offset_right = -96
	col.offset_top = 36
	col.offset_bottom = -28
	col.add_theme_constant_override("separation", 14)
	add_child(col)
	col.add_child(_line(Strings.t("title_credits").to_upper(), 54, GOLD, Art.display_font()))
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(_scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 3)
	_scroll.add_child(list)
	for e in ENTRIES:
		list.add_child(_line(e[0], 21, GOLD, Art.font(true)))
		var text := _line(e[1], 17, Color(0.9, 0.89, 0.85), Art.font())
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(text)
		var gap := Control.new()
		gap.custom_minimum_size.y = 8
		list.add_child(gap)
	_back = Button.new()
	_back.text = Strings.t("settings_back")
	_back.add_theme_font_size_override("font_size", 24)
	_back.custom_minimum_size = Vector2(220, 0)
	_back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_back.pressed.connect(close)
	col.add_child(_back)
	_back.grab_focus.call_deferred()

static func _line(text: String, size: int, color: Color, font: Font) -> Label:
	var l := Label.new()
	l.text = text
	if font:
		l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

func close() -> void:
	if is_queued_for_deletion():
		return
	queue_free()
	if _closed.is_valid():
		_closed.call()

func _input(event: InputEvent) -> void:
	if is_queued_for_deletion():
		return
	var esc: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE
	var pad: bool = event is InputEventJoypadButton and event.pressed and event.button_index in [JOY_BUTTON_B, JOY_BUTTON_START]
	if esc or pad:
		close()
	elif event.is_action_pressed("ui_down", true):
		_scroll.scroll_vertical += STEP
	elif event.is_action_pressed("ui_up", true):
		_scroll.scroll_vertical -= STEP
	else:
		return
	get_viewport().set_input_as_handled()
