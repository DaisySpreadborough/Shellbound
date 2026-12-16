class_name EffectsTuning
extends Resource
## Engine speed, dust, body motion and camera shake for the rover's effects.
## Edit the values in game/data/effects.tres. Sound levels are on AudioTuning
## (game/data/audio.tres). Per-ground sound and dust live on each SurfaceType
## (sound_hum, sound_grit, sound_skid, dust, dust_color).

@export_group("Engine")
## Engine speed at idle and at the rev limit, in rpm. The engine is a big, slow-revving
## V8; its sound loops cover 650 to 3800 rpm (art/audio/sb_engine.py), so keep these in
## that range or regenerate the loops.
@export_range(400.0, 2000.0, 10.0) var idle_rpm := 650.0
@export_range(2000.0, 9000.0, 50.0) var max_rpm := 3600.0
## Gears the gearbox steps through between standstill and top speed.
@export_range(1, 8, 1) var gears := 4
## How much the revs flare when the throttle goes down (fraction of the rev range).
@export_range(0.0, 1.0, 0.01) var throttle_flare := 0.25
## How quickly the revs follow their target (per second). A heavy flywheel: not too fast.
@export_range(0.5, 30.0, 0.5) var rev_rate := 5.0

@export_group("Knocks")
## Body acceleration (m/s²) that counts as a knock: plays a thud and kicks the camera.
@export_range(5.0, 200.0, 1.0) var impact_threshold := 35.0

@export_group("Dust and spray")
## Ground speed (m/s) at which the tyres throw the most dust.
@export_range(1.0, 60.0, 0.5) var dust_full_speed := 18.0
## Extra dust while a tyre spins or slides, as a fraction of full.
@export_range(0.0, 2.0, 0.05) var slip_dust := 0.8
## Drifting motes in the air, which streak past the windows at speed.
@export_range(0, 2000, 10) var air_motes := 400

@export_group("Body motion")
## Visual only: the hull and cabin lean on their springs, the physics body does not, so
## handling is unchanged. Degrees of roll per g of cornering, and of pitch per g of
## acceleration or braking (nose up when pulling away, nose down when braking).
@export_range(0.0, 15.0, 0.1) var body_roll_deg_per_g := 6.0
@export_range(0.0, 15.0, 0.1) var body_pitch_deg_per_g := 3.5
## Most the body leans either way, in degrees.
@export_range(0.0, 20.0, 0.5) var body_max_lean_deg := 8.0
## How springy the lean is: natural frequency (Hz) and damping (1 = no overshoot).
@export_range(0.2, 6.0, 0.05) var body_spring_hz := 1.6
@export_range(0.05, 2.0, 0.05) var body_damping := 0.45
## Height of the point the body rolls about, in metres above the rover's origin.
@export_range(-1.0, 2.0, 0.05) var body_roll_centre := 0.45
## The driver's head swings out a little in corners and nods under braking, on top of
## the body's lean, in degrees per g.
@export_range(0.0, 10.0, 0.1) var head_sway_deg_per_g := 2.5
@export_range(0.0, 0.2, 0.005) var head_slide_m_per_g := 0.05

@export_group("Camera")
## Multiplies all camera shake. 0 turns it off.
@export_range(0.0, 3.0, 0.05) var camera_shake := 1.0
## Shake (degrees) at full speed on rough ground, before the surface's rumble.
@export_range(0.0, 3.0, 0.01) var road_shake_deg := 0.25
## Engine shiver at idle, in degrees.
@export_range(0.0, 1.0, 0.005) var idle_shake_deg := 0.04
## Shake from a hard knock, in degrees.
@export_range(0.0, 10.0, 0.1) var impact_shake_deg := 2.5
## Field of view added at top speed, for a sense of pace.
@export_range(0.0, 20.0, 0.5) var speed_fov_deg := 6.0
