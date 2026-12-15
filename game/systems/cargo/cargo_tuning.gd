class_name CargoTuning
extends Resource
## Cargo and food numbers. Edit the values in game/data/cargo.tres, not here.

@export_range(0.0, 50.0, 0.5, "suffix:kg") var ration_kg := 3.0
@export_range(0.0, 100.0, 0.5, "suffix:kg") var repair_kit_kg := 12.0
## What the rover carries when a run starts.
@export_range(0, 20) var start_rations := 1
@export_range(0, 20) var start_repair_kits := 1
