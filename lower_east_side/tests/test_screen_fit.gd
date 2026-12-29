extends RefCounted
## What stands on the screen keeps clear of its neighbors at 1280x720: the title menu and the
## footer, the stash line and the figures around it, a long message and the middle of the screen.
## And the soft shadow under people is drawn after the sidewalk they stand on.

const GROUP := "screen_fit"
const Title := preload("res://scripts/ui/title_screen.gd")
const LONG := "Special order: Fella wants one truck, not any truck. Orange, white stripes, parked where I'm pointing. Get it to Brisk Auto Body without a scratch."

## The red arrows for the police keep off each figure at the bottom right, at the wheel too.
static func _arrows(t: SceneTree, hud: CanvasLayer, screen: Vector2i) -> void:
	hud.speed_label.text = "128 MPH"
	for driving in [false, true]:
		hud.speed_label.visible = driving
		hud.car_bar.visible = driving
		var figures: Array = [hud.health_bar, hud.weapon_label, hud.rep_label] + ([hud.speed_label, hud.car_bar] if driving else [])
		var boxes: Array = hud.taken()
		# taken() has them as one box, so whether they lie on each other is looked at here.
		for i in figures.size():
			for j in i:
				var a: Rect2 = figures[i].get_global_rect()
				var b: Rect2 = figures[j].get_global_rect()
				t._check(a.has_area() and b.has_area() and not a.intersects(b), "the figures at the bottom right keep off each other at %s, %s (%s %s, %s %s)" % [screen, "at the wheel" if driving else "on foot", figures[i].get_class(), a, figures[j].get_class(), b])
		var on := {}
		for k in 720:
			var at: Vector2 = hud.cop_alert.clear_of(hud.cop_alert.edge_point(Vector2(screen), TAU * k / 720.0), Vector2(screen), boxes)
			for c: Control in figures:
				if c.get_global_rect().grow(hud.cop_alert.BIGGEST - 2.0).has_point(at):
					on[c.get_class()] = on.get(c.get_class(), 0) + 1
		t._check(on.is_empty(), "no police arrow on the figures at %s, %s (%s)" % [screen, "at the wheel" if driving else "on foot", on])

