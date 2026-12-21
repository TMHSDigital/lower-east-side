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

## A crime at pos: adds heat, sends walkers within scare_dist running (skip, a
## pickpocket's victim, is left out), and adds witness_heat once if anyone was close
## enough to see it. Returns whether someone saw it.
static func crime(tree: SceneTree, pos: Vector3, heat: float, witness_heat := Pedestrian.WITNESS_HEAT,
		scare_dist := Pedestrian.SCARE_DIST, skip: Node = null) -> bool:
	GameState.add_heat(heat)
	var seen := Pedestrian.react_to_crime(tree, pos, scare_dist, skip) > 0
	if seen:
		GameState.add_heat(witness_heat)
	return seen

## A gunshot at pos: the "gunfire" heat event (GUNFIRE_HEAT, unscaled by the hour), walkers within
## GUNFIRE_SCARE_DIST run, pigeons that close take off, and every node in the
## "hears_gunfire" group (fighters, from Task 15) gets on_gunfire(pos, GUNFIRE_HEAR_DIST)
## to decide for itself whether it is close enough to come.
static func gunfire(tree: SceneTree, pos: Vector3) -> void:
	GameState.add_heat_event(&"gunfire")
	Pedestrian.react_to_crime(tree, pos, GUNFIRE_SCARE_DIST)
	tree.call_group("pigeons", "hear_gunshot", pos, GUNFIRE_SCARE_DIST)
	tree.call_group("hears_gunfire", "on_gunfire", pos, GUNFIRE_HEAR_DIST)

## A shot fired by a fighter (a rival or a cop) at pos: as loud as the player's, so
## walkers run, pigeons scatter and other fighters hear it, but it is not the player's
## crime, so it adds no heat.
static func npc_gunfire(tree: SceneTree, pos: Vector3) -> void:
	Pedestrian.react_to_crime(tree, pos, GUNFIRE_SCARE_DIST)
	tree.call_group("pigeons", "hear_gunshot", pos, GUNFIRE_SCARE_DIST)
	tree.call_group("hears_gunfire", "on_gunfire", pos, GUNFIRE_HEAR_DIST)

## A blow landing at pos (anyone's: the player's, a rival's, a cop's): walkers within
## FIGHT_SCARE_DIST run. No heat: the player's own assault is charged by what it hurts.
static func fight(tree: SceneTree, pos: Vector3) -> void:
	Pedestrian.react_to_crime(tree, pos, FIGHT_SCARE_DIST)
