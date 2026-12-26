extends Node
## How a body gives: it rocks when a blow lands, leans into a turn or a sprint, dips on
## landing, and holds still for a blink at the moment of a hit. Looks only: it turns the
## figure inside its holder and never moves whoever carries it. of() makes one the first
## time somebody needs it; it sleeps once the body is still again.

const STIFF := 170.0  # how hard the body springs back upright...
const DAMP := 17.0  # ...and how fast the rocking dies
const ROCK := 5.2  # radians a second of rocking from a blow of strength 1
const MOST := 0.42  # radians: never further over than this
const LEAN_RATE := 9.0  # how fast a lean is taken up, per second

var _figure: Node3D
var _base := Basis()
var _rest := 0.0
var _rock := Vector2.ZERO  # over toward +X and +Z of the holder, radians
var _rock_v := Vector2.ZERO
var _lean := Vector2.ZERO
var _want := Vector2.ZERO
var _dip := 0.0
var _dip_v := 0.0
var _hold := 0.0
var _moves: AnimationPlayer

## The sway of a figure made by look.gd or crowd.gd, or null for a stand-in.
static func of(holder: Node3D) -> Node:
	if holder == null or holder.get_child_count() == 0:
		return null
	var s := holder.get_node_or_null("Sway")
	if s == null:
		s = load("res://scripts/sway.gd").new()
		s.name = "Sway"
		s._figure = holder.get_child(0)
		s._base = s._figure.basis
		s._rest = s._figure.position.y
		s._moves = Art.anim_player(holder)
		holder.add_child(s)
	return s

## A blow that goes along `way` (world), 1 for a jab.
func hit(way: Vector3, strength := 1.0) -> void:
	var l := (get_parent() as Node3D).global_basis.inverse() * way
	var flat := Vector2(l.x, l.z)
	if flat.length() > 0.01:
		_rock_v += flat.normalized() * ROCK * strength
	set_process(true)

## Leans over by this much toward +X and +Z of the holder, radians, until told otherwise.
func lean(over: Vector2) -> void:
	_want = over
	if over.distance_to(_lean) > 0.002:
		set_process(true)

## The body gives a little on landing on the run, by the speed of the fall; no more, or the feet go into the ground.
func land(speed: float) -> void:
	_dip_v -= minf(speed * 0.05, 0.4)
	set_process(true)

## The moves stand still for a blink.
func hold(secs: float) -> void:
	_hold = maxf(_hold, secs)
	if _moves:
		_moves.process_mode = Node.PROCESS_MODE_DISABLED
	set_process(true)

func holding() -> bool:
	return _hold > 0.0

## How far over it is now, for tests.
func over() -> Vector2:
	return _rock + _lean

func _process(delta: float) -> void:
	step(delta)

func step(delta: float) -> void:
	if _hold > 0.0:
		_hold -= delta
		if _hold <= 0.0 and _moves:
			_moves.process_mode = Node.PROCESS_MODE_INHERIT
	var left := minf(delta, 0.1)
	while left > 0.0:  # small steps, so a slow frame can't make the spring fly off
		var d := minf(left, 1.0 / 120.0)
		left -= d
		_rock_v += (-_rock * STIFF - _rock_v * DAMP) * d
		_rock = (_rock + _rock_v * d).limit_length(MOST)
		_dip_v += (-_dip * STIFF - _dip_v * DAMP) * d
		_dip = clampf(_dip + _dip_v * d, -0.03, 0.02)
	_lean = _lean.lerp(_want, 1.0 - exp(-LEAN_RATE * delta))
	var o := over()
	_figure.basis = Basis.from_euler(Vector3(o.y, 0.0, -o.x)) * _base
	_figure.position.y = _rest + _dip
	if _hold <= 0.0 and _rock_v.length() < 0.01 and _rock.length() < 0.001 and absf(_dip) < 0.001 and absf(_dip_v) < 0.01 \
			and _lean.distance_to(_want) < 0.001:
		set_process(false)
