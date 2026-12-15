class_name Rover
extends VehicleBody3D
## The player's rover: reads driving input and drives the wheels.
## Handling numbers live in a RoverTuning resource (game/data/rover.tres).

signal stalled  ## The engine stopped because the tank ran dry.
## The ground under most of the wheels changed (road, dirt, rough, ice...).
signal surface_changed(surface: SurfaceType)

@export var tuning: RoverTuning

## Set false to stop the engine (empty tank, cutscenes). Steering and brakes still work.
var engine_running := true:
	set(value):
		if engine_running and not value:
			stalled.emit()
		engine_running = value

## Throttle actually applied this physics frame, 0..1. Fuel burn reads this.
var throttle := 0.0
## Signed speed along the car's forward axis (+Z for VehicleBody3D), in m/s. Negative when reversing.
var forward_speed := 0.0

## Weight carried on top of the bare rover (salvage, spare parts). Adds to mass and fuel burn.
var cargo_kg := 0.0:
	set(value):
		cargo_kg = maxf(value, 0.0)
		if tuning:
			mass = tuning.mass_kg + cargo_kg

## The surface under most of the grounded wheels. Keeps the last one while airborne.
var surface: SurfaceType
## Average grip multiplier of the grounded wheels' surfaces (1 = as tuned).
var surface_grip := 1.0
## Average fuel multiplier of the grounded wheels' surfaces (1 = as tuned).
var surface_fuel_factor := 1.0
## Average extra rumble of the grounded wheels' surfaces, for force feedback.
var surface_rumble := 0.0
## How many wheels touch the ground this frame.
var grounded_wheels := 0

var _wheels: Array[VehicleWheel3D] = []
var _driven_count := 0
var _steer := 0.0
var _wheel_grip := {}  # VehicleWheel3D -> grip multiplier of the ground under it
## Lets tests and later systems (autopilot, cutscenes) drive without the keyboard.
var input_override: Callable


func _ready() -> void:
	if tuning == null:
		tuning = RoverTuning.new()
	if tuning.default_surface == null:
		tuning.default_surface = SurfaceType.new()
	surface = tuning.default_surface
	for child in get_children():
		if child is VehicleWheel3D:
			_wheels.append(child)
	apply_tuning()


## Copy the tuning resource onto the body and wheels. Safe to call at runtime.
func apply_tuning() -> void:
	mass = tuning.mass_kg + cargo_kg
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, tuning.center_of_mass_height, 0.0)
	_driven_count = 0
	for wheel in _wheels:
		wheel.use_as_traction = tuning.all_wheel_drive or not wheel.use_as_steering
		if wheel.use_as_traction:
			_driven_count += 1
		wheel.wheel_friction_slip = tuning.wheel_friction_slip
		wheel.suspension_stiffness = tuning.suspension_stiffness
		wheel.suspension_travel = tuning.suspension_travel
		wheel.suspension_max_force = tuning.suspension_max_force
		wheel.damping_compression = tuning.damping_compression
		wheel.damping_relaxation = tuning.damping_relaxation
		wheel.wheel_roll_influence = tuning.roll_influence


func _physics_process(delta: float) -> void:
	var input := _read_input()
	var accel: float = input.accelerate
	var reverse: float = input.reverse
	var steer_input: float = input.steer
	var handbrake: bool = input.handbrake

	forward_speed = linear_velocity.dot(global_basis.z)
	_update_surfaces()
	var speed_fraction := clampf(absf(forward_speed) / tuning.top_speed_mps, 0.0, 1.0)

	if input.get("direct_steer", false):
		# A racing wheel sets the angle itself, one to one.
		_steer = steer_input * tuning.max_steer_rad
	else:
		# Keys and sticks: a gentle curve near centre, less lock and slower turn-in at speed.
		var shaped := signf(steer_input) * pow(absf(steer_input), tuning.stick_curve)
		var lock := tuning.max_steer_rad * lerpf(1.0, tuning.steer_at_top_speed, speed_fraction)
		var rate := tuning.steer_speed * lerpf(1.0, tuning.steer_speed_at_top_speed, speed_fraction)
		_steer = move_toward(_steer, shaped * lock, rate * delta)
	steering = _steer

	# Throttle and brakes. "Reverse" brakes while rolling forward, then reverses.
	var force := 0.0
	var brake_amount := 0.0
	throttle = 0.0
	if engine_running:
		if accel > 0.0:
			if forward_speed < -0.5:
				brake_amount = tuning.brake_force * accel
			else:
				throttle = accel
				var crawl := tuning.crawl_force * clampf(1.0 - absf(forward_speed) / tuning.crawl_speed_mps, 0.0, 1.0)
				force = accel * (tuning.engine_force * (1.0 - speed_fraction * speed_fraction) + crawl)
		elif reverse > 0.0:
			if forward_speed > 0.5:
				brake_amount = tuning.brake_force * reverse
			else:
				throttle = reverse
				var crawl := tuning.crawl_force * clampf(1.0 - absf(forward_speed) / tuning.crawl_speed_mps, 0.0, 1.0)
				force = -reverse * (tuning.reverse_force + crawl)
	elif accel > 0.0 or reverse > 0.0:
		brake_amount = tuning.brake_force * maxf(accel, reverse)

	if is_zero_approx(force) and is_zero_approx(brake_amount):
		brake_amount = tuning.coast_brake

	# Split the force across the driven wheels. Godot's vehicle model never lets a tire
	# slip under straight-line drive or braking, so a slippery surface (ice) also caps
	# how much force each tire can pass to the ground.
	var per_wheel := force / maxi(_driven_count, 1)
	for wheel in _wheels:
		var traction: float = minf(_wheel_grip.get(wheel, 1.0), 1.0)
		wheel.engine_force = per_wheel * traction if wheel.use_as_traction else 0.0
		var b := brake_amount
		if handbrake and not wheel.use_as_steering:
			b = maxf(b, tuning.handbrake_force)
		wheel.brake = b * traction


