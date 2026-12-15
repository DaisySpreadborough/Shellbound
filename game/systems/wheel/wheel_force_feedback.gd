class_name WheelForceFeedback
extends Node
## Turns what the rover's tires and suspension are doing into racing wheel forces.
## Child of a Rover. Does nothing without a force feedback wheel.

@export var tuning: ForceFeedbackTuning

## Last computed outputs, for the HUD debug readout and tests.
var steering_force := 0.0
var rumble := 0.0
var damper := 0.0
var spring := 0.0

var _rover: Rover
var _front: Array[VehicleWheel3D] = []
var _all: Array[VehicleWheel3D] = []
var _last_lengths := {}
var _last_velocity := Vector3.ZERO
var _impact := 0.0
var _impact_sign := 1.0


func _ready() -> void:
	if tuning == null:
		tuning = ForceFeedbackTuning.new()
	_rover = get_parent() as Rover
	assert(_rover != null, "WheelForceFeedback must be a child of a Rover")
	for child in _rover.get_children():
		if child is VehicleWheel3D:
			_all.append(child)
			if child.use_as_steering:
				_front.append(child)


func _physics_process(delta: float) -> void:
	compute(delta)
	var wheels := get_node_or_null(^"/root/WheelManager")
	if wheels == null or not wheels.has_force_feedback() or wheels.suspended:
		return
	wheels.set_steering_force(steering_force)
	wheels.set_damper(damper)
	wheels.set_spring(spring)
	wheels.set_rumble(rumble, tuning.rumble_period_ms)


func _exit_tree() -> void:
	var wheels := get_node_or_null(^"/root/WheelManager")
	if wheels:
		wheels.stop_forces()


## How much the front tires can still steer: 1 gripping, less spinning, little locked.
func _front_tire_feel() -> float:
	var feel := 0.0
	for wheel in _front:
		match _rover.tire_state(wheel):
			Rover.Tire.GRIP: feel += 1.0
			Rover.Tire.SPIN: feel += 0.4
			Rover.Tire.LOCKED: feel += 0.1
	return feel / maxi(_front.size(), 1)


## Works out the forces for this frame. Public so tests can run it without a wheel.
func compute(delta: float) -> void:
	var speed := absf(_rover.forward_speed)
	var speed_ramp := clampf(speed / tuning.full_force_speed, 0.0, 1.0)

	# Self-aligning torque: the front tires pull the wheel toward the direction the car
	# is actually moving. It builds with slip angle, then fades as they lose grip.
	var align := 0.0
	var grounded := 0
	var grip := 0.0
	for wheel in _front:
		if wheel.is_in_contact():
			grounded += 1
			grip += wheel.get_skidinfo()
	if grounded > 0:
		grip /= grounded
		var axle := Vector3.ZERO
		for wheel in _front:
			axle += wheel.global_position
		axle /= _front.size()
		var v := _rover.linear_velocity + _rover.angular_velocity.cross(axle - _rover.global_position)
		var steer_basis := _rover.global_basis * Basis(Vector3.UP, _rover.steering)
		var along := v.dot(steer_basis.z)
		var side := v.dot(steer_basis.x)
		var slip := atan2(side, maxf(absf(along), 1.0))  # + when sliding toward the left
		var peak := deg_to_rad(tuning.align_peak_slip_deg)
		var x := absf(slip) / peak
		var curve := sin(minf(x, 1.0) * PI / 2.0) if x <= 1.0 else maxf(0.25, 1.0 - (x - 1.0) * 0.5)
		align = signf(slip) * curve * tuning.align_gain * grip * speed_ramp
		# Slippery ground (ice) goes light in the hands, and a locked or spinning front
		# tire has almost nothing left to pull the wheel straight.
		align *= minf(_rover.surface_grip, 1.0) * _front_tire_feel()
	var centering := -_rover.steer_fraction() * tuning.centering_gain * speed_ramp * (1.0 if grounded > 0 else 0.0)

	# Impacts: sudden changes in the body's velocity jolt the wheel.
	var accel := (_rover.linear_velocity - _last_velocity) / maxf(delta, 0.0001)
	_last_velocity = _rover.linear_velocity
	if accel.length() > tuning.impact_threshold:
		_impact = minf(1.0, accel.length() / (tuning.impact_threshold * 3.0))
		_impact_sign = signf(accel.dot(_rover.global_basis.x)) if absf(accel.dot(_rover.global_basis.x)) > 1.0 else -_impact_sign
	_impact = move_toward(_impact, 0.0, delta * 6.0)

	steering_force = clampf(align + centering + _impact * _impact_sign * tuning.impact_gain, -1.0, 1.0)

	# Road rumble from how fast the suspension is moving.
	var travel := 0.0
	for wheel in _all:
		var length := wheel.wheel_rest_length
		if wheel.is_in_contact():
			length = (wheel.global_position - wheel.get_contact_point()).dot(_rover.global_basis.y) - wheel.wheel_radius
		if _last_lengths.has(wheel):
			travel += absf(length - _last_lengths[wheel])
		_last_lengths[wheel] = length
	var target_rumble := travel / maxf(delta, 0.0001) * tuning.rumble_gain
	# Broken ground buzzes through the wheel even when the suspension barely moves.
	target_rumble = clampf(target_rumble + _rover.surface_rumble * speed_ramp, 0.0, 1.0)
	# Tires spinning or skidding judder through the column.
	var slipping := _rover.spinning_wheels + _rover.locked_wheels
	if slipping > 0:
		target_rumble = clampf(target_rumble + tuning.slip_rumble * slipping / _all.size(), 0.0, 1.0)
	rumble = lerpf(rumble, target_rumble, 0.3)

	# Weight: a light spring when parked, damping always, heavy with the engine off.
	spring = tuning.parked_spring * (1.0 - speed_ramp)
	damper = tuning.damper + (0.0 if _rover.engine_running else tuning.engine_off_damper)
