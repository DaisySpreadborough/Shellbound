class_name Rover
extends VehicleBody3D
## The player's rover: reads driving input and drives the wheels.
## Handling numbers live in a RoverTuning resource (game/data/rover.tres).

signal stalled  ## The engine stopped because the tank ran dry.
## The ground under most of the wheels changed (road, dirt, rough, ice...).
signal surface_changed(surface: SurfaceType)

## What a tire is doing: holding the ground, spinning under power, or locked and sliding.
enum Tire { GRIP, SPIN, LOCKED }
## Up axis below this (about 70° of roll or pitch) counts as rolled over.
const TIPPED_UP_Y := 0.35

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

## Named loads that add up into cargo_kg (cargo hold, fitted parts). See set_load().
var _loads := {}

## Other systems scale the tires and engine through these. At their defaults the rover
## drives exactly as tuned. grip_modifier takes a SurfaceType and returns a grip multiplier
## (fitted tires, tire wear); power_scale multiplies engine force (engine damage).
var grip_modifier: Callable
var power_scale := 1.0
## While true the rover ignores driving input and holds the handbrake (robot arm at work,
## shelter screen open).
var parked := false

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
## Angle between where the nose points and where the rover is going, in degrees: positive
## when the rover slides to the left of its nose. 0 when slow or airborne.
var drift_angle := 0.0
## Tires spinning under power / locked under braking this frame.
var spinning_wheels := 0
var locked_wheels := 0

var _wheels: Array[VehicleWheel3D] = []
var _driven_count := 0
var _steer := 0.0
var _wheel_grip := {}  # VehicleWheel3D -> grip multiplier of the ground under it
var _wheel_surface := {}  # VehicleWheel3D -> SurfaceType under it (kept while airborne)
var _tire := {}  # VehicleWheel3D -> Tire
var _spin_rate := {}  # VehicleWheel3D -> extra wheel turn speed from slip, rad/s
var _spin_angle := {}  # VehicleWheel3D -> extra wheel turn from slip, for the wheel mesh
var _mesh_rest := {}  # VehicleWheel3D -> its mesh's transform with no extra turn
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
			_tire[child] = Tire.GRIP
			_spin_rate[child] = 0.0
			_spin_angle[child] = 0.0
			var mesh := child.get_node_or_null(^"Mesh") as Node3D
			if mesh:
				_mesh_rest[child] = mesh.transform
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

	if parked:
		accel = 0.0
		reverse = 0.0
		steer_input = 0.0
		handbrake = true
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

	_drift(steer_input, handbrake, delta)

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
				force = accel * (tuning.engine_force * (1.0 - speed_fraction * speed_fraction) + crawl) * power_scale
		elif reverse > 0.0:
			if forward_speed > 0.5:
				brake_amount = tuning.brake_force * reverse
			else:
				throttle = reverse
				var crawl := tuning.crawl_force * clampf(1.0 - absf(forward_speed) / tuning.crawl_speed_mps, 0.0, 1.0)
				force = -reverse * (tuning.reverse_force + crawl) * power_scale
	elif accel > 0.0 or reverse > 0.0:
		brake_amount = tuning.brake_force * maxf(accel, reverse)

	if is_zero_approx(force) and is_zero_approx(brake_amount):
		brake_amount = tuning.coast_brake

	# Split the force across the driven wheels, then let each tire decide whether it can
	# take it. Godot's vehicle model never lets a tire slip under straight-line drive or
	# braking, so wheelspin and lockup are worked out here (see _drive_tire).
	var per_wheel := force / maxi(_driven_count, 1)
	var load := 0.0
	if grounded_wheels > 0:
		load = mass * 9.8 * clampf(global_basis.y.y, 0.0, 1.0) / grounded_wheels
	spinning_wheels = 0
	locked_wheels = 0
	for wheel in _wheels:
		var drive := per_wheel if wheel.use_as_traction else 0.0
		var b := brake_amount
		if handbrake and not wheel.use_as_steering:
			b = maxf(b, tuning.handbrake_force)
			drive = 0.0  # the handbrake wins over the engine on the rear wheels
		_drive_tire(wheel, drive, b, load, delta)
		match _tire[wheel]:
			Tire.SPIN: spinning_wheels += 1
			Tire.LOCKED: locked_wheels += 1


