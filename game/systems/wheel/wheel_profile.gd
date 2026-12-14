class_name WheelProfile
extends Resource
## How one racing wheel's axes and buttons map to driving controls, and how strong its
## force feedback is. Made by the wheel setup screen (F1) and saved per wheel in
## user://wheels/. Built-in starting profiles live in game/data/wheels/.

## Identifies the wheel: "vvvv:pppp" USB vendor and product ids in hex, or its name.
@export var device_key := ""
@export var device_name := ""
## False for a built-in guess the player has not confirmed with the setup screen.
@export var calibrated := false

@export_group("Steering")
@export var steer_axis := 0
## Raw axis value with the wheel turned fully left, and fully right.
@export var steer_left := -1.0
@export var steer_right := 1.0
## Wheel rotation (degrees, lock to lock) that maps to the rover's full steering lock.
## Match the range set in the wheel's driver (900 for a G27) for 1:1 steering.
@export_range(90.0, 1080.0, 10.0, "suffix:°") var steer_lock_deg := 900.0
## The wheel's own rotation range, lock to lock, as set in its driver.
@export_range(90.0, 1080.0, 10.0, "suffix:°") var wheel_range_deg := 900.0
@export_range(0.0, 0.2, 0.005) var steer_deadzone := 0.0

@export_group("Pedals")
@export var throttle_axis := 1
@export var throttle_rest := 1.0
@export var throttle_full := -1.0
@export var brake_axis := 2
@export var brake_rest := 1.0
@export var brake_full := -1.0
@export_range(0.0, 0.3, 0.01) var pedal_deadzone := 0.04

@export_group("Buttons")
## -1 means unassigned.
@export var handbrake_button := -1
@export var look_reset_button := -1
@export var restart_button := -1

@export_group("Force feedback")
@export_range(0.0, 1.0, 0.01) var ffb_strength := 0.7
## Flip if the setup screen's push test turns the wheel the wrong way.
@export var ffb_invert := false


## Steering from -1 (full right) to 1 (full left), the rover's sign convention.
func steer_from(raw: float) -> float:
	var center := (steer_left + steer_right) / 2.0
	var half := (steer_left - steer_right) / 2.0
	if is_zero_approx(half):
		return 0.0
	var turned := (raw - center) / half  # +1 at full left
	if absf(turned) < steer_deadzone:
		return 0.0
	return clampf(turned * wheel_range_deg / steer_lock_deg, -1.0, 1.0)


func pedal_from(raw: float, rest: float, full: float) -> float:
	if is_equal_approx(rest, full):
		return 0.0
	var amount := clampf((raw - rest) / (full - rest), 0.0, 1.0)
	return 0.0 if amount < pedal_deadzone else (amount - pedal_deadzone) / (1.0 - pedal_deadzone)


## +1 when a positive force level should be sent to push the wheel left.
func ffb_left_sign() -> float:
	# SDL pushes toward the positive end of the steering axis for a positive level.
	var sign := 1.0 if steer_left > steer_right else -1.0
	return -sign if ffb_invert else sign
