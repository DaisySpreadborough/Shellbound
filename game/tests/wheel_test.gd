extends SceneTree
## Headless wheel test: drives the rover from a virtual wheel, checks profile maths,
## force feedback output, gamepad binding isolation, and the setup screen.
##   godot --headless --path game --script res://tests/wheel_test.gd

const TRACK := "res://levels/test_track/test_track.tscn"
const G27_KEY := "046d:c29b"

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var wm: Node = root.get_node("WheelManager")
	_check(wm != null, "WheelManager autoload is present")
	print("extension loaded: ", Engine.has_singleton("SdlWheels"))
	if Engine.has_singleton("SdlWheels"):
		var sdl := Engine.get_singleton("SdlWheels")
		_check(sdl.is_available(), "SdlWheels started SDL (%s)" % sdl.get_last_error())
		print("  real wheels: ", sdl.get_wheel_ids())
		# An SDL virtual wheel exercises the plugin's own input path.
		var vid: int = sdl.debug_attach_virtual_wheel(4, 12)
		_check(vid > 0 and vid in sdl.get_wheel_ids(), "plugin picks up an SDL wheel")
		sdl.debug_set_virtual_axis(vid, 1, -1.0)
		sdl.debug_set_virtual_button(vid, 3, true)
		sdl.poll()
		_check(sdl.get_axis(vid, 1) < -0.99 and sdl.is_button_pressed(vid, 3), "plugin reads wheel axes and buttons (%.2f)" % sdl.get_axis(vid, 1))
		_check(sdl.get_wheel_info(vid).get("name", "") == "Shellbound virtual wheel", "plugin reports the wheel's name")
		await process_frame
		wm._refresh()
		_check(wm.source == wm.SOURCE_SDL and wm.read_controls().accelerate > 0.99, "WheelManager drives from the plugin's wheel")
		_check(not wm.has_force_feedback(), "a wheel without haptics reports no force feedback")
		sdl.debug_detach_virtual_wheel(vid)
		wm._refresh()
		_check(not wm.has_wheel(), "unplugging the plugin's wheel is noticed")

	_profile_maths()
	_bindings(wm)

	var track: Node = load(TRACK).instantiate()
	root.add_child(track)
	var rover: Rover = track.get_node("Rover")
	var ffb: WheelForceFeedback = rover.get_node("WheelForceFeedback")
	await _frames(120)

	wm.attach_virtual_wheel("Logitech G27 Racing Wheel USB", G27_KEY)
	_check(wm.has_wheel() and wm.profile.device_key == G27_KEY, "G27 gets its built-in profile")
	await _frames(2)
	var hud: Hud = track.get_node("Hud")
	var hud_label: Label = hud.get_node("%WheelStatus")
	var shown: bool = hud_label.visible or (hud.head_up_showing() and hud.head_up_data().get("wheel", {}).has("text"))
	_check(shown and "F1" in hud.wheel_status_text(), "HUD shows the wheel and the setup hint (%s)" % hud.wheel_status_text())

	# Pedals at rest (G27 pedals read +1 released): nothing happens.
	wm.virtual_axes = PackedFloat32Array([0.0, 1.0, 1.0, 1.0])
	var c: Dictionary = wm.read_controls()
	_check(is_zero_approx(c.accelerate) and is_zero_approx(c.reverse) and is_zero_approx(c.steer), "resting wheel gives no input")

	# Floor the accelerator and turn a quarter left.
	wm.virtual_axes = PackedFloat32Array([-0.25, -1.0, 1.0, 1.0])
	var start := rover.global_position
	await _seconds(4.0)
	_check(rover.forward_speed > 5.0, "accelerator pedal drives the rover (%.1f m/s)" % rover.forward_speed)
	_check(absf(rover.steer_fraction() - 0.25) < 0.01, "wheel steers one to one (%.2f)" % rover.steer_fraction())
	var heading := rover.global_basis.z
	await _seconds(1.5)
	_check(heading.cross(rover.global_basis.z).y > 0.0, "turning the wheel left turns the rover left")
	print("  cornering: steering force %.2f, damper %.2f, spring %.2f" % [ffb.steering_force, ffb.damper, ffb.spring])
	_check(ffb.steering_force < -0.05, "cornering left pulls the wheel back to the right")

	# Straighten up, brake, and check the wheel settles.
	wm.virtual_axes = PackedFloat32Array([0.0, 1.0, -1.0, 1.0])
	# Hold the brake until stopped (holding it longer would reverse), then let go.
	for i in int(8.0 * Engine.physics_ticks_per_second):
		await physics_frame
		if absf(rover.forward_speed) < 0.5:
			break
	_check(absf(rover.forward_speed) < 1.0, "brake pedal stops the rover (%.1f m/s)" % rover.forward_speed)
	wm.virtual_axes = PackedFloat32Array([0.0, 1.0, 1.0, 1.0])
	await _seconds(1.0)
	_check(ffb.spring > 0.05, "parked wheel gets a light centring spring")

	print("  flat ground: rumble %.2f" % ffb.rumble)
	_check(ffb.rumble < 0.05, "flat ground gives no rumble")

	# Drive over the rough patch: expect rumble.
	rover.global_position = Vector3(60.0, 1.0, 100.0)
	rover.linear_velocity = Vector3.ZERO
	rover.angular_velocity = Vector3.ZERO
	await _frames(60)
	wm.virtual_axes = PackedFloat32Array([0.0, -0.4, 1.0, 1.0])
	var max_rumble := 0.0
	for i in 600:
		await physics_frame
		max_rumble = maxf(max_rumble, ffb.rumble)
	print("  rough patch: peak rumble %.2f" % max_rumble)
	_check(max_rumble > 0.1, "rough ground makes the wheel rumble")

	# Engine off: heavy steering.
	var damper_running := ffb.damper
	rover.engine_running = false
	await _frames(5)
	_check(ffb.damper > damper_running + 0.2, "steering gets heavy with the engine off")
	rover.engine_running = true

	# Keyboard still steers while a wheel is connected.
	Input.action_press(&"steer_right")
	await _frames(30)
	_check(rover.steer_fraction() < -0.05, "keyboard steering still works alongside the wheel")
	Input.action_release(&"steer_right")

	var setup_finished: bool = await _setup_screen(track, wm)
	_check(setup_finished, "setup screen test ran to the end")

	wm.detach_virtual_wheel()
	await _frames(2)
	_check(not wm.has_wheel() and not hud_label.visible, "detaching the wheel hides its HUD line")

	if _failures.is_empty():
		print("WHEEL TEST PASSED")
		quit(0)
	else:
		for f in _failures:
			printerr("FAILED: ", f)
		quit(1)


