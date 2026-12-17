extends SceneTree
## Headless checks for the Phase 1 drive core: surfaces (road, ice, rough), fuel burn from
## terrain and cargo, glance keys, pause, cabin prompts, and the win screen at the beacon.
##   godot --headless --path game --script res://tests/phase1_test.gd

const TRACK := "res://levels/test_track/test_track.tscn"

var _failures: Array[String] = []
var track: Node
var rover: Rover
var fuel: FuelTank
var flow: GameFlow
var hud: Hud
var _prompt_on_arrival := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _load()
	_check(rover.surface.display_name == "Road", "rover starts on the road (%s)" % rover.surface.display_name)
	_check(is_equal_approx(fuel.driving_burn_factor(), 0.9), "road burns less fuel than open ground (x%.2f)" % fuel.driving_burn_factor())

	# Braking from 10 m/s: on ice it should take far longer than on tarmac.
	var road_stop := await _brake_distance(Vector3(0.0, 0.6, 100.0), 10.0)
	var ice_stop := await _brake_distance(Vector3(0.0, 0.6, 705.0), 10.0)
	print("braking from 36 km/h: road %.1f m, ice %.1f m" % [road_stop, ice_stop])
	_check(ice_stop > road_stop * 2.5, "ice takes much longer to stop on than the road")
	_check(rover.surface.display_name == "Ice", "traction lamp reads ice on the ice sheet")
	_check(_prompt_on_arrival.begins_with("ICE DETECTED"), "an ice warning prompt shows (\"%s\")" % _prompt_on_arrival)
	_check(rover.get_node("WheelFrontLeft").wheel_friction_slip < rover.tuning.wheel_friction_slip * 0.3,
		"tires lose most of their grip on ice")

	# Rough terrain burns more; cargo adds mass and burn.
	await _place(track.get_node("SpawnTerrain").global_transform)
	await _frames(30)
	print("on terrain: %s, burn factor %.2f" % [rover.surface.display_name, fuel.driving_burn_factor()])
	_check(rover.surface.display_name == "Rough", "the terrain area reads as rough ground")
	_check(fuel.driving_burn_factor() > 1.2, "rough ground burns more fuel")
	var bare_mass := rover.mass
	rover.cargo_kg = 1000.0
	_check(is_equal_approx(rover.mass, bare_mass + 1000.0), "cargo adds to the rover's mass")
	_check(fuel.driving_burn_factor() > 1.3 * 1.2, "cargo raises fuel burn")
	rover.cargo_kg = 0.0

	# Same drive with and without a tonne of cargo: loaded uses more fuel per metre.
	var bare := await _economy(0.0)
	var loaded := await _economy(1000.0)
	print("economy on the road: %.0f m/L bare, %.0f m/L with a tonne" % [bare, loaded])
	_check(loaded < bare * 0.9, "a loaded rover gets fewer metres per litre")

	# Glance left with Q: the camera turns toward the left window (+X).
	await _place(track.get_node("SpawnStart").global_transform)
	var cam: Camera3D = rover.get_node("CabinCamera")
	Input.action_press(&"glance_left")
	await _process_frames(60)
	var look := -cam.global_basis.z
	_check(look.x > 0.6, "holding Q glances out of the left window (look.x=%.2f)" % look.x)
	Input.action_release(&"glance_left")
	await _process_frames(60)
	look = -cam.global_basis.z
	_check(look.z > 0.95, "releasing Q looks back at the road (look.z=%.2f)" % look.z)

	# Pause stops the world; resume carries on.
	_press(&"pause")
	await process_frame
	_check(paused, "Esc/Start pauses the game")
	_check(hud.get_node("%Pause").visible, "pause menu shows")
	var wheels := root.get_node_or_null(^"WheelManager")
	_check(wheels == null or wheels.suspended, "racing wheel forces are released while paused")
	var frozen_at := rover.global_position
	rover.input_override = _full_throttle
	await _process_frames(30)
	_check(rover.global_position.distance_to(frozen_at) < 0.01, "rover does not move while paused")
	_press(&"pause")
	await process_frame
	_check(not paused and not hud.get_node("%Pause").visible, "pressing it again resumes")
	_check(wheels == null or not wheels.suspended, "racing wheel is live again after resuming")
	# A on an Xbox pad presses the focused menu item, like a click.
	_press(&"pause")
	await process_frame
	_check(paused and hud.get_node("%Resume").has_focus(), "Resume has focus when the pause menu opens")
	await _press_pad_a()
	_check(not paused and not hud.get_node("%Pause").visible, "A on a gamepad presses Resume")

	# Low fuel prompt.
	fuel.spend(fuel.litres - fuel.tuning.capacity_l * fuel.tuning.low_fraction + 0.1)
	await _frames(2)
	_check(hud.prompt_text().begins_with("LOW FUEL"), "a low fuel prompt shows (\"%s\")" % hud.prompt_text())
	fuel.refuel(100.0)

	# Drive into the beacon: win screen, game pauses, Enter keeps driving.
	# In the cabin the centre dash screen carries it; the floating HUD line shows otherwise.
	var cabin := rover.get_node_or_null(^"Body/Cabin") as RoverCabin
	var on_dash := cabin != null and hud.dash_takes_over() and str(cabin.screen_data().get("next_stop", "")) != ""
	_check(hud.get_node("%Goal").visible or on_dash, "the distance to the beacon shows (HUD or dash screen)")
	await _place(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.6, 1560.0)))
	rover.input_override = _full_throttle
	for i in 600:
		await physics_frame
		if flow.state == GameFlow.State.WON:
			break
	await process_frame
	_check(flow.state == GameFlow.State.WON, "reaching the beacon wins the run")
	_check(hud.get_node("%GameOver").visible and hud.get_node("%Title").text == "Beacon reached", "win screen shows")
	_check(paused, "the game pauses on the win screen")
	await _press_pad_a()
	_check(flow.state == GameFlow.State.DRIVING and not paused, "Enter or A keeps driving after a win")
	_check(not hud.get_node("%GameOver").visible, "win screen closes")

	if _failures.is_empty():
		print("PHASE 1 TEST PASSED")
		quit(0)
	else:
		for f in _failures:
			printerr("FAILED: ", f)
		quit(1)


