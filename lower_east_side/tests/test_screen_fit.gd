extends RefCounted
## What stands on the screen keeps clear of its neighbors at 1280x720: the title menu and the
## footer, the stash line and the figures around it, a long message and the middle of the screen.
## And the soft shadow under people is drawn after the sidewalk they stand on.

const GROUP := "screen_fit"
const Title := preload("res://scripts/ui/title_screen.gd")
const LONG := "Special order: Fella wants one truck, not any truck. Orange, white stripes, parked where I'm pointing. Get it to Brisk Auto Body without a scratch."

static func run(t: SceneTree) -> void:
	for height in [720.0, 900.0]:
		for with in ["save", "unreadable", "notice"]:
			var title: CanvasLayer = Title.new()
			t.root.add_child(title)
			title.set_ready(true)
			title.set_save(true, "$1,540 on you   $800 stashed\nRep level 2   2 businesses   1 block\n34 min played")
			if with == "unreadable":
				title.set_unreadable(true)
			elif with == "notice":
				title.set_notice("One line\nand another\nand a third")
			title.fit_to(height)
			var bottom: float = title._column.position.y + title._column.get_combined_minimum_size().y
			t._check(bottom <= height - 96.0, "the title's menu ends over the footer at %d, %s (%.0f)" % [height, with, bottom])
			title.free()

	var gs: Node = t.root.get_node("GameState")
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	t.root.add_child(hud)
	var digits: float = hud.cash_label.offset_top + load("res://scripts/art.gd").display_font().get_ascent(56)
	var bar_before: float = hud.heat_bar.offset_top
	hud._on_stash(12500)
	t._check(hud.stash_label.offset_top + 4.0 >= digits, "the stash line starts below the cash digits (%.0f, digits end %.0f)" % [hud.stash_label.offset_top, digits])
	t._check(hud.heat_bar.offset_top >= hud.stash_label.offset_bottom, "and ends above the heat bar (%.0f, %.0f)" % [hud.stash_label.offset_bottom, hud.heat_bar.offset_top])
	t._check(hud.heat_label.offset_top >= hud.heat_bar.offset_bottom, "the heat label stays below its bar")
	hud._on_stash(0)
	t._check(hud.heat_bar.offset_top == bar_before and not hud.stash_label.visible, "with nothing stashed the heat bar goes back up")
	hud._on_stash(gs.stash)

	hud.show_toast(LONG)
	var long: Label = hud.toast_box.get_child(-1)
	t._check(long.get_combined_minimum_size().x <= hud.TOAST_W + 1.0 and long.autowrap_mode != TextServer.AUTOWRAP_OFF,
		"a long message goes on in the next line (%.0f px wide)" % long.get_combined_minimum_size().x)
	hud.show_toast("Short one.")
	t._check(hud.toast_box.get_child(-1).autowrap_mode == TextServer.AUTOWRAP_OFF, "a short one keeps its own width")
	hud.free()

	var shadow: MeshInstance3D = Art.contact_shadow()
	t._check(load("res://scripts/city_builder.gd").UNDERFOOT + 1 < shadow.mesh.material.render_priority, "the sidewalk and the paths are drawn before the shadows on them")
	shadow.free()
	t._finished.append(GROUP)
