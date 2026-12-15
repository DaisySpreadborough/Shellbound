class_name DroneTuning
extends Resource
## Drone camera numbers. Edit the values in game/data/drone.tres, not here.

## Fuel to charge the drone for one flight.
@export_range(0.0, 10.0, 0.1, "suffix:L") var fuel_cost_l := 0.8
## How long one flight lasts.
@export_range(1.0, 60.0, 0.5, "suffix:s") var flight_seconds := 12.0
## Where it hovers: this high, and this far behind the rover.
@export_range(2.0, 100.0, 0.5, "suffix:m") var height_m := 22.0
@export_range(2.0, 100.0, 0.5, "suffix:m") var distance_m := 20.0
## Seconds to climb from the roof to its hover point.
@export_range(0.1, 5.0, 0.1, "suffix:s") var climb_seconds := 1.5
## Orbit speed with the right stick, degrees per second.
@export_range(10.0, 360.0, 5.0) var orbit_speed_deg := 90.0
