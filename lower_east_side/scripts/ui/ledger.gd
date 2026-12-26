extends VBoxContainer
## The ledger: the pause menu's second tab. What you own and what it makes: each
## business you own (its level, income a minute after upkeep, what waits in its register
## and any upkeep it owes), each
## zone you hold (its control, and any push on it with the time left), the protection
## money waiting, and the totals. The rows come from two static functions, snapshot()
## (reads the game) and rows() (pure: turns a snapshot into text), so tests check the
## rows without building any UI.

const BusinessCatalog := preload("res://scripts/catalog/businesses.gd")
const ProtectionPoint := preload("res://scripts/world/protection_point.gd")

const NOTHING_OWNED := "You own nothing yet. Buy the bodega to start your empire."
const NO_BUSINESS := "No businesses yet."
const NO_TURF := "You hold no turf yet."
const OWED := "  Upkeep owed"
## Column widths in pixels: name, then three values. Fits the pause panel's 592 px.
const WIDTHS := [220, 80, 140, 152]
const TITLE_COLOR := Color(1, 0.9, 0.6)  # the pause menu's title colour
const HEAD_COLOR := Color(0.65, 0.65, 0.62)
const ROW_COLOR := Color(0.92, 0.92, 0.88)
const MONEY_COLOR := Color(0.55, 0.95, 0.55)  # the HUD's cash colour
const ALERT_COLOR := Color(1.0, 0.45, 0.3)

## What the ledger shows, read from the game: {businesses: [{id, name, level, per_min,
## (after upkeep), register, cap, owed}], zones: [{id, name, control, push_left (-1 when quiet)}],
## protection (dollars waiting), protection_per_min, cash, stash}.
static func snapshot(tree: SceneTree) -> Dictionary:
	var biz: Array = []
	for b in tree.get_nodes_in_group("businesses"):
		if b.owned and b.id != "":
			biz.append({"id": b.id, "name": b.business_name, "level": b.level, "per_min": b.income_per_minute(),
				"register": b.register, "cap": b.register_cap, "owed": b.upkeep_owed(), "order": int(BusinessCatalog.by_id(b.id).get("order", 99))})
	biz.sort_custom(func(a, b): return a.order < b.order)
	var pushes := tree.get_first_node_in_group("pushes")
	var zones: Array = []
	var waiting := 0
	for id in GameState.turf:
		var st = GameState.turf[id]
		if typeof(st) != TYPE_DICTIONARY or String(st.get("owner", "")) != "player":
			continue
		var push_left := -1.0
		var street := ""
		var corner := ""
		var at_x := 0.0
		if pushes != null:
			if String(pushes.active.get("zone", "")) == id:
				push_left = pushes.time_left()
			var point = pushes.points.get(id)
			if point != null and is_instance_valid(point):
				street = point.street
				corner = point.corner
				at_x = point.position.x
		zones.append({"id": id, "name": street, "corner": corner, "x": at_x, "control": float(st.get("control", 0.0)), "push_left": push_left})
		waiting += int(GameState.protection.get(id, 0))
	zones.sort_custom(func(a, b): return a.id.naturalnocasecmp_to(b.id) < 0)
	return {"businesses": biz, "zones": zones, "protection": waiting,
		"protection_per_min": roundi(zones.size() * ProtectionPoint.rate_for(zones.size())),
		"cash": GameState.cash, "stash": GameState.stash}

## What a zone is called: its street, with the next corner when two of them are on one street,
## and east or west when even that is the same.
static func zone_name(z: Dictionary, zones: Array) -> String:
	if String(z.name) == "":
		return "A block"
	var same := zones.filter(func(o): return o.id != z.id and o.name == z.name)
	if same.is_empty() or String(z.get("corner", "")) == "":
		return z.name
	var out := "%s at %s" % [z.name, z.corner]
	var twin := same.filter(func(o): return o.corner == z.corner)
	if not twin.is_empty():
		out += ", east" if z.x > twin[0].x else ", west"
	return out