func _profile_maths() -> void:
	var p := WheelProfile.new()
	p.steer_left = -1.0
	p.steer_right = 1.0
	_check(is_equal_approx(p.steer_from(-1.0), 1.0) and is_equal_approx(p.steer_from(1.0), -1.0), "steering maps left to +1 and right to -1")
	p.steer_lock_deg = 450.0
	_check(is_equal_approx(p.steer_from(-0.5), 1.0), "a smaller steering lock reaches full lock sooner")
	# Inverted wheel axis (left reads +1).
	p.steer_left = 1.0
	p.steer_right = -1.0
	p.steer_lock_deg = 900.0
	_check(is_equal_approx(p.steer_from(1.0), 1.0), "inverted steering axes still map correctly")
	_check(p.ffb_left_sign() > 0.0, "force sign follows an inverted steering axis")
	# Combined pedals on one axis: rest 0, throttle to -1, brake to +1.
	p.pedal_deadzone = 0.0
	_check(is_equal_approx(p.pedal_from(-1.0, 0.0, -1.0), 1.0) and is_zero_approx(p.pedal_from(1.0, 0.0, -1.0)), "combined pedal axis: throttle side")
	_check(is_equal_approx(p.pedal_from(1.0, 0.0, 1.0), 1.0) and is_zero_approx(p.pedal_from(-1.0, 0.0, 1.0)), "combined pedal axis: brake side")


func _bindings(wm: Node) -> void:
	var pad_events := func(action: StringName) -> int:
		return InputMap.action_get_events(action).filter(func(e): return e is InputEventJoypadMotion or e is InputEventJoypadButton).size()
	var before: int = pad_events.call(&"accelerate")
	wm.source = wm.SOURCE_GODOT
	wm.device_id = 0
	wm._isolate_gamepad_bindings()
	_check(pad_events.call(&"accelerate") == 0, "a wheel seen by Godot is cut out of the gamepad bindings")
	wm.source = wm.SOURCE_NONE
	wm.device_id = -1
	wm._isolate_gamepad_bindings()
	_check(pad_events.call(&"accelerate") == before, "gamepad bindings come back when the wheel goes")


func _setup_screen(track: Node, wm: Node) -> bool:
	var setup = track.get_node("WheelSetup")
	var path: String = wm._user_path(G27_KEY)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	# Pretend this wheel's pedals are combined on axis 1 and steering is axis 0 inverted.
	wm.virtual_axes = PackedFloat32Array([0.0, 0.0, 1.0, 1.0])
	setup.open()
	_check(paused and setup.visible, "F1 setup screen opens and pauses the game")
	setup._on_next()  # rest
	wm.virtual_axes[0] = 1.0
	setup._on_next()  # full left reads +1
	wm.virtual_axes[0] = -1.0
	setup._on_next()  # full right
	wm.virtual_axes = PackedFloat32Array([0.0, -1.0, 1.0, 1.0])
	setup._on_next()  # throttle on axis 1 toward -1
	wm.virtual_axes = PackedFloat32Array([0.0, 1.0, 1.0, 1.0])
	setup._on_next()  # brake on axis 1 toward +1
	wm.virtual_buttons[5] = true
	await process_frame
	await process_frame
	_check(setup._draft.handbrake_button == 5, "pressing a wheel button assigns the handbrake")
	setup._on_next()  # finish (no force feedback on a virtual wheel) -> save
	_check(not setup.visible and not paused, "saving closes the setup screen")
	var p: WheelProfile = wm.profile
	_check(p.calibrated and p.steer_axis == 0 and p.steer_left == 1.0 and p.throttle_axis == 1 and p.brake_axis == 1 and p.brake_full == 1.0, "setup saves the calibrated profile")
	_check(FileAccess.file_exists(path), "profile is written to user://wheels/")
	wm.virtual_buttons[5] = false
	wm.virtual_axes = PackedFloat32Array([0.0, -1.0, 1.0, 1.0])
	_check(is_equal_approx(wm.read_controls().accelerate, 1.0) and is_zero_approx(wm.read_controls().reverse), "calibrated combined pedals drive")
	DirAccess.remove_absolute(path)
	return true


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _seconds(s: float) -> void:
	await _frames(int(s * Engine.physics_ticks_per_second))
