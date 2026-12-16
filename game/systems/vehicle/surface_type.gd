class_name SurfaceType
extends Resource
## What the ground is made of, and how that changes driving. Edit the values in
## game/data/surfaces/*.tres. Tag a StaticBody3D with one by setting its "surface"
## metadata to the resource; untagged ground uses RoverTuning.default_surface.
##
## Every number is relative to the handling Rover was tuned on (the flat test ground,
## "dirt"), so 1.0 grip and 1.0 fuel_factor mean "as tuned".

@export var display_name := "Dirt"
## What kind of ground this is, for tires that suit some ground better than others.
enum Kind { PAVED, LOOSE, ICE }
@export var kind := Kind.LOOSE
## Multiplies the tires' grip (wheel_friction_slip). Ice is far below 1.
@export_range(0.05, 2.0, 0.01) var grip := 1.0
## How much harder the tires can pull (drive force) than brake or corner, as a multiple of
## grip. Above 1 the rover gets up to speed more easily than it stops or turns (ice).
@export_range(0.5, 10.0, 0.05) var traction := 1.0
## Sideways grip of the front (steering) and rear tires, as multiples of grip. Equal
## values keep the rover's balance as tuned; a rear well below the front lets the tail step
## out and the rover drift (ice).
@export_range(0.1, 3.0, 0.01) var front_side_grip := 1.0
@export_range(0.1, 3.0, 0.01) var rear_side_grip := 1.0
## Ice and the like: the rover may drift up to this angle between its nose and where it is
## going before the drift help pushes the nose back (handbrake held: no limit, it can spin).
## 0 leaves the rover alone (grippy ground). See RoverTuning's Drift group.
@export_range(0.0, 120.0, 1.0, "suffix:°") var drift_max_deg := 0.0
## Extra drag from soft or broken ground, as a fraction of the rover's weight.
@export_range(0.0, 0.3, 0.001) var rolling_resistance := 0.0
## Multiplies the fuel burned by throttle and speed (not idle) on this surface.
@export_range(0.1, 4.0, 0.01) var fuel_factor := 1.0
## Tire wear per kilometre, relative to dirt (1.0). See game/data/condition.tres.
@export_range(0.0, 10.0, 0.05) var tire_wear := 1.0
## Chassis wear per kilometre from shaking over broken ground. 0 on smooth ground.
@export_range(0.0, 10.0, 0.05) var chassis_wear := 0.0
## Extra road rumble sent to a force feedback wheel at speed, 0..1.
@export_range(0.0, 1.0, 0.01) var rumble := 0.0
## Placeholder sound and dust (see systems/effects/). Loudness of the low tyre roar,
## of the gravel crackle / tyre hiss, and of tyre squeal when a wheel slips, 1 = dirt.
@export_range(0.0, 3.0, 0.05) var sound_hum := 1.0
@export_range(0.0, 3.0, 0.05) var sound_grit := 1.0
@export_range(0.0, 3.0, 0.05) var sound_skid := 0.4
## How much dust (or spray, or ice powder) the tyres throw, 0..1, and its colour.
@export_range(0.0, 1.0, 0.01) var dust := 0.6
@export var dust_color := Color(0.62, 0.54, 0.48, 0.35)
## Show a cabin prompt the first time the rover drives onto this surface in a while.
@export var warn_on_enter := false
@export_multiline var warning := ""
## Colour of the traction lamp in the cabin.
@export var lamp_color := Color("b98cff")
