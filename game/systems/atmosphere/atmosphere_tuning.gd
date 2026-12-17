class_name AtmosphereTuning
extends Resource
## Tunables for the air (Atmosphere): ground haze, headlights, and the air inside the
## freezers and ovens. Lives in data/atmosphere.tres.

@export_group("Ground haze")
## Dust hanging low round the rover, in volumetric fog (off on Low quality).
@export_range(0.0, 0.2, 0.001) var haze_density := 0.014
## Metres over which the haze thins upward from the ground.
@export_range(1.0, 60.0, 0.5, "suffix:m") var haze_falloff := 4.5
## Side of the box of haze that follows the camera.
@export_range(40.0, 600.0, 10.0, "suffix:m") var haze_size := 300.0
@export var haze_color := Color(0.86, 0.82, 0.84)

@export_group("Headlights")
## H toggles them. Two lamps on the front beam.
@export var headlights_on := true
@export_range(0.0, 40.0, 0.1) var headlight_energy := 9.0
@export_range(5.0, 200.0, 1.0, "suffix:m") var headlight_range := 80.0
@export_range(5.0, 80.0, 0.5, "suffix:°") var headlight_angle := 26.0
## How strongly the beams light the dust (volumetric fog).
@export_range(0.0, 20.0, 0.1) var headlight_beam := 3.0
@export var headlight_color := Color(1.0, 0.93, 0.82)

@export_group("Halls")
## Seconds to get used to a hall's air on the way in or out.
@export_range(0.1, 10.0, 0.1, "suffix:s") var hall_blend_s := 2.5
@export_range(0.0, 0.3, 0.001) var freezer_density := 0.004
@export var freezer_mist := Color(0.84, 0.92, 1.0)
@export_range(0.0, 0.3, 0.001) var oven_density := 0.0035
@export var oven_haze := Color(0.75, 0.55, 0.45)
@export var oven_glow := Color(1.0, 0.4, 0.12)
@export_range(0.0, 2.0, 0.01) var oven_glow_energy := 0.35
## Breath on the glass of a cold cab: seconds between breaths.
@export_range(1.0, 10.0, 0.1, "suffix:s") var breath_every_s := 3.6
## Ice crystals glinting in the air of a freezer, round the rover.
@export_range(0, 4000, 10) var ice_crystals := 900
## Sparks and embers rising in an oven, round the rover.
@export_range(0, 4000, 10) var embers := 260
## How much the view wobbles in an oven's heat (fraction of the screen).
@export_range(0.0, 0.05, 0.0005) var shimmer := 0.006
