extends RefCounted
## What stands where the player works, buys and talks (scripts/world/things.gd): all of it there,
## small enough, credited, the right size for who sits on it, and clear of the ways in.

const GROUP := "places_things"
const Things := preload("res://scripts/world/things.gd")
const Stoop := preload("res://scripts/world/stoop.gd")
const Business := preload("res://scripts/business.gd")
const StreetDice := preload("res://scripts/street_dice.gd")
const KB := {"places.glb": 2700, "places.webp": 420, "places_n.webp": 120, "places_arm.webp": 120}
const MOST := {"truck": 2500, "chair": 1800, "stool": 1100, "boombox": 2700, "board": 1000, "wrench": 1000, "fruit_stand": 14500, "door": 700,
	"table": 800, "urn": 1200, "coffee_card": 20, "crate": 1000, "cup": 250, "mat": 200, "cash": 200, "brown_bag": 500, "card_queen": 20,
	"card_ten": 20, "awning": 400, "awning_frame": 250, "sign_board": 60, "sign_frame": 900}

static func run(t: SceneTree) -> void:
	_files(t)
	_sizes(t)
	_clear(t)
	t._finished.append(GROUP)

static func _files(t: SceneTree) -> void:
	var credits := FileAccess.get_file_as_string("res://assets/CREDITS.md")
	for f: String in KB:
		var path := Things.DIR + f
		t._check(ResourceLoader.exists(path), "%s is there" % path)
		t._check(FileAccess.get_file_as_bytes(path).size() < KB[f] * 1024, "%s is under %d KB" % [f, KB[f]])
		t._check(("places/" + f) in credits, "%s has its source and license in CREDITS.md" % f)
	for of: String in MOST:
		var m := Things.mesh(of)
		t._check(m != null, "there is a %s" % of)
		if m:
			var n := m.get_faces().size() / 3
			t._check(n > 0 and n <= MOST[of], "the %s has at most %d triangles (%d)" % [of, MOST[of], n])
	t._check(Things.look() == Things.look() and Things.look(Color.RED) != Things.look(), "pieces of one color share a material")

static func _size(n: Node3D) -> AABB:
	return Art._aabb(n, n.transform.affine_inverse())

static func _sizes(t: SceneTree) -> void:
	for of in ["truck", "chair", "stool", "boombox", "board", "fruit_stand", "door", "table", "crate", "brown_bag", "mat"]:
		var b := Things.mesh(of).get_aabb()
		t._check(absf(b.position.y) < 0.02, "the %s stands on the ground (%.3f)" % [of, b.position.y])
	t._check(absf(Things.mesh("crate").get_aabb().size.y - Stoop.CRATE.y) < 0.01, "a crate is as high as who sits on it needs")
	var top := 0.0  # of the chair's seat, where a sitter's weight is
	for v in Things.mesh("chair").get_faces():
		if absf(v.x) < 0.12 and v.z > -0.05 and v.z < 0.1:
			top = maxf(top, v.y)
	t._check(absf(top - 0.44) < 0.03, "and so is the chair's seat (%.3f)" % top)
	t._check(absf(Things.mesh("table").get_aabb().end.y - 0.742) < 0.01, "the cards lie on the table, not over it")
	var cup := Things.mesh("cup").get_aabb()
	t._check(absf(cup.get_center().y) < 0.002 and absf(cup.size.y - 0.1) < 0.002, "a cup sits in the hand by its middle")

static func _clear(t: SceneTree) -> void:
	# The storefront keeps within what business.gd tells the walkers it covers.
	var front := Art.bodega_front("DELI")
	front.position.z = -0.4
	t.root.add_child(front)
	var signs := 0
	for c in front.get_children():
		if c is Label3D:
			signs += 1
			t._check(c.text == "DELI", "the sign has the shop's name")
			continue
		var b := Art._aabb(c, Transform3D(Basis(), front.position))
		t._check(b.position.z > Business.FRONT_WALL - 0.01, "%s isn't in the wall (%.2f)" % [c.name, b.position.z])
		t._check(b.position.y > 2.05 or (b.end.z <= Business.STAND_REACH + 0.02 and absf(b.position.x) <= Business.FRONT_WIDTH * 0.5), "%s is overhead or within the front (%.2f)" % [c.name, b.end.z])
		if c.name == "FruitStand":
			t._check(b.position.x > -0.25, "the fruit stand leaves the door free (%.2f)" % b.position.x)
	t._check(signs == 1, "one sign, for the level's color")
	front.free()
	var board := Art.sidewalk_board("SLICE $1")
	t._check(0.9 + _size(board.get_child(0)).end.z <= Business.BOARD_REACH + 0.01, "the board is within its reach")
	board.free()
	# Dice: room to kneel, to throw and for the shooter beside the steps.
	var dice := Art.stoop_dice()
	t.root.add_child(dice)
	var steps: Node3D = dice.get_node("Stoop")
	var s := Art._aabb(steps, Transform3D())
	t._check(s.position.z > -2.15 and s.position.z < -1.95, "the steps come out of the wall (%.2f)" % s.position.z)
	t._check(s.end.z < StreetDice.KNEEL_AT.z - 0.3 and s.end.z < StreetDice.DICE_AT.z - 0.2, "the steps end before the dice (%.2f)" % s.end.z)
	t._check(Stoop.NARROW_WIDE * 0.5 < 0.9, "and beside the shooter")
	var solid: CollisionShape3D = steps.find_children("*", "CollisionShape3D", true, false)[0]
	t._check(steps.position.z + solid.position.z + (solid.shape as BoxShape3D).size.z * 0.5 < StreetDice.KNEEL_AT.z - 0.45, "the steps are solid, with room to kneel in front of them")
	dice.free()
