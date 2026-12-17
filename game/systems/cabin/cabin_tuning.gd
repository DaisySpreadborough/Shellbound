class_name CabinTuning
extends Resource
## The cabin's moving parts and dash screens. Edit the values in game/data/cabin.tres.

## How far the cabin's steering wheel turns, lock to lock, when steering with keys or a
## gamepad. With a racing wheel it matches that wheel's own lock (F1 setup), 1:1.
@export_range(90.0, 1080.0, 10.0, "suffix:°") var pad_wheel_lock_deg := 540.0

@export_group("Wipers")
## One full wiper sweep, out and back.
@export_range(0.4, 4.0, 0.05, "suffix:s") var wiper_period := 1.3
## How far the wipers swing from where they park.
@export_range(30.0, 150.0, 1.0, "suffix:°") var wiper_sweep_deg := 110.0
## How quickly running wipers clean their arcs (fraction per second).
@export_range(0.05, 4.0, 0.05) var wipe_rate := 0.6

@export_group("Glass")
## Dust on the glass at the start of a run (0 clean, 1 dirty).
@export_range(0.0, 1.5, 0.01) var start_dust := 0.6
## How fast dust builds on the glass per km driven, times the ground's dust.
@export_range(0.0, 2.0, 0.01) var dust_per_km := 0.25
## The most dust the glass can carry.
@export_range(0.1, 2.0, 0.01) var max_dust := 1.3

@export_group("Screens")
## How often the dash screens redraw.
@export_range(1.0, 60.0, 1.0, "suffix:Hz") var screen_hz := 12.0

@export_group("Head-up display")
## Where the windscreen display sits, seen from the driver's seat: the middle of it, in
## degrees below straight ahead.
@export_range(-30.0, 10.0, 0.5, "suffix:°") var head_up_pitch_deg := 1.0
## How far its middle sits toward the passenger side, in degrees: the driver's door
## pillar is close on the left, so the glass runs further to the right.
@export_range(-30.0, 30.0, 0.5, "suffix:°") var head_up_yaw_deg := 8.0
## How wide and tall it looks from the driver's seat.
@export_range(10.0, 80.0, 0.5, "suffix:°") var head_up_width_deg := 64.0
@export_range(5.0, 30.0, 0.5, "suffix:°") var head_up_height_deg := 25.0
## How bright the projection is on the glass.
@export_range(0.2, 3.0, 0.05) var head_up_brightness := 1.5
