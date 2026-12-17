extends SceneTree
## Headless checks for tire slip and rollovers: wheelspin and locked wheels on ice, a
## handbrake slide, drifting on ice, grip on dirt, tipping over on the tip ramp and winching back upright.
##   godot --headless --path game --script res://tests/handling_test.gd

const TRACK := "res://levels/test_track/test_track.tscn"
const LAKE := Vector3(-58.0, 0.6, 650.0)
const DIRT := Vector3(-120.0, 0.6, -150.0)

var _failures: Array[String] = []
var track: Node
var rover: Rover
var flow: GameFlow
var hud: Hud


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _ice_checks()
	await _drift_checks()
	await _dirt_checks()
	await _rollover_checks()
	if _failures.is_empty():
		print("HANDLING TEST PASSED")
	else:
		print("HANDLING TEST FAILED: %d check(s)" % _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _ice_checks() -> void:
	# Ice is easy to get going on: flooring it spins the tires at first but still builds
	# speed nearly as fast as on dirt.
	await _start(LAKE)
	_check(rover.surface.display_name == "Ice", "the frozen lake is ice (%s)" % rover.surface.display_name)
	var floored := await _drive(3.0, 1.0, 0.0, 0.0)
	_check(floored.spin == 4, "full throttle on ice spins all four tires (%d)" % floored.spin)
	_check(hud.get_node("%Surface").text.contains("WHEELSPIN") or floored.spin_seen_on_hud,
		"the traction lamp reads WHEELSPIN")
	await _start(LAKE)
	var feathered := await _drive(3.0, 0.2, 0.0, 0.0)
	print("ice, 3 s from rest: %.1f m/s floored, %.1f m/s at 20%% throttle" % [floored.speed, feathered.speed])
	_check(feathered.spin == 0, "a light throttle keeps the tires gripping")
	_check(floored.speed > 6.0, "flooring it on ice gets up to speed (%.1f m/s after 3 s)" % floored.speed)

	# Stamping on the brake locks the wheels: steering then does almost nothing.
	await _start(LAKE, 12.0)
	var locked := await _drive(2.0, 0.0, 1.0, 1.0)
	await _start(LAKE, 12.0)
	var coasting := await _drive(2.0, 0.0, 0.0, 1.0)
	print("ice from 43 km/h, full left for 2 s: turned %.1f° braking, %.1f° coasting" % [locked.yaw, coasting.yaw])
	_check(locked.lock == 4, "full brake on ice locks all four wheels (%d)" % locked.lock)
	_check(absf(locked.yaw) < absf(coasting.yaw) * 0.3, "locked wheels barely steer")

	# Handbrake and steering swings the tail round.
	await _start(LAKE, 10.0)
	var flick := await _drive(2.0, 0.0, 0.0, 1.0, true)
	print("ice handbrake turn: yawed %.0f°, sliding %.0f° off the nose" % [flick.yaw, flick.drift])
	_check(flick.lock == 2, "the handbrake locks the rear wheels")
	_check(absf(flick.yaw) > 30.0 and flick.drift > 20.0, "a handbrake turn on ice slides the rover round")


func _drift_checks() -> void:
	# 40% throttle is the engine force the original drift tuning used at 60%
	# (engine_force went up 1.5x with the speed bump); the drift model itself is unchanged.
	# Turning in on ice with some throttle: the tail steps out.
	await _start(LAKE, 12.0)
	var turn_in := await _drift_drive([[1.5, 0.4, 1.0]])
	print("ice turn-in: %.0f° sideways after 1.5 s" % turn_in.drift)
	_check(absf(turn_in.drift) > 15.0, "turning in on ice slides the tail out (%.0f°)" % turn_in.drift)

	# Turn in, then steer gently against the slide: the drift holds without spinning out.
	await _start(LAKE, 12.0)
	var held := await _drift_drive([[0.8, 0.4, 1.0], [3.2, 0.4, -0.35]])
	print("ice held drift: %.0f°..%.0f° sideways, turned %.0f°, %.1f m/s at the end" % [held.min_drift, held.max_drift, held.yaw, held.speed])
	_check(held.min_drift > 15.0, "countersteer keeps the rover sliding sideways (at least %.0f°)" % held.min_drift)
	_check(held.max_drift < 80.0 and absf(held.yaw) < 120.0, "and keeps it from spinning round")

	# Hold full lock instead and the rover spins right round: ice is hard to control.
	await _start(LAKE, 12.0)
	var spun := await _drift_drive([[4.0, 0.4, 1.0]])
	print("ice full lock for 4 s: turned %.0f°" % spun.yaw)
	_check(absf(spun.yaw) > 150.0 or spun.max_drift > 75.0, "holding full lock on ice spins the rover out")

	# Turn in, then straighten the wheel: the slide dies away.
	await _start(LAKE, 12.0)
	var released := await _drift_drive([[0.8, 0.4, 1.0], [3.2, 0.4, 0.0]])
	_check(absf(released.drift) < 15.0, "letting go of the steering straightens the rover out (%.0f°)" % released.drift)

	# The same turn-in on dirt just turns.
	await _start(DIRT, 12.0)
	var dirt := await _drift_drive([[1.5, 0.4, 1.0]])
	_check(dirt.max_drift < 10.0, "the same turn on dirt grips (%.0f° sideways)" % dirt.max_drift)


## Drive through steps of [seconds, throttle, steer]; report the slide angle (Rover.drift_angle)
## at the end, its range over the last step, and the turn.
func _drift_drive(steps: Array) -> Dictionary:
	var heading := rover.global_basis.z
	var r := {min_drift = INF, max_drift = 0.0}
	for n in steps.size():
		var step: Array = steps[n]
		var a: float = step[1]
		var st: float = step[2]
		rover.input_override = func(): return {accelerate = a, reverse = 0.0, steer = st, handbrake = false}
		for i in int(step[0] * 120):
			await physics_frame
			var d := absf(rover.drift_angle)
			r.max_drift = maxf(r.max_drift, d)
			# The held angle: once the last step has had half a second to settle.
			if n == steps.size() - 1 and n > 0 and i > 60:
				r.min_drift = minf(r.min_drift, d)
	r.drift = rover.drift_angle
	r.speed = rover.linear_velocity.length()
	r.yaw = rad_to_deg(heading.signed_angle_to(rover.global_basis.z, Vector3.UP))
	return r


func _dirt_checks() -> void:
	await _start(DIRT)
	var launch := await _drive(2.0, 1.0, 0.0, 0.0)
	_check(launch.spin == 0, "full throttle on dirt keeps traction")
	await _start(DIRT, 12.0)
	var stop := await _drive(1.0, 0.0, 1.0, 0.0)
	_check(stop.lock == 0, "the footbrake on dirt stops without locking")
	await _start(DIRT, 12.0)
	var hand := await _drive(1.0, 0.0, 0.0, 0.0, true)
	_check(hand.lock == 2, "the handbrake locks the rear wheels on dirt too")
	# Holding full lock on the keyboard at speed slides; it doesn't flip the rover.
	await _start(DIRT, 25.0)
	var corner := await _drive(3.0, 0.3, 0.0, 1.0)
	_check(corner.min_up > 0.8, "a hard keyboard turn at 90 km/h stays on its wheels (up %.2f)" % corner.min_up)


func _rollover_checks() -> void:
	# Left wheels up the tip ramp: the rover leans further and further, then goes over.
	await _load()
	rover.global_transform = track.get_node("SpawnTipRamp").global_transform
	await _frames(60)
	var max_lean := 0.0
	var tipped := false
	for i in 20 * 120:
		var a := clampf((3.0 - rover.forward_speed) * 0.6, 0.0, 1.0)
		rover.input_override = func(): return {accelerate = a, reverse = 0.0, steer = 0.0, handbrake = false}
		await physics_frame
		if rover.is_tipped():
			tipped = true
			break
		max_lean = maxf(max_lean, rad_to_deg(acos(clampf(rover.global_basis.y.y, -1.0, 1.0))))
	print("tip ramp: leaned to %.0f° before going over" % max_lean)
	_check(tipped, "the rover rolls over on the tip ramp")
	_check(max_lean > 45.0, "it holds on past 45° of lean first")

	rover.input_override = func(): return {accelerate = 0.0, reverse = 0.0, steer = 0.0, handbrake = false}
	for i in 6 * 120:
		await physics_frame
		if hud.prompt_text().begins_with("ROLLOVER DETECTED"):
			break
	_check(rover.is_tipped(), "it stays on its side")
	_check(hud.prompt_text().begins_with("ROLLOVER DETECTED"), "a prompt offers to winch it upright (\"%s\")" % hud.prompt_text())
	_press(&"recover")
	await process_frame
	await _frames(240)
	_check(rover.global_basis.y.y > 0.9, "T rights the rover (up %.2f)" % rover.global_basis.y.y)
	var start := rover.global_position
	rover.input_override = func(): return {accelerate = 0.5, reverse = 0.0, steer = 0.0, handbrake = false}
	await _frames(240)
	_check(rover.global_position.distance_to(start) > 3.0, "and it drives away")


## Fresh track, rover at `at` facing +Z, rolling forward at `speed`.
func _start(at: Vector3, speed := 0.0) -> void:
	await _load()
	rover.global_transform = Transform3D(Basis.IDENTITY, at)
	rover.input_override = func(): return {accelerate = 0.0, reverse = 0.0, steer = 0.0, handbrake = false}
	await _frames(90)
	rover.linear_velocity = Vector3(0.0, 0.0, speed)


## Hold the controls for a while; report speed, turn, slide and what the tires did.
func _drive(seconds: float, accel: float, brake: float, steer: float, handbrake := false) -> Dictionary:
	rover.input_override = func(): return {accelerate = accel, reverse = brake, steer = steer, handbrake = handbrake}
	var heading := rover.global_basis.z
	var r := {spin = 0, lock = 0, min_up = 1.0, spin_seen_on_hud = false}
	for i in int(seconds * 120):
		await physics_frame
		# The footbrake turns into reverse once stopped; only count slip while still rolling.
		if rover.linear_velocity.length() > 1.0 or accel > 0.0:
			r.spin = maxi(r.spin, rover.spinning_wheels)
			r.lock = maxi(r.lock, rover.locked_wheels)
		r.min_up = minf(r.min_up, rover.global_basis.y.y)
		if i % 10 == 0:
			await process_frame
			if (hud.get_node("%Surface") as Label).text.contains("WHEELSPIN"):
				r.spin_seen_on_hud = true
	r.speed = rover.linear_velocity.length()
	r.yaw = rad_to_deg(heading.signed_angle_to(rover.global_basis.z, Vector3.UP))
	r.drift = rad_to_deg(rover.global_basis.z.angle_to(rover.linear_velocity)) if r.speed > 1.0 else 0.0
	return r


func _load() -> void:
	if track:
		track.free()
	track = load(TRACK).instantiate()
	root.add_child(track)
	rover = track.get_node("Rover")
	flow = track.get_node("GameFlow")
	hud = track.get_node("Hud")
	await _frames(60)


func _press(action: StringName) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
