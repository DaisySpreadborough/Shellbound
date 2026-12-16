class_name RunKit
extends Node
## What a run has earned, on the parent Rover: salvage (the currency for upgrades), the
## flares in the rack, and the size of the fitted fuel tank. Nothing here outlives the run:
## a new run builds a new rover with a new kit.
##
## Salvage and flares come out of SalvageCrates (the robot arm loads them). Tanks are fitted
## at a shelter's tablet (ShelterScreen), for salvage.

signal changed

@export var tuning: RunTuning

var salvage := 0
var flares := 0
## Index into tuning.tank_tiers_l of the fitted tank.
var tank_tier := 0
## Totals for the end-of-run screen.
var salvage_found := 0
var flares_fired := 0

var _rover: Rover
var _own_fuel_tuning := false


func _ready() -> void:
	if tuning == null:
		tuning = RunTuning.new()
	_rover = get_parent() as Rover
	assert(_rover != null, "RunKit must be a child of a Rover")
	flares = mini(tuning.start_flares, tuning.max_flares)


## The kit on a rover, or null on levels without the run loop.
static func of(rover: Node) -> RunKit:
	return rover.get_node_or_null(^"RunKit") as RunKit if rover else null


func add_salvage(n: int) -> void:
	salvage += n
	salvage_found += n
	changed.emit()


## Rack a flare. False when the rack is already full.
func add_flare() -> bool:
	if flares >= tuning.max_flares:
		return false
	flares += 1
	changed.emit()
	return true


## Take a flare from the rack to fire it. False when there is none.
func use_flare() -> bool:
	if flares <= 0:
		return false
	flares -= 1
	flares_fired += 1
	changed.emit()
	return true


func tank_l() -> float:
	return tuning.tank_tiers_l[tank_tier]


## The next tank up as {litres, cost}, or {} when the biggest is fitted.
func next_tank() -> Dictionary:
	var k := tank_tier + 1
	if k >= tuning.tank_tiers_l.size():
		return {}
	return {litres = tuning.tank_tiers_l[k], cost = tuning.tank_costs[mini(k, tuning.tank_costs.size() - 1)]}


func can_upgrade_tank() -> bool:
	var next := next_tank()
	return not next.is_empty() and salvage >= int(next.cost)


## Fit the next tank up, paying salvage. The new space is empty until it's filled.
## Returns false if there is no bigger tank or not enough salvage.
func upgrade_tank() -> bool:
	if not can_upgrade_tank():
		return false
	var next := next_tank()
	salvage -= int(next.cost)
	tank_tier += 1
	apply_tank()
	changed.emit()
	return true


## Size the rover's FuelTank to the fitted tank, keeping the fuel in it.
func apply_tank() -> void:
	var fuel := _rover.get_node_or_null(^"FuelTank") as FuelTank
	if fuel == null:
		return
	if not _own_fuel_tuning:
		# Never resize the shared data/fuel.tres.
		fuel.tuning = fuel.tuning.duplicate()
		_own_fuel_tuning = true
	var litres := fuel.litres
	fuel.tuning.capacity_l = tank_l()
	fuel.tuning.start_l = tank_l()
	fuel.set_level(litres)
