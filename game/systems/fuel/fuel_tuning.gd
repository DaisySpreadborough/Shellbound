class_name FuelTuning
extends Resource
## Tunable fuel numbers. Edit the values in game/data/fuel.tres, not here.

## Full tank, in litres.
@export_range(1.0, 500.0, 0.5, "suffix:L") var capacity_l: float = 60.0
## Fuel in the tank when a run starts.
@export_range(0.0, 500.0, 0.5, "suffix:L") var start_l: float = 60.0
## Burn with the engine running and no throttle.
@export_range(0.0, 1.0, 0.001, "suffix:L/s") var idle_burn_lps: float = 0.02
## Extra burn at full throttle, scaled linearly by throttle input.
@export_range(0.0, 2.0, 0.001, "suffix:L/s") var throttle_burn_lps: float = 0.16
## Extra burn per m/s of speed (rolling resistance and drag, roughly).
@export_range(0.0, 0.1, 0.0001, "suffix:L/s per m/s") var speed_burn_lps: float = 0.0015
## Extra driving burn per tonne of cargo, as a fraction (0.25 = a quarter more per tonne).
## Surfaces add their own factor on top (game/data/surfaces/).
@export_range(0.0, 2.0, 0.01) var load_burn_per_tonne: float = 0.25
## Economy assumed before the car has driven far enough to measure its own.
@export_range(1.0, 2000.0, 1.0, "suffix:m/L") var nominal_m_per_l: float = 250.0
## How quickly the range estimate follows recent driving. Lower is steadier.
@export_range(0.001, 1.0, 0.001) var estimate_smoothing: float = 0.05
## Below this fraction of a full tank the gauge warns.
@export_range(0.0, 1.0, 0.01) var low_fraction: float = 0.2
