class_name RoadSpan
extends Resource
## A straight piece of road between two RouteStops in a RouteLayout. Stretches along it are
## given as fractions of its length, from 0 at `from` to 1 at `to`.

@export var from: StringName
@export var to: StringName
## An icy stretch (both 0 for none).
@export_range(0.0, 1.0, 0.01) var ice_from := 0.0
@export_range(0.0, 1.0, 0.01) var ice_to := 0.0
## A collapsed stretch that can't be driven: the driver has to leave the road around it.
@export_range(0.0, 1.0, 0.01) var broken_from := 0.0
@export_range(0.0, 1.0, 0.01) var broken_to := 0.0


func has_ice() -> bool:
	return ice_to > ice_from


func is_broken() -> bool:
	return broken_to > broken_from
