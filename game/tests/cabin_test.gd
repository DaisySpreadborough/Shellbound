extends SceneTree
## Headless checks for the V1 cabin (systems/cabin/): the model loads with the game's
## materials, the three dash screens show live data and take over from the HUD (which
## comes back in the drone view), the windscreen head-up display, the steering wheel turns with the steering, G runs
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

	# Windscreen head-up display: everything that isn't part of the car goes on the glass.
	var hud_mesh := cabin.head_up()
	_check(hud_mesh != null and hud_mesh.visible, "the windscreen head-up display is on in the cabin")
	var hmat := hud_mesh.material_override as ShaderMaterial if hud_mesh else null
	_check(hmat != null and hmat.get_shader_parameter(&"hud_texture") is ViewportTexture, "it projects the HUD's live viewport")
	if hud_mesh:
		# Straight ahead of the driver on the glass, above the dash cowl.
		var c := hud_mesh.get_aabb().get_center()
		_check(c.x > 0.2 and c.x < 0.7 and c.y > 1.5 and c.y < 1.9 and c.z > 0.75 and c.z < 1.15,
			"it sits on the glass in front of the driver (%s)" % c)
	hud.show_prompt("LOW FUEL\nRange about 3.0 km.", 3.0, Hud.Level.CAUTION)
	hud.set_status("HEATING OFF")
	hud.arm_panel.open()
	await _frames(3)
	var d := hud.head_up_data()
	var msg: Dictionary = d.get("message", {})
	_check(msg.get("title", "") == "LOW FUEL" and msg.get("detail", "") == "Range about 3.0 km." and msg.get("level", -1) == Hud.Level.CAUTION,
		"a message shows on the glass as headline and detail (%s)" % msg)
	_check(not hud.get_node("%Prompt").visible, "the flat message box steps back")
	_check(not d.has("speed_kmh") and not d.has("next_stop"), "speed and the next stop stay off the glass (dash only)")
	_check(d.get("keys", "") != "", "the key legend is on the glass")
	_check(d.keys.begins_with("ARM  Tab") and d.keys.contains("WIPERS  G"), "the legend shows keys on a keyboard (%s)" % d.keys)
	hud._set_pad(true)  # a real pad press only counts from a known gamepad; none in headless
	await _frames(2)
	var pad_keys: String = hud.head_up_data().get("keys", "")
	_check(pad_keys.begins_with("ARM  X") and pad_keys.contains("DRONE  D-pad ↑") and pad_keys.contains("FLARE  D-pad ↓") and pad_keys.contains("WIPERS  RB") and pad_keys.contains("LIGHTS  LB"),
		"with a controller the legend shows its buttons (%s)" % pad_keys)
	_check(hud.head_up_data().get("arm", {}).get("hint", "") == ArmPanel.PAD_HINT, "the arm menu hint shows controller buttons")
	var key_press := InputEventKey.new()
	key_press.physical_keycode = KEY_SHIFT
	key_press.pressed = true
	hud._input(key_press)
	await _frames(2)
	_check(str(hud.head_up_data().get("keys", "")).begins_with("ARM  Tab"), "a key press switches the legend back to keys")
	_check(d.get("status", {}).get("text", "") == "HEATING OFF", "status lines go on the glass")
	var arm_state: Dictionary = d.get("arm", {})
	_check(not arm_state.get("items", []).is_empty() and hud.arm_panel.modulate.a == 0.0, "the arm menu shows on the glass, the flat panel steps back")
	hud.arm_panel.close()
	hud.set_status("")
	var drone: DroneCamera = rover.get_node("DroneCamera")
	drone.current = true
	await _frames(3)
	_check(not hud.dash_takes_over() and hud.get_node(^"Instruments").visible, "the HUD readouts return in the drone view")
	_check(not hud_mesh.visible and hud.get_node("%Prompt").visible, "the drone doesn't see the windscreen display; the message is on screen")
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

	# The stowed arm folds flat on the roof, its claw well behind the windscreen.
	var arm: RobotArm = rover.get_node("RobotArm")
	var tip := rover.to_local(arm.claw_position())
	_check(tip.z < 0.0, "stowed arm's claw is back over the airlock (z %.2f)" % tip.z)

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
