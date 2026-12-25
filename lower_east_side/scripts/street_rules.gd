extends RefCounted
## The rules the street hustles share: how close a cop must be to matter, when the
## heat is too high to start something, and what a witnessed crime costs. They lived
## as copies in each hustle and drifted (#78); the distances below keep each
## hustle's own number.

const Pedestrian := preload("res://scripts/pedestrian.gd")

const LAY_LOW_COP_DIST := 15.0  # a cop this close and a business won't hide you
const SPRAY_COP_DIST := 15.0  # a cop this close and you stop spraying
const PICKPOCKET_COP_DIST := 25.0  # a cop this close hears a shout
## Heat for one gunshot. Two take Calm (0) to Wanted (50), day or night: a shot is loud
## whatever the hour, so the night's lower heat share doesn't apply to it. 28, not 25: some
## room for heat cooled between the shots (laying low at a business you own).
const GUNFIRE_HEAT := 28.0
## Heat per violent or bold act, for GameState.add_heat_event(). `heat` is added
## (at the night's lower share when `scaled`); `level` first lifts heat to at least that
## level's start; `top` lets it go past Hunted into a Manhunt (level 4), which ordinary
## crimes never reach. Hitting or shooting a cop is a Manhunt at once; killing one adds
## 50 on top, so it lasts. Car theft and carjacking are for the driving task.
const HEAT_EVENTS := {
	&"assault_civilian": {"heat": 12.0, "scaled": true},
	&"assault_cop": {"heat": 5.0, "scaled": false, "level": 4, "top": true},
	&"gunfire": {"heat": GUNFIRE_HEAT, "scaled": false, "top": true},
	&"kill": {"heat": 40.0, "scaled": false, "top": true},
	&"kill_cop": {"heat": 50.0, "scaled": false, "level": 4, "top": true},
	&"car_theft": {"heat": 18.0, "scaled": true},
	&"carjack": {"heat": 30.0, "scaled": true},
}
const GUNFIRE_HEAR_DIST := 60.0  # fighters (rival crews, cops) this close hear a shot
const GUNFIRE_SCARE_DIST := 40.0  # walkers this close run, pigeons this close take off
const FIGHT_NEXT_TO := 5.0  # the regulars have seen fights: only one this close gets them off the steps
const FIGHT_SCARE_DIST := 15.0  # walkers this close to a blow landing run

## True if any cop is within dist metres of pos on the ground plane. Cops not yet in
## the tree are measured by their local position, like a test's bare nodes.
static func cop_within(pos: Vector3, dist: float, cops: Array) -> bool:
	for c in cops:
		if not c is Node3D:
			continue
		var p: Vector3 = c.global_position if c.is_inside_tree() else c.position
		if Vector2(p.x - pos.x, p.z - pos.z).length() <= dist:
			return true
	return false

## True when the cops are on you (heat level 2 or more): no hustle starts then.
static func too_hot() -> bool:
	return GameState.heat_level() >= 2

## A hustle in a zone the player holds (world/turf.gd) draws this share of its heat:
## the blocks are yours, and people there look the other way a little.
const HELD_ZONE_HUSTLE_HEAT := 0.75

## The share of a hustle's heat that counts where the player stands:
## HELD_ZONE_HUSTLE_HEAT in a zone they hold, all of it elsewhere. Takes the player's
## position (pos when there is no player) and the turf node from the tree; with no
## turf, all of it.
static func hustle_heat_factor(tree: SceneTree, pos: Vector3) -> float:
	var turf := tree.get_first_node_in_group("turf")
	if turf == null:
		return 1.0
	var player := tree.get_first_node_in_group("player") as Node3D
	var at := player.global_position if player != null and player.is_inside_tree() else pos
	return HELD_ZONE_HUSTLE_HEAT if turf.owner_of(turf.zone_at(Vector2(at.x, at.z))) == "player" else 1.0

## Hustle heat added outside crime() (the card game, street dice, a pickpocket's mark
## shouting): `amount` at hustle_heat_factor, so a zone you hold cuts it like any hustle.
static func hustle_heat(tree: SceneTree, pos: Vector3, amount: float) -> void:
	GameState.add_heat(amount * hustle_heat_factor(tree, pos))

## A hustle's crime at pos (a pickpocket, a tag, a car broken into): adds heat, sends
## walkers within scare_dist running (skip, a pickpocket's victim, is left out), and
## adds witness_heat once if anyone was close enough to see it. Both heats are cut to
## hustle_heat_factor in a zone the player holds. Gunfire, assaults, car theft and
## kills go through GameState.add_heat_event instead, and never get the cut. Returns
## whether someone saw it.
static func crime(tree: SceneTree, pos: Vector3, heat: float, witness_heat := Pedestrian.WITNESS_HEAT,
		scare_dist := Pedestrian.SCARE_DIST, skip: Node = null) -> bool:
	var share := hustle_heat_factor(tree, pos)
	GameState.add_heat(heat * share)
	var seen := Pedestrian.react_to_crime(tree, pos, scare_dist, skip) > 0
	if seen:
		GameState.add_heat(witness_heat * share)
	return seen

## A gunshot at pos: the "gunfire" heat event (GUNFIRE_HEAT, unscaled by the hour), walkers within
## GUNFIRE_SCARE_DIST run, pigeons that close take off, and every node in the
## "hears_gunfire" group (fighters, from Task 15) gets on_gunfire(pos, GUNFIRE_HEAR_DIST)
## to decide for itself whether it is close enough to come.
static func gunfire(tree: SceneTree, pos: Vector3) -> void:
	GameState.add_heat_event(&"gunfire")
	Pedestrian.react_to_crime(tree, pos, GUNFIRE_SCARE_DIST)
	tree.call_group("regulars_street", "trouble", pos, GUNFIRE_SCARE_DIST)
	tree.call_group("pigeons", "hear_gunshot", pos, GUNFIRE_SCARE_DIST)
	tree.call_group("hears_gunfire", "on_gunfire", pos, GUNFIRE_HEAR_DIST)

## A shot fired by a fighter (a rival or a cop) at pos: as loud as the player's, so
## walkers run, pigeons scatter and other fighters hear it, but it is not the player's
## crime, so it adds no heat.
static func npc_gunfire(tree: SceneTree, pos: Vector3) -> void:
	Pedestrian.react_to_crime(tree, pos, GUNFIRE_SCARE_DIST)
	tree.call_group("regulars_street", "trouble", pos, GUNFIRE_SCARE_DIST)
	tree.call_group("pigeons", "hear_gunshot", pos, GUNFIRE_SCARE_DIST)
	tree.call_group("hears_gunfire", "on_gunfire", pos, GUNFIRE_HEAR_DIST)

## A blow landing at pos (anyone's: the player's, a rival's, a cop's): walkers within
## FIGHT_SCARE_DIST run. No heat: the player's own assault is charged by what it hurts.
static func fight(tree: SceneTree, pos: Vector3) -> void:
	Pedestrian.react_to_crime(tree, pos, FIGHT_SCARE_DIST)
	tree.call_group("regulars_street", "trouble", pos, FIGHT_NEXT_TO)
