extends SceneTree
## Headless checks for the V1 cabin (systems/cabin/): the model loads with the game's
## materials, the three dash screens show live data and take over from the HUD (which
## comes back in the drone view), the steering wheel turns with the steering, G runs
## the wipers, the stowed arm stays off the windscreen, and the cabin adds no physics.
##   godot --headless --path game --script res://tests/cabin_test.gd

const TRACK := "res://levels/test_track/test_track.tscn"

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var track: Node = load(TRACK).instantiate()
	root.add_child(track)
	var rover: Rover = track.get_node("Rover")
	var hud: Hud = track.get_node("Hud")
	await _frames(30)
	var cabin := rover.get_node_or_null(^"Body/Cabin") as RoverCabin
	_check(cabin != null, "the rover has the detailed cabin")
	if cabin == null:
		_finish()
		return
	_check(rover.get_node_or_null(^"Body/Interior") == null, "the old box interior is gone")

	# Model and materials.
	var model := cabin.get_node(^"Model")
	for n in ["CabinInterior", "CabExterior", "SteeringWheel", "WiperDriver", "WiperPassenger",
			"Windscreen", "ScreenDriver", "ScreenCentre", "ScreenCondition"]:
		_check(model.find_child(n, true, false) != null, "model has %s" % n)
	var interior := model.find_child("CabinInterior", true, false) as MeshInstance3D
	var dressed := 0
	for i in interior.mesh.get_surface_count():
		if interior.get_surface_override_material(i) != null:
			dressed += 1
	_check(interior.mesh.get_surface_count() >= 8, "interior has its material slots (%d)" % interior.mesh.get_surface_count())
	_check(dressed == interior.mesh.get_surface_count(), "every interior surface uses a game material (%d/%d)" % [dressed, interior.mesh.get_surface_count()])
	var paint := interior.get_surface_override_material(0) as ShaderMaterial
	_check(paint != null and paint.shader.resource_path.ends_with("cabin_surface.gdshader"), "worn paint uses the cabin shader")

	# Screens: live data, and they replace the HUD readouts in the cabin view.
	var data := cabin.screen_data()
	var fuel: FuelTank = rover.get_node("FuelTank")
	_check(is_equal_approx(data.get("litres", -1.0), fuel.litres), "driver screen shows the tank (%.1f L)" % data.get("litres", -1.0))
	_check(data.get("surface_name", "") == rover.surface.display_name.to_upper(), "centre screen shows the surface (%s)" % data.get("surface_name", ""))
	_check(str(data.get("next_stop", "")) != "", "centre screen shows the goal (%s)" % data.get("next_stop", ""))
	_check(data.has("tires") and data.has("chassis") and data.has("engine"), "condition screen has tires, chassis, engine")
	var screen := model.find_child("ScreenDriver", true, false) as MeshInstance3D
	var smat := screen.material_override as StandardMaterial3D
	_check(smat != null and smat.albedo_texture is ViewportTexture, "driver screen shows a live viewport")
	_check(hud.dash_takes_over(), "in the cabin, the dash screens take over")
	_check(not hud.get_node(^"Instruments").visible and not hud.get_node("%Speed").visible, "floating fuel and speed readouts step back")
	var drone: DroneCamera = rover.get_node("DroneCamera")
	drone.current = true
	await _frames(3)
	_check(not hud.dash_takes_over() and hud.get_node(^"Instruments").visible, "the HUD readouts return in the drone view")
	rover.get_node("CabinCamera").current = true
	await _frames(3)

	# Steering wheel follows the steering.
	var wheel := model.find_child("SteeringWheel", true, false) as Node3D
	var rest := wheel.transform
	rover.input_override = func() -> Dictionary:
		return {accelerate = 0.0, reverse = 0.0, steer = 1.0, handbrake = true}
	await _frames(60)
	var turned := cabin.steering_wheel_deg()
	_check(turned > 90.0, "steering left turns the wheel anticlockwise (%.0f°)" % turned)
	_check(not wheel.transform.is_equal_approx(rest), "the wheel mesh turns")
	rover.input_override = Callable()
	await _frames(90)
	_check(absf(cabin.steering_wheel_deg()) < 5.0, "the wheel comes back to centre (%.1f°)" % cabin.steering_wheel_deg())

	# Wipers on G: they sweep and clean their arcs, then park when switched off.
	cabin.dust = 1.0
	cabin.wiped = 0.0
	_press(&"wipers")
	await _frames(20)
	_check(cabin.wipers_on and cabin.wiper_phase > 0.05, "G starts the wipers (phase %.2f)" % cabin.wiper_phase)
	await _frames(60)
	_check(cabin.wiped > 0.3, "the wipers clear their arcs (%.2f)" % cabin.wiped)
	_press(&"wipers")
	await _frames(120)
	_check(not cabin.wipers_on and cabin.wiper_phase < 0.01, "switched off, the wipers park (phase %.2f)" % cabin.wiper_phase)

	# The stowed arm lies back along the roof, not over the windscreen.
	var arm: RobotArm = rover.get_node("RobotArm")
	var boom: Node3D = arm.get("_boom")
	var tip := rover.to_local(boom.global_transform * Vector3(0, 0, 2.6))
	_check(tip.z < 0.0, "stowed arm points back along the roof (tip z %.2f)" % tip.z)

	# Visual only: no new collision on the rover.
	var shapes := 0
	for c in rover.get_children():
		if c is CollisionShape3D:
			shapes += 1
	_check(shapes == 1 and cabin.find_children("*", "CollisionObject3D", true, false).is_empty(), "the cabin adds no collision")
	_finish()


func _press(action: StringName) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "FAILED: ") + what)
	if not ok:
		_failures.append(what)


func _finish() -> void:
	if _failures.is_empty():
		print("CABIN TEST PASSED")
		quit(0)
	else:
		print("CABIN TEST FAILED (%d)" % _failures.size())
		quit(1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
