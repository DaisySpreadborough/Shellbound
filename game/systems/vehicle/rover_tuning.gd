class_name RoverTuning
extends Resource
## Tunable handling numbers. Edit the values in game/data/rover.tres, not here.

@export_group("Body")
@export_range(200.0, 6000.0, 10.0, "suffix:kg") var mass_kg: float = 1800.0
## Centre of mass height above the body origin (the wheel hubs sit at 0.45, the ground about
## 0.35 below the origin). Higher tips over sooner. At 0.45 the rover goes over somewhere
## past 55° of lean, or with a hard yank of the wheel on a slope.
@export_range(-0.5, 1.5, 0.01, "suffix:m") var center_of_mass_height: float = 0.45

@export_group("Engine and brakes")
## Engine force at full throttle, shared by the driven (rear) wheels.
@export_range(0.0, 20000.0, 10.0, "suffix:N") var engine_force: float = 5400.0
## Extra pulling force at a crawl, for climbs and obstacles; fades out by crawl_speed_mps.
@export_range(0.0, 20000.0, 10.0, "suffix:N") var crawl_force: float = 6000.0
@export_range(0.5, 20.0, 0.5, "suffix:m/s") var crawl_speed_mps: float = 5.0
## Drive all four wheels (true) or only the rear pair.
@export var all_wheel_drive := true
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
## Keyboard and gamepad only (a racing wheel steers one to one):
## Steering lock left at top speed, as a fraction of max_steer_rad.
@export_range(0.05, 1.0, 0.01) var steer_at_top_speed: float = 0.2
## How fast the wheels turn toward the input at a standstill, in rad/s.
@export_range(0.1, 20.0, 0.1) var steer_speed: float = 2.5
## Turn-in speed left at top speed, as a fraction of steer_speed.
@export_range(0.05, 1.0, 0.01) var steer_speed_at_top_speed: float = 0.4
## Stick response curve: 1 is linear; higher makes small stick movements gentler.
@export_range(1.0, 4.0, 0.05) var stick_curve: float = 1.8

@export_group("Drift")
## Only on surfaces with a drift_max_deg (ice). How hard the nose is pulled back once the
## slide goes past that angle, in °/s² of yaw per degree over.
@export_range(0.0, 50.0, 0.5) var drift_return := 10.0
## Steering against the slide (countersteer) calms the spin: the share of yaw rate taken
## off per second at full opposite lock.
@export_range(0.0, 10.0, 0.1) var countersteer_catch := 2.0
## Steering into a turn on ice kicks the tail out: extra yaw rate per second at full lock,
## in °/s², fading in with speed up to 10 m/s.
@export_range(0.0, 200.0, 1.0) var drift_kick := 30.0

@export_group("Wheels")
## Sideways tire grip on the surface the car was tuned on. Surfaces multiply this.
@export_range(0.1, 10.0, 0.05) var wheel_friction_slip: float = 1.45
## Most drive or brake force one tire can put down before it breaks loose, as a multiple of
## the weight on it (a friction coefficient). Surfaces multiply this. Past it, a driven tire
## spins and a braked tire locks up.
@export_range(0.1, 3.0, 0.01) var tire_grip_g: float = 1.1
## Grip left once a tire is spinning or sliding, as a fraction of tire_grip_g. Below 1, so
## flooring it on ice pulls less than feathering the throttle, and a locked tire stops slower.
@export_range(0.1, 1.0, 0.01) var slide_grip: float = 0.7
## Sideways grip left while a tire spins (rear wheelspin is what swings the tail out).
@export_range(0.0, 1.0, 0.01) var spin_side_grip: float = 0.35
## Below this ground speed a locked tire holds still instead of sliding.
@export_range(0.1, 3.0, 0.05, "suffix:m/s") var lock_min_speed: float = 0.6
## Surface used for ground that has no "surface" metadata.
@export var default_surface: SurfaceType
@export_range(1.0, 200.0, 0.5) var suspension_stiffness: float = 45.0
@export_range(0.01, 1.0, 0.01, "suffix:m") var suspension_travel: float = 0.25
## Strongest push one wheel's spring can give; must exceed a quarter of the car's weight.
@export_range(100.0, 50000.0, 100.0, "suffix:N") var suspension_max_force: float = 12000.0
@export_range(0.0, 10.0, 0.05) var damping_compression: float = 1.6
@export_range(0.0, 10.0, 0.05) var damping_relaxation: float = 2.2
## How much the tires' sideways grip leans the body in a turn: 1 is physical, lower damps
## body roll and makes rollovers harder. Godot's vehicle uses this to stop easy flips.
@export_range(0.0, 1.0, 0.01) var roll_influence: float = 0.5