## Ice drifting. The rear tires hold less sideways than the front there (SurfaceType's
## front/rear_side_grip), so the tail steps out on its own; this keeps the slide drivable:
## past the surface's drift_max_deg the nose is pulled back towards the direction of travel,
## and steering against the slide (countersteer) calms the rotation. Holding the handbrake
## turns both off, so a handbrake turn can still swing the rover right round.
func _drift(steer_input: float, handbrake: bool, delta: float) -> void:
	var up := global_basis.y
	var nose := global_basis.z - up * global_basis.z.dot(up)
	var v := linear_velocity - up * linear_velocity.dot(up)
	drift_angle = 0.0
	if grounded_wheels == 0 or v.length() < 2.0 or nose.length() < 0.1:
		return
	# Driving backwards slides "backwards": measure against the tail instead.
	var heading := nose if v.dot(nose) >= 0.0 else -nose
	drift_angle = rad_to_deg(heading.signed_angle_to(v, up))
	var max_deg := 0.0
	for wheel in _wheels:
		if wheel.is_in_contact() and _wheel_surface.has(wheel):
			max_deg = maxf(max_deg, (_wheel_surface[wheel] as SurfaceType).drift_max_deg)
	if max_deg <= 0.0 or handbrake or up.y < 0.7:
		return
	var yaw_rate := angular_velocity.dot(up)
	var accel := 0.0
	var over := absf(drift_angle) - max_deg
	if over > 0.0:
		accel += signf(drift_angle) * deg_to_rad(tuning.drift_return * over)
	# Locked front wheels can't steer, so they can't start or catch a slide either.
	var front_locked := false
	for wheel in _wheels:
		front_locked = front_locked or (wheel.use_as_steering and _tire[wheel] == Tire.LOCKED)
	if not front_locked:
		var speed_in := clampf(v.length() / 10.0, 0.0, 1.0)
		accel += steer_input * deg_to_rad(tuning.drift_kick) * speed_in
		# Countersteer: steering the other way to the way the rover is rotating.
		if steer_input * yaw_rate < 0.0 and absf(drift_angle) > 3.0:
			accel -= yaw_rate * tuning.countersteer_catch * absf(steer_input)
	if accel != 0.0:
		var state := PhysicsServer3D.body_get_direct_state(get_rid())
		var inv_inertia := state.inverse_inertia.y if state else 0.0
		if inv_inertia > 0.0:
			apply_torque(up * accel / inv_inertia)


## One tire's drive and brake. A tire can push or brake the rover with at most its grip
## times the weight on it; ask for more and it breaks loose. A spinning tire then pushes with
## its lower sliding grip and holds far less sideways. A locked tire stops turning: it slides
## along wherever the rover is moving (so steering does nothing) until the brake eases.
func _drive_tire(wheel: VehicleWheel3D, drive: float, brake_impulse: float, load: float, delta: float) -> void:
	var grip: float = _wheel_grip.get(wheel, 1.0)
	var side_grip := tuning.wheel_friction_slip * grip * _side_balance(wheel)
	if not wheel.is_in_contact():
		_tire[wheel] = Tire.GRIP
		wheel.engine_force = drive
		wheel.brake = brake_impulse
		_turn_wheel_mesh(wheel, delta)
		return
	var limit := tuning.tire_grip_g * grip * load
	var sliding := limit * tuning.slide_grip
	# Pulling away can hold better than braking or cornering (ice: easy to get going,
	# hard to stop or steer).
	var s: SurfaceType = _wheel_surface.get(wheel)
	var traction := s.traction if s else 1.0
	var drive_limit := limit * traction
	var drive_sliding := sliding * traction
	# Godot's brake is the most impulse a tire may take per physics step; this is the force.
	var brake_force := brake_impulse * Engine.physics_ticks_per_second
	var contact := wheel.get_contact_point()
	var normal := wheel.get_contact_normal()
	var v := linear_velocity + angular_velocity.cross(contact - to_global(center_of_mass))
	v -= normal * v.dot(normal)
	var ground_speed := v.length()

	var state: Tire = _tire[wheel]
	match state:
		Tire.GRIP:
			if brake_force > limit and ground_speed > tuning.lock_min_speed:
				state = Tire.LOCKED
			elif absf(drive) > drive_limit:
				state = Tire.SPIN
		Tire.SPIN:
			if absf(drive) < drive_sliding:
				state = Tire.GRIP
		Tire.LOCKED:
			if brake_force < sliding or ground_speed < tuning.lock_min_speed * 0.5:
				state = Tire.GRIP
	_tire[wheel] = state

	var rate: float = _spin_rate[wheel]
	match state:
		Tire.GRIP:
			wheel.engine_force = drive
			wheel.brake = brake_impulse
			wheel.wheel_friction_slip = side_grip
			rate = move_toward(rate, 0.0, 60.0 * delta)
		Tire.SPIN:
			wheel.engine_force = signf(drive) * drive_sliding
			wheel.brake = 0.0
			wheel.wheel_friction_slip = side_grip * tuning.spin_side_grip
			# The spare torque spins the wheel up (just for the wheel mesh and readouts).
			var spare := (absf(drive) - drive_sliding) / maxf(drive_limit, 1.0)
			rate = move_toward(rate, signf(drive) * clampf(spare, 0.0, 2.0) * 25.0, 80.0 * delta)
		Tire.LOCKED:
			wheel.engine_force = 0.0
			wheel.brake = 0.0
			wheel.wheel_friction_slip = side_grip * 0.02
			if ground_speed > 0.01:
				apply_force(-v / ground_speed * sliding, contact - global_position)
			var rolling := wheel.get_rpm() * TAU / 60.0
			rate = -rolling  # cancel the roll Godot gives it: the wheel stands still
	_spin_rate[wheel] = rate
	_turn_wheel_mesh(wheel, delta)