## The ledger's rows from a snapshot, top to bottom. Each row is {kind, cells}: kind
## &"title" (a section), &"head" (column names), &"row", &"owed" (what the business above
## owes), &"note" (a plain line) or
## &"total"; cells are its texts, the first the name column. A zone's push cell is
## "none" or the time left ("1:06 left").
static func rows(snap: Dictionary) -> Array:
	var out: Array = []
	var biz: Array = snap.get("businesses", [])
	var zones: Array = snap.get("zones", [])
	if biz.is_empty() and zones.is_empty():
		out.append({"kind": &"note", "cells": [NOTHING_OWNED]})
	else:
		out.append({"kind": &"title", "cells": ["Businesses"]})
		if biz.is_empty():
			out.append({"kind": &"note", "cells": [NO_BUSINESS]})
		else:
			out.append({"kind": &"head", "cells": ["", "Level", "After upkeep", "Register"]})
			for b in biz:
				out.append({"kind": &"row", "cells": [String(b.name).capitalize(), "%d of %d" % [b.level, BusinessCatalog.MAX_LEVEL],
					"$%d/min" % b.per_min, "$%d of $%d" % [b.register, b.cap]]})
				if int(b.get("owed", 0)) > 0:
					out.append({"kind": &"owed", "cells": [OWED, "", "", "$%d" % int(b.owed)]})
		out.append({"kind": &"title", "cells": ["Turf"]})
		if zones.is_empty():
			out.append({"kind": &"note", "cells": [NO_TURF]})
		else:
			out.append({"kind": &"head", "cells": ["", "Control", "Push", ""]})
			for z in zones:
				var name := zone_name(z, zones)
				var push := "none"
				if float(z.push_left) >= 0.0:
					push = "%s left" % clock(float(z.push_left))
				out.append({"kind": &"row", "cells": [name, "%d" % roundi(float(z.control)), push, ""]})
			out.append({"kind": &"row", "cells": ["Protection waiting", "", "", "$%d" % int(snap.get("protection", 0))]})
	out.append({"kind": &"title", "cells": ["Totals"]})
	out.append({"kind": &"total", "cells": ["Cash on you", "", "", "$%d" % int(snap.get("cash", 0))]})
	out.append({"kind": &"total", "cells": ["Stash", "", "", "$%d" % int(snap.get("stash", 0))]})
	out.append({"kind": &"total", "cells": ["Income after upkeep", "", "", "$%d/min" % income_per_minute(snap)]})
	return out

## Everything you own makes, a minute, after upkeep: the businesses at their levels plus protection.
static func income_per_minute(snap: Dictionary) -> int:
	var n := int(snap.get("protection_per_min", 0))
	for b in snap.get("businesses", []):
		n += int(b.per_min)
	return n

## Seconds as m:ss.
static func clock(secs: float) -> String:
	var s := maxi(ceili(secs), 0)
	return "%d:%02d" % [s / 60, s % 60]

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

## Rebuilds the rows from the game as it is now (the pause menu calls it on showing).
func refresh() -> void:
	show_rows(rows(snapshot(get_tree())) if is_inside_tree() else rows({}))

## Puts `list` (from rows()) on screen, replacing what was there.
func show_rows(list: Array) -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	for r in list:
		add_child(_row(r))

func _row(r: Dictionary) -> Control:
	var cells: Array = r.cells
	var kind: StringName = r.kind
	if kind == &"title" or kind == &"note":
		var l := _cell(String(cells[0]), 22 if kind == &"title" else 18, TITLE_COLOR if kind == &"title" else ROW_COLOR)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(592, 0)
		if kind == &"title":
			l.custom_minimum_size.y = 34  # a little air above each section
			l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		return l
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 0)
	for i in WIDTHS.size():
		var text := String(cells[i]) if i < cells.size() else ""
		var color := HEAD_COLOR if kind == &"head" else ROW_COLOR
		if i > 0 and text.begins_with("$"):
			color = MONEY_COLOR
		if (kind == &"row" and i == 2 and text.ends_with(" left")) or kind == &"owed":
			color = ALERT_COLOR
		var l := _cell(text, 16 if kind == &"head" else 18, color)
		l.custom_minimum_size = Vector2(WIDTHS[i], 0)
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if i > 0:
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		line.add_child(l)
	return line

static func _cell(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
