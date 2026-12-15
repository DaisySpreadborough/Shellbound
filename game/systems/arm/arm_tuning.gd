class_name ArmTuning
extends Resource
## Robot arm numbers. Edit the values in game/data/arm.tres, not here.

## How far from the rover's centre the arm can reach a crate.
@export_range(2.0, 30.0, 0.5, "suffix:m") var reach_m := 10.0
## The rover must be slower than this to use the arm.
@export_range(0.1, 5.0, 0.1, "suffix:m/s") var max_speed_mps := 1.0
@export_range(0.5, 30.0, 0.5, "suffix:s") var salvage_seconds := 4.0
@export_range(0.5, 60.0, 0.5, "suffix:s") var repair_seconds := 6.0
## Health one repair kit gives back to a part.
@export_range(0.05, 1.0, 0.01) var kit_repair := 0.35
@export_range(0.5, 30.0, 0.5, "suffix:s") var recover_seconds := 5.0
## Fuel the arm burns levering and winching the rover free, or back onto its wheels.
@export_range(0.0, 30.0, 0.5, "suffix:L") var recover_fuel_l := 6.0
## Field repairs take this many times longer when the driver hasn't eaten.
@export_range(1.0, 5.0, 0.1) var hungry_time_scale := 2.0