## How much of its sideways grip this tire keeps on the surface under it. Slippery
## surfaces can set the front and rear apart: a rear that lets go before the front is what
## swings the tail out into a drift.
func _side_balance(wheel: VehicleWheel3D) -> float:
	var s: SurfaceType = _wheel_surface.get(wheel)
	if s == null:
		return 1.0
	return s.front_side_grip if wheel.use_as_steering else s.rear_side_grip


## Godot turns each wheel to match the ground; add the extra turn from slip to the mesh.
func _turn_wheel_mesh(wheel: VehicleWheel3D, delta: float) -> void:
	if not _mesh_rest.has(wheel):
		return
	var angle: float = wrapf(_spin_angle[wheel] + _spin_rate[wheel] * delta, -PI, PI)
	_spin_angle[wheel] = angle
	var mesh := wheel.get_node(^"Mesh") as Node3D
	var rest: Transform3D = _mesh_rest[wheel]
	mesh.transform = Transform3D(Basis(Vector3.RIGHT, angle) * rest.basis, rest.origin)


## What one tire is doing this frame: Tire.GRIP, Tire.SPIN or Tire.LOCKED.
func tire_state(wheel: VehicleWheel3D) -> Tire:
	return _tire.get(wheel, Tire.GRIP)


## Set one named share of the carried weight (e.g. &"cargo", &"parts"); cargo_kg is their sum.
func set_load(key: StringName, kg: float) -> void:
	_loads[key] = kg
	var total := 0.0
	for v: float in _loads.values():
		total += v
	cargo_kg = total


## True when the rover is on its side or roof.
func is_tipped() -> bool:
	return global_basis.y.y < TIPPED_UP_Y


## Set the rover back on its wheels next to where it lies, facing the way it was pointing.
## For a rover that has rolled over; GameFlow offers it after a moment on its side. Picks
## the nearest spot where the ground under all four wheels is fairly level, so it doesn't
## land back on whatever rolled it (a rock, the edge of a ramp).
func right_itself() -> void:
	var facing := global_basis.z
	facing.y = 0.0
	if facing.length() < 0.1:
		facing = -global_basis.y if absf(global_basis.y.y) < 0.9 else Vector3.BACK
		facing.y = 0.0
	facing = facing.normalized()
	var upright := Basis.looking_at(-facing, Vector3.UP)
	var side := upright.x
	var here := global_position
	var spot := here + Vector3.UP * 1.5
	for offset: Vector3 in [Vector3.ZERO, -side * 3.0, side * 3.0, -side * 5.0, side * 5.0, -facing * 6.0, facing * 6.0]:
		var top := _level_ground_height(Transform3D(upright, here + offset))
		if not is_nan(top):
			spot = Vector3(here.x + offset.x, top + 1.0, here.z + offset.z)
			break
	global_transform = Transform3D(upright, spot)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	for wheel in _wheels:
		_tire[wheel] = Tire.GRIP
		_spin_rate[wheel] = 0.0


## Highest ground under the four wheels if the rover stood at `at`, or NAN when the ground
## there is too uneven to set it down on (more than half a metre between wheels).
func _level_ground_height(at: Transform3D) -> float:
	var space := get_world_3d().direct_space_state
	var lowest := INF
	var highest := -INF
	for wheel in _wheels:
		var p := at * Vector3(wheel.position.x, 0.0, wheel.position.z)
		var query := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 4.0, p + Vector3.DOWN * 6.0)
		query.exclude = [get_rid()]
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return NAN
		lowest = minf(lowest, hit.position.y)
		highest = maxf(highest, hit.position.y)
	return highest if highest - lowest < 0.5 else NAN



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
		var g := s.grip
		if grip_modifier.is_valid():
			g *= grip_modifier.call(s)
		_wheel_grip[wheel] = g
		_wheel_surface[wheel] = s
		counts[s] = counts.get(s, 0) + 1
		grip_sum += g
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
