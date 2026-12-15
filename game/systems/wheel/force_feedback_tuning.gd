class_name ForceFeedbackTuning
extends Resource
## Force feedback feel. Edit the values in game/data/force_feedback.tres.
## All forces are fractions of the wheel's maximum, before the per-wheel strength.

@export_group("Self-aligning")
## Pull toward the direction of travel from front tire slip (the main road feel).
@export_range(0.0, 2.0, 0.01) var align_gain := 0.9
## Slip angle where the pull peaks; past it the tires let go and the wheel goes light.
@export_range(1.0, 30.0, 0.5, "suffix:°") var align_peak_slip_deg := 6.0
## Caster-style return to centre, scaled by steering angle.
@export_range(0.0, 1.0, 0.01) var centering_gain := 0.25
## Speed where the self-aligning forces reach full strength.
@export_range(0.5, 40.0, 0.5, "suffix:m/s") var full_force_speed := 10.0

@export_group("Weight")
## Light spring that holds the wheel near centre when parked.
@export_range(0.0, 1.0, 0.01) var parked_spring := 0.15
## Steering weight from tire scrub and the steering rack.
@export_range(0.0, 1.0, 0.01) var damper := 0.12
## Extra weight with the engine off: no power steering.
@export_range(0.0, 1.0, 0.01) var engine_off_damper := 0.45

@export_group("Road")
## Vibration from suspension movement: rough ground, bumps.
@export_range(0.0, 2.0, 0.01) var rumble_gain := 0.35
@export_range(10, 200, 1, "suffix:ms") var rumble_period_ms := 35
## Body acceleration above this counts as an impact and jolts the wheel.
@export_range(5.0, 100.0, 1.0, "suffix:m/s²") var impact_threshold := 30.0
@export_range(0.0, 1.0, 0.01) var impact_gain := 0.6
## Judder when tires spin or lock up, at all four wheels slipping.
@export_range(0.0, 1.0, 0.01) var slip_rumble := 0.25
