extends Interactable
## A zone's protection point: once the zone is yours (world/turf.gd), the shops on its
## blocks pay in here, rate_for() dollars a minute up to CAP, like a business register.
## All your zones together never pay more than MOST. Collecting it puts the money in the
## cash on you. world/pushes.gd makes one for each zone you
## hold and takes it away when the zone is lost. The money waiting lives in
## GameState.protection, so it saves.

const Controls := preload("res://scripts/controls.gd")

const PER_ZONE := 6.0  # dollars a minute from one zone...
const MOST := 70.0  # ...and from all of them together
const CAP := 60  # what it holds before it stops filling

var zone_id := ""
## The street the point is on, for its title ("" if unknown).
var street := ""
var corner := ""  # the street that crosses it nearest
## How many zones you hold, which share MOST; pushes.gd keeps it right.
var zones_held := 1
var _part := 0.0  # the part of a dollar paid in so far
var _full_told := false

## The dollars waiting here (GameState.protection, so a continued run finds them).
var register: int:
	get:
		return int(GameState.protection.get(zone_id, 0))
	set(v):
		GameState.protection[zone_id] = maxi(v, 0)

## Dollars a minute each zone pays when you hold `held` of them.
static func rate_for(held: int) -> float:
	return minf(PER_ZONE, MOST / maxi(held, 1))

func _ready() -> void:
	setup(_title(), Color(0.12, 0.62, 0.58), Vector3(0.5, 1.1, 0.5))
	marker.mesh.material.albedo_color = Color(0.85, 0.7, 0.2)
	make_landmark(2.8, Color(0.95, 0.85, 0.55))
	set_landmark(false)
	add_to_group("protection_points")
	_refresh()

func prompt(_player) -> String:
	if register <= 0:
		return "Protection: nothing yet. These blocks pay about $%d a minute." % roundi(rate_for(zones_held))
	return "%s: Collect $%d protection" % [Controls.use_key(), register]

func use(_player) -> void:
	var amt := register
	if amt <= 0:
		return
	register = 0
	_full_told = false
	GameState.add_cash(amt, "protection")
	_refresh()

## Pays in `delta` seconds' worth, in whole dollars, up to CAP; the part of a dollar left
## over waits for the next call. A point already past CAP (an old save's) keeps what it
## has. _process calls it; tests call it directly.
func fill(delta: float) -> void:
	if register < CAP:
		_part += rate_for(zones_held) * delta / 60.0
		var whole := floori(_part + 0.000001)  # so adding up small steps can't fall just short
		if whole > 0:
			_part -= whole
			register = mini(register + whole, CAP)
	if register >= CAP:
		_part = 0.0
		if not _full_told:
			_full_told = true
			GameState.toast.emit("Protection on %s is full ($%d). Go collect." % [street if street != "" else "your blocks", register])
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
