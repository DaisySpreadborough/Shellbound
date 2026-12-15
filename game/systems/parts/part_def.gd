class_name PartDef
extends Resource
## One swappable rover part. Parts are fitted at shelters, one per slot (see Loadout).
## Every number is a multiplier on the stock rover, so 1.0 means "no change"; the stock
## tires (game/data/parts/standard_tires.tres) are all 1.0 and drive exactly as tuned.

enum Slot { TIRES, EFFICIENCY, DURABILITY }

@export var display_name := "Part"
@export_multiline var description := ""
@export var slot := Slot.TIRES
## Weight of the part on the rover, fitted or carried.
@export_range(0.0, 500.0, 1.0, "suffix:kg") var mass_kg := 0.0

@export_group("Tires")
## Grip multipliers on each kind of ground (SurfaceType.kind).
@export_range(0.1, 4.0, 0.01) var grip_paved := 1.0
@export_range(0.1, 4.0, 0.01) var grip_loose := 1.0
@export_range(0.1, 4.0, 0.01) var grip_ice := 1.0
## Multiplies tire wear everywhere.
@export_range(0.0, 5.0, 0.05) var tire_wear_scale := 1.0
## Multiplies tire wear on paved ground on top of tire_wear_scale (studs chew tarmac).
@export_range(0.0, 5.0, 0.05) var paved_wear_scale := 1.0

@export_group("Engine")
## Multiplies driving fuel burn.
@export_range(0.3, 2.0, 0.01) var fuel_scale := 1.0

@export_group("Body")
## Multiplies chassis and engine damage from impacts.
@export_range(0.0, 2.0, 0.01) var damage_scale := 1.0
## Multiplies chassis wear from broken ground.
@export_range(0.0, 2.0, 0.01) var chassis_wear_scale := 1.0


static func slot_name(s: Slot) -> String:
	return ["Tires", "Efficiency", "Durability"][s]


## Grip multiplier on a surface. Only tires change grip.
func grip_on(surface: SurfaceType) -> float:
	match surface.kind:
		SurfaceType.Kind.PAVED: return grip_paved
		SurfaceType.Kind.ICE: return grip_ice
	return grip_loose