## All of it at once, each at its longest: no two touch, none is under the minimap, and none is
## where the player stands.
static func _nothing_lies_on_anything(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var was := t.root.size
	var kept := [gs.job, gs.stash, gs.cash, gs.heat]
	var Jobs := load("res://scripts/catalog/jobs.gd")
	var prompts: Array[String] = []
	for j in Jobs.ALL:
		for l in j.lines.values():
			prompts.append(l)
	prompts.append("E: Collect $12800. Cops too close to lay low\nLevel 2: $3000 (register x1.5, income x1.25). You have $12800\nG: Stash $12800    Hold G: Take out $12800    F: Carjack")
	for screen in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]:
		t.root.size = screen
		var hud: CanvasLayer = load("res://scripts/hud.gd").new()
		t.root.add_child(hud)
		var map := Control.new()  # where ui/minimap.gd is; it needs a whole city to draw
		var side: float = load("res://scripts/ui/minimap.gd").SIZE
		map.position = Vector2(16, screen.y - 16 - side)
		map.size = Vector2(side, side)
		map.add_to_group("on_hud")
		hud.add_child(map)
		var way: Control = load("res://scripts/waypoint.gd").new()
		hud.add_child(way)
		way.set_process(false)
		way.visible = true
		load("res://scripts/ui/fit.gd").say(way._label, "PUT HIS FRIENDS DOWN (2 LEFT), ALL OF THEM  1234 m", 22, way.WIDE)
		hud.cop_alert.set_process(false)
		hud.cop_alert.size = Vector2(screen)
		hud.cop_alert._label.visible = true
		hud._on_stash(12500)
		gs.heat = 95.0
		hud._on_heat(95.0)
		for i in 5:
			hud.show_toast(LONG if i % 2 == 0 else "The fence is asking for a sunglasses case now: double money.")
		for middle in ["milestone", "banner", "two lines", "step"]:
			hud.center_label.visible = false
			hud.milestone_panel.visible = false
			match middle:
				"milestone": hud._raise_milestone({"title": "First business", "desc": "You own a storefront. The register fills while you are out."}, 9.0)
				"banner": hud._raise("PUSH ON YOUR TURF", 9.0)
				"two lines": hud._raise(hud.bust_text(12500), 9.0)
				"step": hud.show_step("Take it to the fence before the police take an interest, and then some")
			hud._process(0.0)
			hud.Fit.say(hud.goal_label, "NEXT  Neighborhood kingpin: $1,234,540 / $2,000,000", 17, hud.column_width())
			hud.job_label.visible = true
			hud.Fit.say(hud.job_label, "GET THE PACKAGE ALL THE WAY TO THE DROP-OFF  10:42", 20, hud.column_width())
			hud._show_tags(Vector2i(10, 10))
			if hud.center_label.visible:
				var on: Rect2 = hud.center_label.get_global_rect()
				t._check(absf(on.get_center().x - screen.x * 0.5) < 2.0 and on.size.x < 760.0 and hud.center_label.get_theme_stylebox("normal").bg_color.a > 0.7,
					"the %s stands on a dark band in the middle at %s (%s)" % [middle, screen, on])
			hud._layout_column()
			for text in prompts:
				hud.set_prompt(text)
				await t.process_frame
				var lines: int = hud.prompt_label.get_line_count()
				t._check(lines <= 3, "a prompt is three lines at most at %s (%d: %s)" % [screen, lines, text])
				var all: Array = hud.taken()
				# The player as the camera behind them has it: about 90 by 200 pixels of 720.
				var k: float = screen.y / 720.0
				all.append(Rect2(screen.x * 0.5 - 45.0 * k, 335.0 * k, 90.0 * k, 195.0 * k))
				for a in all.size():
					t._check(Rect2(Vector2.ZERO, screen).encloses(all[a]), "all of it is on the screen at %s (%s, %s)" % [screen, middle, all[a]])
					for b in a:
						t._check(not all[a].intersects(all[b]), "nothing lies on anything at %s with a %s: %s and %s" % [screen, middle, all[a], all[b]])
				if text != prompts[-1] and middle != "banner":
					break  # every one of them once is enough
		_arrows(t, hud, screen)
		hud.free()
	t.root.size = was
	gs.job = kept[0]
	gs.stash = kept[1]
	gs.cash = kept[2]
	gs.heat = kept[3]