## The surface one wheel is touching, or null in the air.
func surface_under(wheel: VehicleWheel3D) -> SurfaceType:
	if not wheel.is_in_contact():
		return null
	var body := wheel.get_contact_body()
	if body and body.has_meta(&"surface"):
		var tagged = body.get_meta(&"surface")
		if tagged is SurfaceType:
			return tagged
	return tuning.default_surface


## Per-wheel grip from the ground under each tire, plus drag from soft ground.
func _update_surfaces() -> void:
	var counts := {}
	var grip_sum := 0.0
	var fuel_sum := 0.0
	var rumble_sum := 0.0
	var drag := 0.0
	grounded_wheels = 0
	for wheel in _wheels:
		var s := surface_under(wheel)
		if s == null:
			continue
		grounded_wheels += 1
		wheel.wheel_friction_slip = tuning.wheel_friction_slip * s.grip
		_wheel_grip[wheel] = s.grip
		counts[s] = counts.get(s, 0) + 1
		grip_sum += s.grip
		fuel_sum += s.fuel_factor
		rumble_sum += s.rumble
		drag += s.rolling_resistance
	if grounded_wheels == 0:
		return
	surface_grip = grip_sum / grounded_wheels
	surface_fuel_factor = fuel_sum / grounded_wheels
	surface_rumble = rumble_sum / grounded_wheels
	# Most wheels wins; on a tie, the slipperier surface (that is what the driver feels).
	var best: SurfaceType = null
	for s: SurfaceType in counts:
		if best == null or counts[s] > counts[best] or (counts[s] == counts[best] and s.grip < best.grip):
			best = s
	if best != surface:
		surface = best
		surface_changed.emit(surface)
	# Rolling resistance: a quarter of the weight per wheel, opposing ground speed.
	var ground_velocity := linear_velocity - global_basis.y * linear_velocity.dot(global_basis.y)
	var speed := ground_velocity.length()
	if drag > 0.0 and speed > 0.05:
		var weight := mass * 9.8 / _wheels.size()
		apply_central_force(-ground_velocity / speed * drag * weight * minf(speed, 1.0))


## Steering as a fraction of full lock, -1 (right) to 1 (left). Force feedback reads this.
func steer_fraction() -> float:
	return _steer / tuning.max_steer_rad if tuning.max_steer_rad > 0.0 else 0.0


func _read_input() -> Dictionary:
	if input_override.is_valid():
		return input_override.call()
	var input := {
		accelerate = Input.get_action_strength(&"accelerate"),
		reverse = Input.get_action_strength(&"brake_reverse"),
		steer = Input.get_axis(&"steer_right", &"steer_left"),
		handbrake = Input.is_action_pressed(&"handbrake"),
	}
	var wheels := get_node_or_null(^"/root/WheelManager")
	if wheels and wheels.has_wheel():
		var w: Dictionary = wheels.read_controls()
		input.accelerate = maxf(input.accelerate, w.accelerate)
		input.reverse = maxf(input.reverse, w.reverse)
		input.handbrake = input.handbrake or w.handbrake
		if is_zero_approx(input.steer):  # keys still steer if pressed
			input.steer = w.steer
			input.direct_steer = true
	return input
