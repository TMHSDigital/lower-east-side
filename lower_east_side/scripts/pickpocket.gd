extends Interactable
## Lifting a wallet from someone strolling the sidewalk. Rides on each walker
## (pedestrian.gd adds it) as a small area with no marker or title: come up from
## behind or beside and press E. Not from the front, not on someone running, and
## each walker has a cooldown so one person can't be farmed. The victim may notice
## and run, which adds heat, more with a cop close by; anyone who saw it close up
## is a witness, the same as at a break-in.

const Controls := preload("res://scripts/controls.gd")
const Pedestrian := preload("res://scripts/pedestrian.gd")
const Regulars := preload("res://scripts/world/regulars.gd")
const StreetRules := preload("res://scripts/street_rules.gd")

# The slow, safe money: about 3 lifts a minute at $20 is $60 a minute, under a package
# run (~$95) or a car and the fence (~$140), and the heat it draws decays faster than
# it builds, so a careful pickpocket stays calm (tests/test_rainpick.gd checks this).
const PAY_MIN := 10
const PAY_MAX := 30
const HEAT := 4.0  # a quiet crime: well under a break-in (14) or a package pickup (6)
const REACH := 1.6  # metres from the walker's centre
const FRONT_DOT := 0.5  # within 60 degrees of the way they face is "in front": they'd see you
const COOLDOWN := 180.0  # seconds before the same walker can be lifted again
const NOTICE_CHANCE := 0.25
const NOTICED_HEAT := 8.0  # a shout on top of HEAT, before heat_scale
const COP_HEAT := 10.0  # more again if a cop is within StreetRules.PICKPOCKET_COP_DIST when they shout

var victim: Node3D  # the pedestrian this rides on
var notice_chance := NOTICE_CHANCE  # tests set 0 or 1
var rng := RandomNumberGenerator.new()
var cooldown := 0.0  # seconds left before this walker has a wallet again
# Hints: a player who stays within reach without a prompt for HINT_AFTER seconds is
# told why (from the front, or already lifted), at most once every HINT_GAP seconds,
# and never while they are with the people on a stoop or by a hydrant.
const HINT_AFTER := 0.8
const HINT_GAP := 600.0
static var _hint_at := -1000.0
var _player: Node3D  # the player, while within reach
var _linger := 0.0

func _ready() -> void:
	collision_layer = 0
	collision_mask = 1
	monitoring = true
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = REACH
	cs.shape = sph
	cs.position.y = 1.0
	add_child(cs)
	body_entered.connect(func(b):
		if b.has_method("set_nearby"):
			b.set_nearby(self, true)
			_player = b)
	body_exited.connect(func(b):
		if b.has_method("set_nearby"):
			b.set_nearby(self, false)
			_player = null
			_linger = 0.0)
	rng.randomize()

## True if a player at player_pos can reach a walker at ped_pos facing heading
## without being seen: close enough, and behind or beside them rather than in front.
static func reachable(ped_pos: Vector3, heading: Vector3, player_pos: Vector3) -> bool:
	var d := player_pos - ped_pos
	d.y = 0.0
	if d.length() > REACH:
		return false
	if d.length() < 0.01:
		return true
	return d.normalized().dot(heading) < FRONT_DOT

## The heat a noticed lift adds on top of HEAT, before heat_scale.
static func shout_heat(cop_near: bool) -> float:
	return NOTICED_HEAT + (COP_HEAT if cop_near else 0.0)

## The average take of a lift.
static func expected_pay() -> float:
	return (PAY_MIN + PAY_MAX) / 2.0

## The average heat of a lift, before heat_scale and witnesses.
static func expected_heat(cop_near := false) -> float:
	return HEAT + NOTICE_CHANCE * shout_heat(cop_near)

func can_lift(player) -> bool:
	if victim == null or not is_instance_valid(victim) or _errand != null or cooldown > 0.0 or victim.fleeing() or not victim.visible:
		return false
	if victim.path.size() < 2 or victim.is_down():
		return false
	return reachable(victim.global_position, victim.heading3(), player.global_position)

func prompt(player) -> String:
	if not can_lift(player):
		return ""
	return "%s: Lift wallet" % Controls.use_key()

## Why a walker within reach can't be lifted: in front of them, or already lifted.
## Empty when there is nothing to say (out of reach, running), or when something
## else close by has a prompt, so it never talks over that.
func hint(player) -> String:
	if victim == null or not is_instance_valid(victim) or _errand != null or victim.fleeing() or not victim.visible or victim.path.size() < 2 or victim.is_down() or can_lift(player):
		return ""
	var d: Vector3 = player.global_position - victim.global_position
	if Vector2(d.x, d.z).length() > REACH or _other_prompt(player) or Regulars.company(get_tree(), player.global_position):
		return ""
	if cooldown > 0.0:
		return "Already lifted. Try someone else."
	return "They'd see you. Come up from behind to lift a wallet."

