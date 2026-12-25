extends RefCounted
## Rain polish and pickpocket balance: the sky greys before a shower and clears
## after it; walkers hurry in the rain and some put up an umbrella, without
## breaking running away or pickpocketing; and a lift pays less than the other
## jobs while drawing heat slower than it decays.

const GROUP := "rainpick"
const Weather := preload("res://scripts/weather.gd")
const Ped := preload("res://scripts/pedestrian.gd")
const Pick := preload("res://scripts/pickpocket.gd")
const Courier := preload("res://scripts/courier.gd")
const CarTarget := preload("res://scripts/car_target.gd")
const GameStateScript := preload("res://scripts/game_state.gd")

const LIFTS_PER_MIN := 3.0  # a brisk pickpocket: find a walker, come up behind, lift, every 20 s
const COURIER_CYCLE := 100.0  # seconds for a package run: to the drop-off and back to a contact

static func _walker(t: SceneTree, x: float) -> Node3D:
	# On the right-hand sidewalk of a street along x, walking towards +x.
	var w: Node3D = Ped.new()
	t.root.add_child(w)
	w.start(PackedVector2Array([Vector2(-100, 0), Vector2(100, 0)]), 5.0, 0, 1.0, 1, x + 100.0)
	return w

static func run(t: SceneTree) -> void:
	_clouds(t)
	_walkers(t)
	_balance(t)
	t._finished.append(GROUP)

## The clouds come before the rain and go after it.
static func _clouds(t: SceneTree) -> void:
	var s := Weather.shower(1, 7)
	var before: float = s.start - Weather.CLOUD_LEAD * 0.5
	t._check(Weather.intensity(before, 7) == 0.0 and Weather.overcast(before, 7) > 0.0, "the sky greys before a shower starts")
	var after: float = s.start + s.length + Weather.CLOUD_LEAD * 0.5
	t._check(Weather.intensity(after, 7) == 0.0 and Weather.overcast(after, 7) > 0.0, "and stays grey a little after it ends")
	var mid: float = s.start + s.length * 0.5
	t._check(Weather.overcast(mid, 7) >= Weather.intensity(mid, 7), "never less cloud than rain")
	t._check(Weather.overcast(10.0, 7) == 0.0, "the first slot stays clear")
	var dry := Weather.look(0.0, 0.0, 0.0, 0.0)
	var grey := Weather.look(0.0, 0.0, 0.0, 1.0)
	t._check(grey.sun < dry.sun and grey.saturation < dry.saturation, "clouds alone dim and grey the day")
	t._check(grey.drops == 0.0 and grey.fog_density == dry.fog_density, "but no streaks or rain haze until it rains")
	t._check(Weather.look(0.6, 0.0, 0.0).sun == Weather.look(0.6, 0.0, 0.0, 0.6).sun, "with no cloud value the rain sets the clouds")

