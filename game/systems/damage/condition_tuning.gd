class_name ConditionTuning
extends Resource
## Wear and damage numbers. Edit the values in game/data/condition.tres, not here.
## Health runs from 1 (new) to 0 (wrecked). Nothing here ever stops the rover outright:
## a worn part makes driving harder, and the cabin says so.

@export_group("Tires")
## Tire wear per kilometre on dirt; each surface scales it (SurfaceType.tire_wear).
@export_range(0.0, 1.0, 0.001) var tire_wear_per_km := 0.03
## Extra tire wear per second for each wheel spinning or locked.
@export_range(0.0, 0.1, 0.0005) var slip_wear_per_s := 0.0015
## Below this health the tires start losing grip...
@export_range(0.0, 1.0, 0.01) var tires_worn_below := 0.5
## ...down to this fraction of their grip when bald.
@export_range(0.1, 1.0, 0.01) var bald_grip := 0.7

@export_group("Chassis")
## Chassis wear per kilometre on broken ground (SurfaceType.chassis_wear).
@export_range(0.0, 1.0, 0.001) var chassis_wear_per_km := 0.08
## A change of speed bigger than this in one physics step is a knock (m/s).
@export_range(0.5, 20.0, 0.1, "suffix:m/s") var impact_threshold_mps := 2.5
## Chassis health lost per m/s of knock above the threshold.
@export_range(0.0, 1.0, 0.001) var impact_damage_per_mps := 0.02
## Share of a head-on knock that also hits the engine.
@export_range(0.0, 1.0, 0.01) var engine_impact_share := 0.5
## Below this health the fuel tank leaks...
@export_range(0.0, 1.0, 0.01) var chassis_leaks_below := 0.3
## ...at up to this rate when the chassis is wrecked.
@export_range(0.0, 1.0, 0.001, "suffix:L/s") var leak_lps_at_zero := 0.03

@export_group("Engine")
## Below this health the engine loses power and burns more...
@export_range(0.0, 1.0, 0.01) var engine_weak_below := 0.4
## ...down to this fraction of its power...
@export_range(0.1, 1.0, 0.01) var wrecked_power := 0.55
## ...and this much extra fuel burn when wrecked.
@export_range(1.0, 3.0, 0.01) var wrecked_burn := 1.3
