class_name Loadout
extends Node
## The parts fitted to the parent Rover, one per slot. Fitted parts add their weight to the
## rover; their grip, fuel and damage numbers are read by RoverCondition, which applies them.

signal changed

## Parts fitted when the run starts. The tires slot should always hold a part.
@export var start_parts: Array[PartDef] = []

var _rover: Rover
var _fitted := {}  # PartDef.Slot -> PartDef


func _ready() -> void:
	_rover = get_parent() as Rover
	assert(_rover != null, "Loadout must be a child of a Rover")
	for p in start_parts:
		if p:
			_fitted[p.slot] = p
	_update_mass()


## The part in a slot, or null when the slot is empty.
func part_in(slot: PartDef.Slot) -> PartDef:
	return _fitted.get(slot)


func fitted_parts() -> Array[PartDef]:
	var out: Array[PartDef] = []
	for s in PartDef.Slot.values():
		if _fitted.has(s):
			out.append(_fitted[s])
	return out


## Fit a part in its slot. Returns the part it replaced (or null).
func fit(part: PartDef) -> PartDef:
	var old: PartDef = _fitted.get(part.slot)
	_fitted[part.slot] = part
	_update_mass()
	changed.emit()
	return old


## Empty a slot. Returns the part taken off (or null).
func remove(slot: PartDef.Slot) -> PartDef:
	var old: PartDef = _fitted.get(slot)
	_fitted.erase(slot)
	_update_mass()
	changed.emit()
	return old


## Product of a multiplier (a PartDef property name) across all fitted parts.
func product(property: StringName) -> float:
	var v := 1.0
	for p: PartDef in _fitted.values():
		v *= float(p.get(property))
	return v


func grip_on(surface: SurfaceType) -> float:
	var tires: PartDef = _fitted.get(PartDef.Slot.TIRES)
	return tires.grip_on(surface) if tires else 1.0


func _update_mass() -> void:
	var kg := 0.0
	for p: PartDef in _fitted.values():
		kg += p.mass_kg
	_rover.set_load(&"parts", kg)