func _load() -> void:
	if track:
		track.free()
	track = load(TRACK).instantiate()
	root.add_child(track)
	rover = track.get_node("Rover")
	fuel = rover.get_node("FuelTank")
	flow = track.get_node("GameFlow")
	hud = track.get_node("Hud")
	await _frames(120)


func _place(at: Transform3D) -> void:
	rover.input_override = Callable()
	rover.global_transform = at
	rover.linear_velocity = Vector3.ZERO
	rover.angular_velocity = Vector3.ZERO
	rover.input_override = func(): return {accelerate = 0.0, reverse = 0.0, steer = 0.0, handbrake = true}
	await _frames(60)


func _brake_distance(at: Vector3, speed: float) -> float:
	await _place(Transform3D(Basis.IDENTITY, at))
	_prompt_on_arrival = hud.prompt_text()
	rover.input_override = func(): return {accelerate = 0.0, reverse = 0.0, steer = 0.0, handbrake = false}
	rover.linear_velocity = rover.global_basis.z * speed
	await physics_frame
	var start := rover.global_position
	rover.input_override = func(): return {accelerate = 0.0, reverse = 1.0, steer = 0.0, handbrake = false}
	for i in 1200:
		await physics_frame
		if rover.forward_speed < 0.3:
			break
	return rover.global_position.distance_to(start)


## Metres per litre over 10 s of full throttle from the start of the road.
func _economy(cargo: float) -> float:
	await _place(track.get_node("SpawnStart").global_transform)
	rover.cargo_kg = cargo
	var start := rover.global_position
	var start_l := fuel.litres
	rover.input_override = _full_throttle
	await _frames(1200)
	var metres := rover.global_position.distance_to(start)
	var used := start_l - fuel.litres
	rover.cargo_kg = 0.0
	fuel.refuel(100.0)
	return metres / maxf(used, 0.0001)


func _full_throttle() -> Dictionary:
	return {accelerate = 1.0, reverse = 0.0, steer = 0.0, handbrake = false}


func _press(action: StringName) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## A real gamepad A press and release, as an Xbox controller sends it.
func _press_pad_a() -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.device = 0
		e.button_index = JOY_BUTTON_A
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await process_frame


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _process_frames(n: int) -> void:
	for i in n:
		await process_frame
