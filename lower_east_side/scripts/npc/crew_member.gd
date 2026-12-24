extends "res://scripts/npc/fighter.gd"
## A rival crew's corner guy: a fighter (npc/fighter.gd) in the crew's teal,
## standing on a corner of one of its zones. turf.gd spawns and recycles them and
## decides, on a timer, whether they are hostile to the player (crews.gd's rule: the
## crew is hostile and you are in this guy's zone, or the crew was provoked). Hurting
## one provokes the whole crew for good; putting one down in its zone is a turf fight
## won, and moves the zone's control toward you.

const CrewCatalog := preload("res://scripts/catalog/crews.gd")

## The zone (zones.gd id) this guy stands in.
var zone_id := ""
## turf.gd, to credit a downing to the zone; null in tests that make one bare.
var turf: Node

var _credited := false  # his downing has counted toward the zone: once per guy, however often he gets up

## Sets the crew, its colours and the guy's weapons before he enters the tree.
func setup(crew_id: String, zone: String, weapons: Dictionary) -> void:
	crew = crew_id
	zone_id = zone
	loadout = weapons
	var c := CrewCatalog.by_id(crew_id)
	if not c.is_empty():
		tints = c.tint

func _ready() -> void:
	add_to_group("crew_members")
	if figure == "":  # everyone on a corner somebody else, as far as there are enough of them
		var about := get_tree().get_nodes_in_group("crew_members").size()
		figure = Crowd.CREW[(about + hash(zone_id)) % Crowd.CREW.size()]
	super._ready()

## A guy idling on his corner, standing still, only keeps looking (a few times a
## second, no rays unless hostile): no physics move each frame. Anything that wakes
## him (hostility from turf.gd, a gunshot, a blow) ends the rest at once.
func step(delta: float) -> void:
	if _resting():
		_think_t -= delta
		if _think_t > 0.0:
			return
		_think_t = maxf(_think_t + THINK_EVERY, 0.0)
		think()
		if _resting():
			return
	super.step(delta)

func _resting() -> bool:
	return state == State.IDLE and not hostile_to_player and _move == Vector3.ZERO and not staggered \
		and _hold_t <= 0.0 and is_on_floor() and Vector2(velocity.x, velocity.z).length() < 0.05

## Called by turf.gd when the zone is lost to the player: he walks off and is gone.
func walk_off() -> void:
	if state == State.DOWN:
		return
	hostile_to_player = false
	_leaving = true
	_enter(State.FLEE)

## True while standing and not on his way out: a guy turf.gd still counts as holding
## the corner.
func holding() -> bool:
	return state != State.DOWN and not _leaving

## Cast shadows only near the player, so a full corner of guys in the distance costs
## no shadow passes.
func set_shadows(on: bool) -> void:
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _model:
		for mi in _model.find_children("*", "MeshInstance3D", true, false):
			if mi.name != "ContactShadow":
				(mi as MeshInstance3D).cast_shadow = mode

func _on_hurt(amount: float, kind: int, source: Node) -> void:
	if source != null and is_instance_valid(source) and source.is_in_group("player"):
		CrewCatalog.provoke(crew)
	super._on_hurt(amount, kind, source)

func _downed_by_player(outcome: StringName) -> void:
	super._downed_by_player(outcome)
	if not _credited and turf != null and is_instance_valid(turf):
		_credited = true
		turf.corner_down(zone_id)
