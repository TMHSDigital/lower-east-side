extends RefCounted
## What being knocked out, killed or busted costs the player. One place for the rules
## so the cops' bust, a rival's knockout and a gunshot all agree. The stash is never
## touched, and the police lose interest: the heat is gone. No class_name: users preload this file.

const KO_CASH_SHARE := 0.25  # of the cash on you, lost when a rival knocks you out
const RESPAWN_DELAY := 4.0  # seconds on the ground before a knockout or death resolves

## Applies the outcome to GameState and the player's weapons and goods, and returns what
## it cost: {kind (busted if a cop's knockout turned into an arrest), applied (false when a bust was already in its grace and nothing was taken), cash_lost, goods_lost, weapons_lost, respawn}. `kind` is &"knocked_out",
## &"killed" or &"busted"; `by` is &"rival" or &"cop". A cop's knockout while Wanted or
## worse is an arrest, so it turns into &"busted". Emits GameState.player_downed so a
## running job can fail. Call it once per downing; the player guards that.
static func apply(kind: StringName, by: StringName) -> Dictionary:
	if kind == &"knocked_out" and by == &"cop" and GameState.heat_level() >= 2:
		kind = &"busted"
	var player := _player()
	var had_goods: bool = player != null and player.carrying != ""
	var out := {"kind": kind, "applied": true, "cash_lost": 0, "goods_lost": had_goods, "weapons_lost": false, "respawn": &"here"}
	match kind:
		&"knocked_out":
			out.cash_lost = int(GameState.cash * KO_CASH_SHARE)
			GameState.cash -= out.cash_lost
		&"killed":
			out.cash_lost = GameState.cash
			GameState.cash = 0
			out.weapons_lost = true
			out.respawn = &"nearest_owned_or_safe"
		&"busted":
			if GameState.just_busted():  # one arrest per chase: nothing more to take
				out.applied = false
				out.goods_lost = false
				return out
			var before := GameState.cash
			GameState.bust(true)  # half the cash, the weapons and the goods; emits player_downed
			out.cash_lost = before - GameState.cash
			out.weapons_lost = true
			return out
		_:
			push_error("Unknown outcome %s" % kind)
			return out
	GameState.forget_heat()
	GameState.cash_changed.emit(GameState.cash)
	if out.weapons_lost:
		GameState.strip_weapons()
	if had_goods:
		player.carry("")
	GameState.player_downed.emit(kind)
	return out

## The toast for an outcome and what it cost.
static func banner(kind: StringName, cost: Dictionary) -> String:
	if kind == &"killed":
		return "FLATLINED\nEverything on you is gone"
	var s := "KNOCKED OUT\nThey took $%d" % cost.cash_lost
	return s + (" and the goods" if cost.goods_lost else "")

static func _player() -> Node:
	var loop := Engine.get_main_loop()
	return (loop as SceneTree).get_first_node_in_group("player") if loop is SceneTree else null
