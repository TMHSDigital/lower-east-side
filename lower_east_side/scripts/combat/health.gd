extends Node
## Hit points for anyone who can be hurt (player, cops, rival crew members).
## Health regenerates slowly after a quiet spell, but never brings a downed body back.

signal hurt(amount: float, kind: int, source: Node)
signal downed(kind: int, source: Node)

const DamageKinds := preload("res://scripts/combat/damage.gd")
const Melee := preload("res://scripts/combat/melee.gd")

@export var max_hp: float = 100.0
var hp: float = 100.0
var regen_per_sec := 4.0
var regen_delay := 6.0
## The kind of the blow that dropped this body (-1 while up); outcome() reads it.
var down_kind := -1
## True while the body holds a guard up: melee blows land at half, bullets in full.
var blocking := false
var _since_hit := 0.0

func _ready() -> void:
	hp = max_hp

## Applies a blow (halved if it is melee and a guard is up). Non-positive amounts and blows on a downed body are ignored, so a
## downed fighter can't be hurt again or emit `downed` twice.
func take(amount: float, kind: int, source: Node) -> void:
	if amount <= 0.0 or is_down():
		return
	amount = Melee.blocked(amount, kind, blocking)
	hp = maxf(0.0, hp - amount)
	_since_hit = 0.0
	hurt.emit(amount, kind, source)
	if hp <= 0.0:
		down_kind = kind
		downed.emit(kind, source)

func is_down() -> bool:
	return hp <= 0.0

## &"knocked_out" or &"killed" by the killing blow's kind; &"" while still up.
func outcome() -> StringName:
	return &"" if not is_down() else DamageKinds.outcome(down_kind)

## Brings a downed (or hurt) body back to `frac` of max HP.
func revive(frac := 0.5) -> void:
	hp = clampf(max_hp * frac, 1.0, max_hp)
	down_kind = -1
	_since_hit = 0.0

## Uses the node's own delta so regen pauses with the game.
func _process(delta: float) -> void:
	if is_down() or hp >= max_hp:
		return
	_since_hit += delta
	if _since_hit >= regen_delay:
		hp = minf(max_hp, hp + regen_per_sec * delta)
