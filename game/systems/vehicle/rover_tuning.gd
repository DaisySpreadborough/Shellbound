class_name RoverTuning
extends Resource
## Tunable handling numbers. Edit the values in game/data/rover.tres, not here.

@export_group("Body")
@export_range(200.0, 6000.0, 10.0, "suffix:kg") var mass_kg: float = 1800.0

@export_group("Engine and brakes")
## Engine force at full throttle, shared by the driven (rear) wheels.
@export_range(0.0, 20000.0, 10.0, "suffix:N") var engine_force: float = 5400.0
## Engine force when reversing.
@export_range(0.0, 20000.0, 10.0, "suffix:N") var reverse_force: float = 2200.0
## Top speed; engine force fades to zero as the car approaches it.
@export_range(1.0, 100.0, 0.5, "suffix:m/s") var top_speed_mps: float = 26.0
@export_range(0.0, 200.0, 0.5) var brake_force: float = 40.0
@export_range(0.0, 200.0, 0.5) var handbrake_force: float = 80.0
## Light braking when coasting, so the car settles instead of rolling forever.
@export_range(0.0, 20.0, 0.1) var coast_brake: float = 1.5

@export_group("Steering")
@export_range(0.0, 1.0, 0.01, "suffix:rad") var max_steer_rad: float = 0.5
## Steering lock left at top speed, as a fraction of max_steer_rad.
@export_range(0.05, 1.0, 0.01) var steer_at_top_speed: float = 0.35
## How fast the wheels turn toward the input, in rad/s.
@export_range(0.1, 20.0, 0.1) var steer_speed: float = 3.0

@export_group("Wheels")
@export_range(0.1, 10.0, 0.05) var wheel_friction_slip: float = 2.6
@export_range(1.0, 200.0, 0.5) var suspension_stiffness: float = 45.0
@export_range(0.01, 1.0, 0.01, "suffix:m") var suspension_travel: float = 0.25
## Strongest push one wheel's spring can give; must exceed a quarter of the car's weight.
@export_range(100.0, 50000.0, 100.0, "suffix:N") var suspension_max_force: float = 12000.0
@export_range(0.0, 10.0, 0.05) var damping_compression: float = 1.6
@export_range(0.0, 10.0, 0.05) var damping_relaxation: float = 2.2
@export_range(0.0, 1.0, 0.01) var roll_influence: float = 0.15
