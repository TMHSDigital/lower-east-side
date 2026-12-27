extends Node3D
## A gun dropped by a downed rival (fighter.gd: an armed crew member or job enemy; cops
## never drop theirs). Walk within REACH on foot and it's picked up: the gun itself if you
## don't have one (a full magazine, as a bought one comes), plus a magazine of spare
## rounds, capped at what you can carry. It lies there LIFETIME seconds, then is gone;
## one you can't take anything from (rounds full) stays until then.

const Held := preload("res://scripts/held.gd")
const WeaponCatalog := preload("res://scripts/catalog/weapons.gd")

const REACH := 1.5  # metres, on the ground
const LIFETIME := 60.0

var gun := "handgun"
var age := 0.0

func _ready() -> void:
	add_to_group("gun_pickups")
	var mi := MeshInstance3D.new()
	mi.mesh = Held.mesh(gun)
	mi.position.y = 0.02
	mi.rotation = Vector3(0, 0.6, PI * 0.5)  # lying on its side
	add_child(mi)
	var l := Label3D.new()
	l.text = String(WeaponCatalog.by_id(gun).get("name", "GUN"))
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 32
	l.pixel_size = 0.006
	l.outline_size = 8
	l.no_depth_test = true  # ui/titles.gd hides it behind buildings, as in interactable.gd
	l.add_to_group("titles")
	l.position.y = 0.5
	l.visibility_range_end = 25.0
	add_child(l)

func _physics_process(delta: float) -> void:
	var p := get_tree().get_first_node_in_group("player") as Node3D
	step(delta, p)

## One tick: ages the pickup and lets a player on foot within REACH take it. Public so
## tests step it without physics.
func step(delta: float, player: Node3D) -> void:
	age += delta
	if age >= LIFETIME:
		queue_free()
		return
	if not can_take(player):
		return
	var d := Vector2(player.global_position.x - global_position.x, player.global_position.z - global_position.z)
	if d.length() > REACH:
		return
	if take(player.inventory) != "":
		queue_free()

## Only a player who is up, free to move and on foot picks it up: never one lying down
## (knocked out or killed: their weapons were just stripped), frozen or at the wheel.
static func can_take(player) -> bool:
	if player == null or not ("inventory" in player):
		return false
	if player.get("vehicle") != null or player.get("frozen") == true:
		return false
	var h = player.get("health")
	return h == null or not h.is_down()

## Gives the inventory what this pickup holds. Returns a toast line, or "" when it had
## nothing to give (the gun held and its rounds full): then it stays where it is.
func take(inv) -> String:
	var w := WeaponCatalog.by_id(gun)
	var mag := int(w.get("mag", 0))
	var line := ""
	if inv.gun != gun:
		var was: String = inv.current
		inv.give(gun)  # comes with a full magazine, and into your hand...
		if was != "fists":
			inv.current = was  # ...unless you had something better than fists out
			inv.changed.emit()
		line = "Picked up a %s." % String(w.name).to_lower()
	var rounds: int = inv.add_ammo(gun, mag)
	if line == "" and rounds <= 0:
		return ""
	if line == "":
		line = "Picked up %d rounds." % rounds
	if is_inside_tree():
		GameState.toast.emit(line)
	return line
