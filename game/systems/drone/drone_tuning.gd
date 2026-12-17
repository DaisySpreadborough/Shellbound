class_name DroneTuning
extends Resource
## Drone camera numbers. Edit the values in game/data/drone.tres, not here.

## Fuel to charge the drone for one flight.
@export_range(0.0, 10.0, 0.1, "suffix:L") var fuel_cost_l := 0.8
## How long one flight lasts.
@export_range(1.0, 60.0, 0.5, "suffix:s") var flight_seconds := 12.0
## Where it hovers: this high, and this far behind the rover. Low and far back gives a
## shallow view that shows what's around and ahead; high and close looks straight down.
@export_range(2.0, 100.0, 0.5, "suffix:m") var height_m := 9.0
@export_range(2.0, 100.0, 0.5, "suffix:m") var distance_m := 24.0
## It looks at a point this high above the rover rather than at the rover itself, which
## tilts the view up toward the horizon and puts the rover in the lower part of the frame.
@export_range(0.0, 20.0, 0.5, "suffix:m") var aim_above_m := 3.0
## Closest it gets to whatever is between it and the rover (hills, walls) before it's
## pulled in front of it, so the view isn't blocked.
@export_range(0.0, 5.0, 0.1, "suffix:m") var clearance_m := 1.0
## Seconds to climb from the roof to its hover point.
@export_range(0.1, 5.0, 0.1, "suffix:s") var climb_seconds := 1.5
## Orbit speed with the right stick, degrees per second.
@export_range(10.0, 360.0, 5.0) var orbit_speed_deg := 90.0
## How far the view drifts as the drone hovers, in degrees.
@export_range(0.0, 5.0, 0.05) var sway_deg := 0.6
