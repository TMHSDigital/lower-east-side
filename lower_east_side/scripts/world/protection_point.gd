extends Interactable
## A zone's protection point: once the zone is yours (world/turf.gd), the shops on its
## blocks pay in here, $15 every 10 s up to $300, like a business register. Collecting
## it puts the money in the cash on you. world/pushes.gd makes one for each zone you
## hold and takes it away when the zone is lost. The money waiting lives in
## GameState.protection, so it saves.

const Controls := preload("res://scripts/controls.gd")

const INCOME := 15  # dollars per tick
const TICK := 10.0  # seconds
const CAP := 300  # what it holds before it stops filling

var zone_id := ""
## The street the point is on, for its title ("" if unknown).
var street := ""
var _t := 0.0
var _full_told := false

## The dollars waiting here (GameState.protection, so a continued run finds them).
var register: int:
	get:
		return int(GameState.protection.get(zone_id, 0))
	set(v):
		GameState.protection[zone_id] = clampi(v, 0, CAP)

func _ready() -> void:
	setup(_title(), Color(0.12, 0.62, 0.58), Vector3(0.5, 1.1, 0.5))
	marker.mesh.material.albedo_color = Color(0.85, 0.7, 0.2)
	make_landmark(2.8, Color(0.95, 0.85, 0.55))
	set_landmark(false)
	add_to_group("protection_points")
	_refresh()

func prompt(_player) -> String:
	if register <= 0:
		return "Protection: nothing yet. The blocks pay $%d every %d s." % [INCOME, int(TICK)]
	return "%s: Collect $%d protection" % [Controls.use_key(), register]

func use(_player) -> void:
	var amt := register
	if amt <= 0:
		return
	register = 0
	_full_told = false
	GameState.add_cash(amt, "protection")
	_refresh()

## Runs the point's clock forward: $INCOME every TICK seconds up to CAP. _process
## calls it; tests call it directly.
func fill(delta: float) -> void:
	_t += delta
	while _t >= TICK:
		_t -= TICK
		register = mini(register + INCOME, CAP)
		if register >= CAP and not _full_told:
			_full_told = true
			GameState.toast.emit("Protection on %s is full ($%d). Go collect." % [street if street != "" else "your blocks", CAP])
	_refresh()

func _process(delta: float) -> void:
	fill(delta)

func _title() -> String:
	return "PROTECTION\n$%d" % register

var _shown := -1

func _refresh() -> void:
	if label == null or register == _shown:
		return
	_shown = register
	label.text = _title()
	# Worth walking to once it is near full: then the title reads from afar.
	set_landmark(register >= CAP)
