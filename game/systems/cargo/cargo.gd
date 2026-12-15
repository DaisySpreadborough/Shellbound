class_name Cargo
extends Node
## What the parent Rover carries: food rations, repair kits and spare parts. Everything
## carried adds its weight to the rover (and so to fuel burn).
##
## Food: eat one ration at a shelter to be fed for the next leg. Arriving at a shelter uses
## the meal up. Driving a leg hungry doesn't hurt the driver, but the robot arm's field
## repairs take longer (ArmTuning.hungry_time_scale).

signal changed

@export var tuning: CargoTuning

var rations := 0
var repair_kits := 0
var parts: Array[PartDef] = []
## Ate at the last shelter, so this leg's meal is covered.
var fed := false

var _rover: Rover


func _ready() -> void:
	if tuning == null:
		tuning = CargoTuning.new()
	_rover = get_parent() as Rover
	assert(_rover != null, "Cargo must be a child of a Rover")
	rations = tuning.start_rations
	repair_kits = tuning.start_repair_kits
	_update()


## Empty the hold.
func clear() -> void:
	rations = 0
	repair_kits = 0
	parts.clear()
	_update()


func add_rations(n: int) -> void:
	rations += n
	_update()


func add_repair_kits(n: int) -> void:
	repair_kits += n
	_update()


func use_repair_kit() -> bool:
	if repair_kits <= 0:
		return false
	repair_kits -= 1
	_update()
	return true


## Eat a ration (at a shelter). False when there is nothing to eat.
func eat() -> bool:
	if rations <= 0:
		return false
	rations -= 1
	fed = true
	_update()
	return true


## A leg ended at a shelter: the meal is used up.
func end_leg() -> void:
	fed = false
	changed.emit()


func add_part(part: PartDef) -> void:
	parts.append(part)
	_update()


func remove_part(part: PartDef) -> void:
	parts.erase(part)
	_update()


func mass_kg() -> float:
	var kg := rations * tuning.ration_kg + repair_kits * tuning.repair_kit_kg
	for p in parts:
		kg += p.mass_kg
	return kg


func _update() -> void:
	_rover.set_load(&"cargo", mass_kg())
	changed.emit()