## Of two titles in one line of sight the farther moves aside, but for the one the arrow leads to.
static func _titles_make_way(t: SceneTree) -> void:
	var was := t.root.size
	t.root.size = Vector2i(1280, 720)
	var cam := Camera3D.new()
	t.root.add_child(cam)
	cam.position = Vector3(9000, 2, 0)
	cam.current = true
	var Usable := load("res://scripts/interactable.gd")
	var all := []
	for at in [Vector3(9000, 0, -20), Vector3(9000.5, 0, -40), Vector3(9020, 0, -40)]:
		var i: Area3D = Usable.new()
		t.root.add_child(i)
		i.position = at
		i.setup("FENCE\nbuys stolen goods", Color.WHITE)
		i.make_landmark(4.0)
		all.append(i)
	await t.process_frame
	var signs: Array = load("res://scripts/world/shop_front.gd").materials()
	var over: Label3D = all[0].label
	t._check(mini(over.render_priority, over.outline_render_priority) > signs.map(func(m): return m.render_priority).max(),
		"a title is drawn over a shop sign behind it, its outline too")
	var titles: Node = load("res://scripts/ui/titles.gd").new()
	t.root.add_child(titles)
	titles._process(0.0)
	var moved := all.map(func(i): return absf(i.label.offset.y) > 1.0)
	t._check(moved == [false, true, false], "the one behind makes way, the one beside doesn't (%s)" % [moved])
	var way: Control = load("res://scripts/waypoint.gd").new()
	t.root.add_child(way)
	way.set_process(false)
	way.target_xz = Vector2(9000.5, -40)
	for i in 30:
		titles._process(0.05)
	moved = all.map(func(i): return absf(i.label.offset.y) > 1.0)
	t._check(moved == [true, false, false], "the one the arrow leads to comes first (%s)" % [moved])
	var r := Rect2(100, 100, 50, 20)
	t._check(titles.room_for(r, []) == 0.0 and titles.room_for(r, [Rect2(90, 110, 80, 60)]) < 0.0, "up, where that is nearer")
	t._check(not is_finite(titles.room_for(r, [Rect2(0, 0, 300, 600)])), "and gone where there is no room")
	way.free()
	# A landmark behind a house goes up, over the shops of that house.
	var house := StaticBody3D.new()
	house.add_child(CollisionShape3D.new())
	house.get_child(0).shape = BoxShape3D.new()
	house.get_child(0).shape.size = Vector3(60, 30, 1)
	t.root.add_child(house)
	house.global_position = Vector3(9000, 15, cam.global_position.z - 12.0)
	await t.physics_frame
	await t.physics_frame
	var behind: Label3D = all[1].label
	behind.offset.y = 0.0
	var there: Rect2 = titles.on_screen(cam, behind)
	var higher: float = titles.lift(cam, behind, there)
	var shops := cam.unproject_position(Vector3(behind.global_position.x, titles.OVER_SHOPS, house.global_position.z + 0.5)).y
	t._check(higher < 0.0 and (there.end.y + higher <= shops + 12.0 or there.position.y + higher <= titles.FROM_TOP + 0.1), "a landmark behind a house is over its shops, not among them (%.0f px up)" % higher)
	house.free()
	await t.physics_frame
	await t.physics_frame
	t._check(titles.lift(cam, behind, there) == 0.0, "and stays put with nothing in between")
	titles.free()
	cam.free()
	for i in all:
		i.free()
	t.root.size = was

## The map's controls and credit stand on a band of their own, all of it on the screen, where no
## name is written; and a prompt is away while the game is paused (#140).
static func _map_lines(t: SceneTree) -> void:
	var was := t.root.size
	for screen in [Vector2i(1280, 720), Vector2i(1024, 768), Vector2i(1720, 720)]:
		t.root.size = screen
		var map: CanvasLayer = load("res://scripts/ui/map_screen.gd").new()
		t.root.add_child(map)
		map.set_process(false)
		map._hint.text = map.hint()
		map.visible = true
		await t.process_frame
		await t.process_frame
		map._keep_clear()
		var all := Rect2(Vector2.ZERO, Vector2(screen))
		var band: Rect2 = map.band.get_global_rect()
		var lines: Array = map.band.get_child(0).get_children()
		t._check(lines.size() == 2 and all.encloses(band) and lines.all(func(l): return band.encloses(l.get_global_rect())), "the controls and the credit are on the band at %s, and it is on the screen (%s)" % [screen, band])
		t._check(is_equal_approx(band.size.x, screen.x) and band.size.y < 100.0, "it goes right across and takes little of the map (%s)" % band.size)
		t._check(lines[0].get_line_count() * lines[0].get_line_height() <= lines[0].size.y + 1.0, "every line of the controls shows (%d)" % lines[0].get_line_count())
		t._check(map.view.covered.has(band) and map.view.covered.has(map.legend.get_global_rect()) and not band.intersects(map.legend.get_global_rect()), "no name goes under the band or the key, and they keep apart")
		map.free()
	t.root.size = was
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	t.root.add_child(hud)
	hud.set_prompt("G: Stash $26900")
	t.paused = true
	var hidden: bool = not hud.prompt_label.visible
	t.paused = false
	t._check(hidden and hud.prompt_label.visible, "a prompt is away while the game is paused, and back after")
	hud.free()

static func run(t: SceneTree) -> void:
	await _map_lines(t)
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

	await _nothing_lies_on_anything(t)
	await _titles_make_way(t)

	var shadow: MeshInstance3D = Art.contact_shadow()
	t._check(load("res://scripts/city_builder.gd").UNDERFOOT + 1 < shadow.mesh.material.render_priority, "the sidewalk and the paths are drawn before the shadows on them")
	shadow.free()
	t._finished.append(GROUP)
