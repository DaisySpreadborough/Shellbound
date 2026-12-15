class_name RouteStop
extends Resource
## One point in a RouteLayout: a shelter, a junction, a salvage site, or a bend in the road.

enum Kind { BEND, JUNCTION, SHELTER, SITE }

@export var id: StringName
@export var kind := Kind.BEND
## Name on the map and HUD ("Shelter 7"). Bends need none.
@export var label := ""
## Where it is on the ground, in metres: x is east-west, y is the world's z (north).
@export var position := Vector2.ZERO
## Text on a roadside sign here (junctions). Empty for none.
@export_multiline var sign_text := ""

@export_group("Shelter")
## Parts on the workshop shelf, free to fit.
@export var stock_parts: Array[PartDef] = []
## Supplies loaded into the rover on the first visit.
@export_range(0, 20) var pantry_rations := 0
@export_range(0, 20) var pantry_repair_kits := 0

@export_group("Salvage site")
## What the site's crates hold. Each non-zero amount and each part is one crate.
@export_range(0.0, 100.0, 0.5, "suffix:L") var fuel_l := 0.0
@export_range(0, 20) var rations := 0
@export_range(0, 20) var repair_kits := 0
@export var parts: Array[PartDef] = []
## Rough ground around the site, so reaching it costs tires and fuel.
@export_range(0.0, 300.0, 1.0, "suffix:m") var rough_radius_m := 0.0


func world_position() -> Vector3:
	return Vector3(position.x, 0.0, position.y)