func _other_prompt(player) -> bool:
	var nearby = player.get("_nearby")
	if nearby == null:
		return false
	for t in nearby:
		if t == self or not is_instance_valid(t):
			continue
		# Another walker counts only if it can be lifted; its hint mustn't win either.
		var busy: bool = t.can_lift(player) if t.has_method("hint") else t.prompt(player) != ""
		if busy:
			return true
	return false

func use(player) -> void:
	if not can_lift(player) or _errand != null:
		return
	if not player.has_method("send"):
		_take(player)
		return
	_errand = player.send(_behind.bind(player), _pocket.bind(player), CREEP)
	_thief = player
	_arm = null
	_got = -1.0

const CREEP := 3.8  # m/s: a little faster than anybody strolls
const BACK_OFF := 0.3  # meters behind or beside them the thief makes for; they walk on, so it ends at about 0.55
const TOUCH := 0.1  # the hand is this close to the pocket when the wallet goes
const DRAW := 0.16  # seconds the hand stays with the pocket, pulling it out
const LIFT_TIME := 1.5  # seconds the whole thing may take; after that the hand is quick or the chance gone
var _errand = null  # the thief's steps up to them (errand.gd), while it lasts
var _thief: Node3D
var _arm = null  # the hand going out (reach.gd)
var _got := -1.0  # when in the errand the wallet was got; below 0 not yet

## Where the thief stands for it: on the side they come from, never in front.
func _behind(player: Node3D) -> Vector3:
	var ahead: Vector3 = victim.heading3()
	var off := (player.global_position - victim.global_position) * Vector3(1, 0, 1)
	var from := off.normalized() if off.length() > 0.05 else -ahead
	if from.dot(ahead) > -0.2:
		from = (from - ahead * (from.dot(ahead) + 0.2)).normalized()
	return victim.global_position + from * BACK_OFF

## The pocket: at the hip, toward the thief.
func _pocket(player: Node3D) -> Vector3:
	var from := (player.global_position - victim.global_position) * Vector3(1, 0, 1)
	return victim.global_position + from.normalized() * 0.09 + Vector3(0, 0.95, 0)

## The steps up and the hand going out; the wallet is taken when the hand is there.
func _lifting() -> void:
	if _thief == null or not is_instance_valid(_thief):
		_errand = null
		return
	var gone: bool = _errand.over or victim.fleeing() or victim.is_down() \
		or victim.global_position.distance_to(_thief.global_position) > REACH + 0.8
	if gone:
		if not _errand.over:
			_thief.let_go()
		_errand = null
		return
	if _arm == null and victim.global_position.distance_to(_thief.global_position) < BACK_OFF + 0.45:
		_arm = _thief.reach(_pocket.bind(_thief))
	if _got < 0.0 and ((_arm != null and _arm.fist().distance_to(_pocket(_thief)) < TOUCH) or _errand.secs > LIFT_TIME):
		_got = _errand.secs
		_take(_thief)
	elif _got >= 0.0 and _errand.secs > _got + DRAW:
		_errand = null
		_thief.let_go()

func _take(player) -> void:
	cooldown = COOLDOWN
	var amount := rng.randi_range(PAY_MIN, PAY_MAX)
	GameState.wallets += 1
	GameState.add_rep_for(&"hustle")
	Art.sfx(get_tree(), "cash")
	var noticed := rng.randf() < notice_chance
	# Bystanders close by saw it; the victim is counted apart, by whether they noticed.
	var seen := StreetRules.crime(get_tree(), victim.global_position, HEAT, Pedestrian.WITNESS_HEAT, Pedestrian.WITNESS_DIST, victim)
	var told := ""
	if noticed:
		victim.scare(player.global_position)
		var cop := cop_near(victim.global_position)
		shout(cop)
		told = " They noticed!" + (" A cop heard it." if cop else "")
	elif seen:
		told = " Someone saw you!"
	GameState.add_cash(amount, "Lifted a wallet." + told)

## The mark noticed and shouts: shout_heat as hustle heat, cut in a zone you hold.
func shout(cop_heard: bool) -> void:
	var at: Vector3 = victim.global_position if victim != null and victim.is_inside_tree() else global_position
	StreetRules.hustle_heat(get_tree(), at, shout_heat(cop_heard))

func cop_near(at: Vector3) -> bool:
	return StreetRules.cop_within(at, StreetRules.PICKPOCKET_COP_DIST, get_tree().get_nodes_in_group("cops"))

func _process(delta: float) -> void:
	if _errand != null:
		_lifting()
	if cooldown > 0.0:
		cooldown = maxf(cooldown - delta, 0.0)
	# Someone who lingers by a walker with no prompt is told why, now and then.
	var why := hint(_player) if _player != null and is_instance_valid(_player) else ""
	_linger = _linger + delta if why != "" else 0.0
	if _linger >= HINT_AFTER and hint_due(Time.get_ticks_msec() / 1000.0):
		_linger = -INF  # once per stay
		GameState.toast.emit(why)

## True, and starts the wait, if no hint has been given for HINT_GAP seconds.
static func hint_due(now: float) -> bool:
	if now - _hint_at < HINT_GAP:
		return false
	_hint_at = now
	return true
