extends "res://scripts/npc/fighter.gd"
## Beat cop: a fighter (npc/fighter.gd) on the police side. While you're Wanted or
## worse it comes for you, swinging a baton; in a Manhunt (heat level 4, reached by
## hitting, shooting or downing a cop) it draws a handgun instead. Stay within reach
## of one too long while Wanted and you're busted (GameState.bust). Below Wanted it
## stands about and does nothing to you, unless you hit it, which is a Manhunt at once.
## Knocked out, it gets up after a while and, if the heat is still on, comes again.

const SPEED := 6.0  # runs a touch faster than a rival, as fast as the player jogs
const CATCH_DIST := 1.8
const CATCH_TIME := 1.2
const HOSTILE_LEVEL := 2  # Wanted: the level from which cops come for you
const ARMED_LEVEL := 4  # Manhunt: the level at which cops draw handguns
const POLICE := "police"
const UNIFORM := {"Azul": Color(0.07, 0.1, 0.24), "Blanco": Color(0.85, 0.72, 0.3), "Negro": Color(0.04, 0.04, 0.06)}

var _catch := 0.0
var _stuck_t := 0.0
var _stuck_from := Vector3.ZERO
var _hat: Node3D
var _head: BoneAttachment3D

## A cop's weapons at a heat level: a baton always, and a handgun only in a Manhunt.
static func loadout_for(level: int) -> Dictionary:
	return {"melee": "baton", "gun": "handgun" if level >= ARMED_LEVEL else ""}

## How far this cop is through an arrest, 0 to 1; the HUD shows it (#62).
func catch_progress() -> float:
	return clampf(_catch / CATCH_TIME, 0.0, 1.0)

## Sets how far through an arrest this cop is, 0 to 1: for the cop_alert pose and tests,
## which need the warning on screen without waiting for a real chase.
func set_catch_fraction(f: float) -> void:
	_catch = clampf(f, 0.0, 1.0) * CATCH_TIME

func _ready() -> void:
	crew = POLICE
	tints = UNIFORM
	run_speed = SPEED
	var level := GameState.heat_level()
	loadout = loadout_for(level)
	hostile_to_player = level >= HOSTILE_LEVEL
	add_to_group("cops")
	super._ready()
	if hostile_to_player:
		_enter(State.FIGHT)
	_make_hat()

func _make_hat() -> void:
	# Peaked cap that rides on the head bone, so it bobs with the run cycle.
	_hat = Node3D.new()
	_hat.top_level = true
	var navy := StandardMaterial3D.new()
	navy.albedo_color = Color(0.05, 0.06, 0.12)
	navy.roughness = 0.7
	var crown := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.135
	cm.bottom_radius = 0.115
	cm.height = 0.09
	cm.material = navy
	crown.mesh = cm
	crown.position.y = 0.045
	_hat.add_child(crown)
	var band := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.118
	bm.bottom_radius = 0.118
	bm.height = 0.025
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(0.8, 0.66, 0.25)
	gold.metallic = 0.6
	gold.roughness = 0.4
	bm.material = gold
	band.mesh = bm
	band.position.y = 0.013
	_hat.add_child(band)
	var peak := MeshInstance3D.new()
	var pk := BoxMesh.new()
	pk.size = Vector3(0.17, 0.012, 0.09)
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.02, 0.02, 0.02)
	black.roughness = 0.2
	pk.material = black
	peak.mesh = pk
	peak.position = Vector3(0, 0.005, 0.15)
	peak.rotation.x = 0.25
	_hat.add_child(peak)
	add_child(_hat)
	_hat.visible = false
	if _model:
		var sk := _model.find_children("*", "Skeleton3D", true, false)
		if not sk.is_empty():
			var skel := sk[0] as Skeleton3D
			if skel.find_bone("head") >= 0:
				_head = BoneAttachment3D.new()
				_head.bone_name = "head"
				skel.add_child(_head)
				_hat.visible = true

func _process(_delta: float) -> void:
	# The head bone sits at the base of the skull; the cap sits just above it.
	if _head and _hat.visible:
		_hat.global_position = _head.global_position + Vector3.UP * 0.07
		_hat.global_rotation = Vector3(0, rotation.y, 0)

## The fighter's tick, then the arrest: within CATCH_DIST of a standing player for
## CATCH_TIME while Wanted is a bust. Also gives up a chase it is wedged out of.
func step(delta: float) -> void:
	super.step(delta)
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var t := _target()
	if state == State.DOWN or t == null:
		_catch = 0.0
		return
	var dist := _flat_dist(t)
	# Only a cop on an active chase can make an arrest; after a bust heat is 0.
	if dist < CATCH_DIST and GameState.heat_level() >= HOSTILE_LEVEL and not staggered and not _is_down(t):
		_catch += delta
		if _catch >= CATCH_TIME:
			_catch = 0.0
			GameState.bust()
	else:
		_catch = maxf(_catch - delta, 0.0)
	# Give up if wedged somewhere far off; the director sends a fresh cop.
	if state != State.FIGHT:
		_stuck_t = 0.0
		_stuck_from = global_position
		return
	_stuck_t += delta
	if _stuck_t > 5.0:
		if global_position.distance_to(_stuck_from) < 2.0 and dist > 12.0:
			queue_free()
			return
		_stuck_t = 0.0
		_stuck_from = global_position

## Before each look: cops follow the heat. Wanted or worse, they are hostile and on the
## chase (the radio tells them where you are, so they don't lose you behind a corner);
## below it they stand down. A Manhunt puts a handgun in their hands; when it ends
## they holster it.
func think() -> void:
	var level := GameState.heat_level()
	var hot := level >= HOSTILE_LEVEL
	hostile_to_player = hot
	_arm(level)
	if hot:
		_unseen_t = 0.0
		if state in [State.IDLE, State.ALERT, State.THREATEN] or (state == State.FLEE and _leaving):
			_leaving = false
			_enter(State.FIGHT)
	super.think()

func _arm(level: int) -> void:
	var want: String = loadout_for(level).gun
	if String(loadout.get("gun", "")) == want:
		return
	loadout = {"melee": loadout.get("melee", "baton"), "gun": want}
	_aim_t = -1.0
	_reload_t = 0.0
	_rounds = int(WeaponCatalog.by_id(want).get("mag", 0))

## Hit by the player (fist, baton-swing, bat or bullet): assaulting an officer, a
## Manhunt at once. Then the fighter's own reaction.
func _on_hurt(amount: float, kind: int, source: Node) -> void:
	if source != null and is_instance_valid(source) and source.is_in_group("player"):
		GameState.add_heat_event(&"assault_cop")
	super._on_hurt(amount, kind, source)

## Downed by the player: a knockout is assaulting an officer, a killing is the worst
## heat there is.
func _downed_by_player(outcome: StringName) -> void:
	GameState.add_heat_event(&"kill_cop" if outcome == &"killed" else &"assault_cop")

## Comes round from a knockout and, if the heat is still on, back into the chase.
func _get_up() -> void:
	super._get_up()
	_catch = 0.0
	if GameState.heat_level() >= HOSTILE_LEVEL:
		_leaving = false
		hostile_to_player = true
		_enter(State.FIGHT)
