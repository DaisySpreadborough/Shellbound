extends SceneTree
## Headless checks for the rover's outside (systems/vehicle/rover_body.gd, the jointed
## arm in systems/arm/robot_arm.gd): the body and tyres load with the game's materials,
## the handling's physics shapes are unchanged, the airlock door opens at a shelter and
## shuts when leaving, and the arm folds away and reaches for what it works on.
##   godot --headless --path game --script res://tests/body_test.gd

const TRACK := "res://levels/test_track/test_track.tscn"

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var track: Node = load(TRACK).instantiate()
	root.add_child(track)
	var rover: Rover = track.get_node("Rover")
	await _frames(20)

	# Body and wheels.
	var body := rover.get_node_or_null(^"Body/Exterior") as RoverBody
	_check(body != null, "the rover has the modelled body")
	if body == null:
		_finish()
		return
	var hull := body.find_child("RoverHull", true, false) as MeshInstance3D
	_check(hull != null and hull.mesh.get_surface_count() >= 8, "hull model with its material slots")
	_check(_all_dressed(hull), "every hull surface uses a game material")
	for w in ["WheelFrontLeft", "WheelFrontRight", "WheelRearLeft", "WheelRearRight"]:
		var tire := rover.get_node(w + "/Mesh").find_child("Tire", true, false) as MeshInstance3D
		_check(tire != null and _all_dressed(tire), "%s has the modelled tyre" % w)
	var left := rover.get_node("WheelFrontLeft/Mesh") as Node3D
	var right := rover.get_node("WheelFrontRight/Mesh") as Node3D
	_check(left.transform.basis.y.x > 0.9 and right.transform.basis.y.x < -0.9, "rims face outward on both sides")

	# Physics untouched: one hull box of the same size, wheels as before.
	var shape := (rover.get_node("Hull") as CollisionShape3D).shape as BoxShape3D
	_check(shape.size.is_equal_approx(Vector3(2.2, 1.5, 4.6)), "hull collision box unchanged (%s)" % shape.size)
	_check(body.find_children("*", "CollisionObject3D", true, false).is_empty(), "the body adds no collision")
	var wheel := rover.get_node("WheelFrontLeft") as VehicleWheel3D
	_check(is_equal_approx(wheel.wheel_radius, 0.5) and is_equal_approx(wheel.wheel_rest_length, 0.35)
		and is_equal_approx(wheel.position.x, 1.05) and is_equal_approx(wheel.position.z, 1.5), "wheel size and mounts unchanged")

	# Airlock door.
	_check(body.door_amount == 0.0, "airlock door starts shut")
	body.set_airlock_open(true)
	await _until(func() -> bool: return body.door_amount >= 1.0, 3.0)
	_check(body.door_amount > 0.99, "airlock door opens (%.2f)" % body.door_amount)
	var door := body.find_child("AirlockDoor", true, false) as Node3D
	var porthole := body.find_child("AirlockPorthole", true, false)
	_check(porthole != null and porthole.get_parent() == door, "the porthole rides on the door")
	body.set_airlock_open(false)
	await _until(func() -> bool: return body.door_amount <= 0.0, 3.0)
	_check(body.door_amount < 0.01, "airlock door shuts (%.2f)" % body.door_amount)

	# Arm: folded on the roof, behind the windscreen and inside the rover's length.
	var arm: RobotArm = rover.get_node("RobotArm")
	var claw := rover.to_local(arm.claw_position())
	_check(claw.z < -1.0 and claw.z > -2.4 and claw.y > 2.0, "stowed claw rests on the airlock roof (%s)" % claw)
	# Reaching: the IK puts the claw on a point beside the rover.
	var angles := RobotArm.reach_angles(2.0, -1.0)
	var l1 := RobotArm.UPPER_LEN
	var l2 := RobotArm.FORE_LEN + RobotArm.CLAW_REACH
	var elbow := Vector2(cos(angles.x), -sin(angles.x)) * l1
	var tip := elbow + Vector2(cos(angles.x + angles.y), -sin(angles.x + angles.y)) * l2
	_check(tip.distance_to(Vector2(2.0, -1.0)) < 0.01, "two-bone IK reaches its target (%s)" % tip)
	var target := rover.to_global(Vector3(-2.0, 0.6, -1.7))
	arm.start({label = "Test reach", enabled = true, seconds = 3.0, target = target, run = func() -> String: return ""})
	await _seconds(2.5)
	var reached := arm.claw_position().distance_to(target)
	_check(reached < 0.45, "the arm reaches the side of the rover (%.2f m off)" % reached)
	await _until(func() -> bool: return not arm.busy, 3.0)
	await _seconds(3.0)
	claw = rover.to_local(arm.claw_position())
	_check(claw.z < -1.0 and claw.y > 2.0, "and folds away again (%s)" % claw)
	_finish()


func _all_dressed(mi: MeshInstance3D) -> bool:
	if mi == null:
		return false
	for i in mi.mesh.get_surface_count():
		if mi.get_surface_override_material(i) == null:
			return false
	return true


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "FAILED: ") + what)
	if not ok:
		_failures.append(what)


func _finish() -> void:
	if _failures.is_empty():
		print("BODY TEST PASSED")
		quit(0)
	else:
		print("BODY TEST FAILED (%d)" % _failures.size())
		quit(1)


func _seconds(s: float) -> void:
	var end := Time.get_ticks_msec() + int(s * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame


func _until(done: Callable, timeout_s: float) -> void:
	var end := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while not done.call() and Time.get_ticks_msec() < end:
		await process_frame


func _frames(n: int) -> void:
	for i in n:
		await process_frame