## Walkers hurry, put up umbrellas, and can still run off and be robbed.
static func _walkers(t: SceneTree) -> void:
	t._check(Ped.rain_reaction(0.0).speed == 1.0, "walkers stroll at the usual pace when it's dry")
	t._check(is_equal_approx(Ped.rain_reaction(1.0).speed, Ped.RAIN_HURRY) and Ped.RAIN_HURRY > 1.0 and Ped.RAIN_HURRY * Ped.SPEED < Ped.RUN_SPEED,
		"in a shower they hurry, but slower than running")
	t._check(not Ped.rain_reaction(0.2).umbrella and Ped.rain_reaction(0.2, true).umbrella, "an umbrella goes up in real rain and stays up while it fades")
	t._check(not Ped.rain_reaction(0.05, true).umbrella, "and is folded once it has stopped")
	t._check(Ped.rain_in(null) == 0.0, "no weather means no rain")

	var weather: Node3D = Weather.new()
	weather.forced = 0.8
	t.root.add_child(weather)
	weather._process(0.016)
	t._check(is_equal_approx(Ped.rain_in(t), 0.8), "walkers read the rain from the weather node (got %.2f)" % Ped.rain_in(t))

	var a := _walker(t, 0.0)
	var b := _walker(t, 20.0)
	a.has_umbrella = true
	b.has_umbrella = false
	a.set_rain(1.0)
	b.set_rain(1.0)
	t._check(a.umbrella_up() and not b.umbrella_up(), "one who carries an umbrella puts it up; the others don't")
	var u: Node3D = a.get_node_or_null("Umbrella")
	t._check(u != null and u.position.y > 0.9 and u.position.y + 0.8 > a._height, "the umbrella is held up over the head")
	a.set_rain(0.0)
	t._check(not a.umbrella_up(), "and folds it when the rain stops")
	var c := _walker(t, 40.0)
	c.has_umbrella = true
	c.set_rain(0.0)
	t._check(c.get_node_or_null("Umbrella") == null, "no umbrella is built until it rains")
	c.free()

	# The pace: a walker in the rain covers more ground; one who is scared still runs.
	var x0: float = b.position.x
	b._rain_t = 0.0
	b._physics_process(0.5)
	var hurried: float = b.position.x - x0
	t._check(is_equal_approx(b.rain, 0.8), "a walker looks at the weather as it walks")
	t._check(absf(hurried - Ped.SPEED * Ped.rain_reaction(0.8).speed * 0.5) < 0.01, "and hurries in the rain (%.2f m in 0.5 s)" % hurried)
	b.scare(b.global_position - Vector3(3, 0, 0))
	x0 = b.position.x
	b._physics_process(0.5)
	t._check(b.fleeing() and absf(b.position.x - x0 - Ped.RUN_SPEED * 0.5) < 0.01, "a scared walker still runs at full speed in the rain")
	b._flee = 0.0

	# Pickpocketing someone under an umbrella works the same.
	var state: Node = t.root.get_node("GameState")
	var saved := [state.cash, state.heat, state.heat_scale, state.wallets]
	state.heat_scale = 1.0
	a.set_rain(1.0)
	var player := Node3D.new()
	t.root.add_child(player)
	player.global_position = a.global_position - Vector3(1, 0, 0)
	var pick: Area3D = a.pickpocket
	pick.notice_chance = 0.0
	t._check(pick.prompt(player).ends_with("Lift wallet"), "a walker under an umbrella can still be robbed from behind")
	state.cash = 0
	state.heat = 0.0
	pick.use(player)
	t._check(state.cash >= Pick.PAY_MIN and is_equal_approx(state.heat, Pick.HEAT), "the lift pays and draws the usual heat in the rain")
	player.free()
	a.free()
	b.free()
	weather.free()
	state.cash = saved[0]
	state.heat = saved[1]
	state.heat_scale = saved[2]
	state.wallets = saved[3]

## A lift is the low-pay, low-risk job: the numbers behind pickpocket.gd's tuning.
static func _balance(t: SceneTree) -> void:
	var per_min := Pick.expected_pay() * LIFTS_PER_MIN
	var courier_per_min := (Courier.MIN_PAY + Courier.MAX_PAY) / 2.0 * 60.0 / COURIER_CYCLE
	t._check(per_min < courier_per_min * 0.75, "pickpocketing pays well under package runs ($%d/min against $%d/min)" % [per_min, courier_per_min])
	t._check(Pick.expected_pay() < (Courier.MIN_PAY + Courier.MAX_PAY) / 8.0, "a wallet is worth under a quarter of a package")
	t._check(Pick.HEAT < Courier.PICKUP_HEAT and Pick.expected_heat() < CarTarget.HEAT * 0.5, "a lift draws less heat than a package pickup, and under half a break-in")
	# Between lifts the heat waits HEAT_DECAY_DELAY, then decays; it must lose more than a lift adds.
	var decay := (60.0 / LIFTS_PER_MIN - GameStateScript.HEAT_DECAY_DELAY) * GameStateScript.HEAT_DECAY_PER_SEC
	t._check(decay > Pick.expected_heat() + Ped.WITNESS_HEAT, "a steady pickpocket's heat decays faster than it builds (%.1f lost, %.1f added)" % [decay, Pick.expected_heat()])
	var worst := Pick.HEAT + Pick.shout_heat(true) + Ped.WITNESS_HEAT
	t._check(worst < 50.0, "even a noticed, witnessed lift next to a cop doesn't make you wanted on its own (%.0f heat)" % worst)
	t._check(Pick.COOLDOWN >= 120.0, "the same walker can't be farmed")
