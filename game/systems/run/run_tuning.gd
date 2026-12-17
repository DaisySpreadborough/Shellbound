class_name RunTuning
extends Resource
## Tunable numbers for the run loop (flares, the roof crane, running dry, tank upgrades).
## Edit the values in game/data/run.tres, not here.

@export_group("Tank upgrades")
## Tank sizes in order, stock first. Each is fitted at a shelter for salvage.
@export var tank_tiers_l: Array[float] = [45.0, 70.0, 100.0, 140.0]
## Salvage each tank size costs (the stock tank's entry is ignored).
@export var tank_costs: Array[int] = [0, 4, 8, 12]

@export_group("Flares")
## Flares carried at the start of a run.
@export_range(0, 5) var start_flares := 1
## Flares the rack holds. More are found only as salvage.
@export_range(1, 5) var max_flares := 1
## Seconds after firing before the crane starts down out of the roof.
@export_range(0.0, 30.0, 0.5, "suffix:s") var crane_delay_s := 5.0
## Seconds for the crane to come down from the roof haze to the rover.
@export_range(2.0, 60.0, 0.5, "suffix:s") var crane_descend_s := 12.0
## Seconds for the claws to close round the rover.
@export_range(0.5, 10.0, 0.1, "suffix:s") var crane_grab_s := 2.0
## Seconds of lifting before the screen goes black and the rover is set down.
@export_range(2.0, 30.0, 0.5, "suffix:s") var crane_lift_s := 8.0
## Height the crane starts its descent from, above the rover.
@export_range(100.0, 5000.0, 10.0, "suffix:m") var crane_start_height_m := 900.0

@export_group("Running dry")
## Seconds stopped with an empty tank before the rover counts as stranded.
@export_range(0.0, 20.0, 0.5, "suffix:s") var stranded_after_s := 3.0
## Seconds from being stranded with no flare to the end of the run.
@export_range(10.0, 600.0, 1.0, "suffix:s") var succumb_s := 75.0
## Fraction of succumb_s after which the drone lifts off to look for fuel.
@export_range(0.0, 1.0, 0.01) var drone_from := 0.4
## Height the drone climbs to, at least, by the end.
@export_range(50.0, 6000.0, 10.0, "suffix:m") var drone_height_m := 700.0
## Cabin temperature and oxygen as the rover goes cold.
@export_range(-50.0, 40.0, 0.5, "suffix:°C") var cabin_start_c := 18.0
@export_range(-120.0, 0.0, 0.5, "suffix:°C") var cabin_end_c := -45.0
@export_range(0.0, 30.0, 0.1, "suffix:%") var air_start_pct := 20.9
@export_range(0.0, 30.0, 0.1, "suffix:%") var air_end_pct := 9.0

