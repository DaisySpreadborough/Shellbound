extends SceneTree
## Headless checks for Phase 2, the survival loop: the road network, damage and wear, parts,
## cargo and food, the robot arm, shelters and the drone, then Gate B: an autopilot drives a
## whole leg from Shelter 7 to Shelter 12 (dry branch, around the collapse, via the salvage
## yard) and gets out at the far shelter.
##   godot --headless --path game --script res://tests/phase2_test.gd

const ROUTE := "res://levels/route/route.tscn"
const ROUGH := preload("res://data/surfaces/rough.tres")
const ROAD := preload("res://data/surfaces/road.tres")
const ICE := preload("res://data/surfaces/ice.tres")

var _failures: Array[String] = []
var level: Node
var rover: Rover
var fuel: FuelTank
var flow: GameFlow
var hud: Hud
var screen: ShelterScreen
var roads: RoadNetwork
var condition: RoverCondition
var loadout: Loadout
var cargo: Cargo
var arm: RobotArm
var drone: DroneCamera


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _load()
	_check_layout()
	await _check_shelter_screen()
	await _check_damage()
	await _check_arm()
	await _check_drone()
	await _check_leg()
	if _failures.is_empty():
		print("PHASE 2 TEST PASSED")
		quit(0)
	else:
		for f in _failures:
			printerr("FAILED: ", f)
		quit(1)


func _check_layout() -> void:
	print("-- road network")
	_check(roads.layout.spans.size() == 10, "the slice layout has 10 road spans")
	_check(roads.shelters().size() == 2, "two shelters are built")
	_check(get_nodes_in_group(&"salvage").size() == 4, "the salvage yard has four crates")
	_check(roads.get_node_or_null("Collapse") != null, "the collapsed stretch is built")
	var broken := roads.layout.spans.filter(func(s): return s.is_broken())
	var icy := roads.layout.spans.filter(func(s): return s.has_ice())
	_check(broken.size() == 1 and icy.size() == 1, "one broken span and one icy span")
	# The road really is gone in the middle of the collapse: the ground there is rubble.
	var span: RoadSpan = broken[0]
	var mid := roads.point_on(span, (span.broken_from + span.broken_to) / 2.0)
	var hit := _ray_down(mid + Vector3(0.0, 10.0, 0.0))
	_check(not hit.is_empty() and hit.position.y > 0.8, "rubble blocks the road in the collapse (top at %.1f m)" % (hit.position.y if not hit.is_empty() else -1.0))
	var ice_mid := roads.point_on(icy[0], (icy[0].ice_from + icy[0].ice_to) / 2.0)
	var ice_hit := _ray_down(ice_mid + Vector3(0.0, 5.0, 0.0))
	_check(not ice_hit.is_empty() and ice_hit.collider.get_meta(&"surface") == ICE, "the icy stretch is tagged as ice")


func _check_shelter_screen() -> void:
	print("-- start shelter")
	_check(flow.state == GameFlow.State.SHELTER, "the run starts out of the rover in the first shelter")
	_check(screen.is_open() and screen.shelter.label == "Shelter 7", "the shelter screen is open at Shelter 7")
	_check(paused, "the world waits while you're in the shelter")
	_check(screen.tablet != null and screen.tablet.is_live() and screen.tablet.camera.current,
		"the shelter screen is on the wall tablet and its camera is looking at it")
	_check(screen.tablet.get_parent() == screen.shelter, "the tablet hangs inside the shelter")
	_check(not hud.visible, "the driving HUD is hidden while at the tablet")
	_check(cargo.rations == 3 and cargo.repair_kits == 2, "the pantry was loaded (rations %d, kits %d)" % [cargo.rations, cargo.repair_kits])
	_check(is_equal_approx(fuel.litres, 45.0), "the tank starts part-full (%.1f L)" % fuel.litres)

	# Stock parts change nothing: the rover drives as tuned.
	_check(rover.grip_modifier.call(ROAD) == 1.0 and rover.grip_modifier.call(ICE) == 1.0 and rover.grip_modifier.call(ROUGH) == 1.0,
		"stock tires on a healthy rover leave grip as tuned")
	_check(rover.power_scale == 1.0 and fuel.burn_scale == 1.0, "a healthy rover has full power and normal burn")

	_check(screen.eat() and cargo.fed and cargo.rations == 2, "eating uses a ration and feeds the driver")
	var mass_before := rover.mass
	screen.swap(PartDef.Slot.TIRES)
	var tires := loadout.part_in(PartDef.Slot.TIRES)
	_check(tires.display_name == "Rough-country tires", "swap fits the next tires on the shelf (%s)" % tires.display_name)
	_check(rover.grip_modifier.call(ROUGH) > 1.1 and rover.grip_modifier.call(ICE) < 1.0, "rough-country tires grip more on rough ground, less on ice")
	_check(is_equal_approx(rover.mass, mass_before + 20.0), "fitted parts add their weight")
	screen.swap(PartDef.Slot.TIRES)
	_check(loadout.part_in(PartDef.Slot.TIRES).display_name == "Studded ice tires", "swapping again fits the studded tires")
	_check(rover.grip_modifier.call(ICE) > 2.0, "studded tires more than double grip on ice")
	screen.swap(PartDef.Slot.TIRES)
	_check(loadout.part_in(PartDef.Slot.TIRES).display_name == "Stock tires", "and once more back to stock")
	screen.swap(PartDef.Slot.EFFICIENCY)
	_check(is_equal_approx(fuel.burn_scale, 0.85), "the lean injector cuts driving burn by 15%")
	condition.set_health(RoverCondition.Part.CHASSIS, 0.4)
	screen.repair()
	_check(condition.chassis == 1.0, "the workshop repairs the rover")

	var tablet := screen.tablet
	# Leave the way a gamepad player would: A presses the focused "Back to the rover".
	var leave := screen.get(&"_leave") as Button
	leave.grab_focus()
	await _press_pad_a()
	await _frames(90)
	_check(flow.state == GameFlow.State.DRIVING and not paused and not screen.is_open(), "A on the tablet's focused Back to the rover button leaves and starts driving")
	_check(tablet != null and not tablet.is_live() and not tablet.camera.current, "the tablet goes to standby and the view returns to the rover")
	_check(hud.visible, "the HUD is back")
	_check(hud.get_node("%Goal").text.begins_with("Shelter 12"), "the HUD points at the next shelter (%s)" % hud.get_node("%Goal").text)


func _check_damage() -> void:
	print("-- damage and wear")
	# A head-on knock into a wall: chassis and engine both take damage.
	var wall := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(20.0, 4.0, 2.0)
	var col := CollisionShape3D.new()
	col.shape = shape
	wall.add_child(col)
	wall.position = Vector3(800.0, 2.0, -1000.0)
	level.add_child(wall)
	await _place(Transform3D(Basis.IDENTITY, Vector3(800.0, 0.6, -1030.0)))
	condition.repair_all()
	rover.input_override = _throttle.bind(1.0, 0.0)
	rover.linear_velocity = rover.global_basis.z * 14.0
	await _frames(300)
	print("after a 50 km/h crash: chassis %.2f, engine %.2f" % [condition.chassis, condition.engine])
	_check(condition.chassis < 0.9, "a crash damages the chassis")
	_check(condition.engine < 1.0, "a head-on crash damages the engine")
	wall.queue_free()

	# Tire wear: rough ground wears tires faster than the road.
	var road_wear := await _wear_per_km(Transform3D(Basis.IDENTITY, Vector3(150.0, 0.6, -1300.0)))
	var rough_wear := await _wear_per_km(level.get_node("SpawnYard").global_transform.translated(Vector3(0, 0, -60.0)))
	print("tire wear per km: road %.3f, rough %.3f" % [road_wear, rough_wear])
	_check(rough_wear > road_wear * 3.0, "rough ground wears tires much faster than road")

	# Effects only once badly worn.
	await _place(Transform3D(Basis.IDENTITY, Vector3(150.0, 0.6, -1300.0)))
	condition.repair_all()
	await _frames(10)
	var grip_new := rover.surface_grip
	condition.set_health(RoverCondition.Part.TIRES, 0.6)
	await _frames(5)
	_check(is_equal_approx(rover.surface_grip, grip_new), "lightly worn tires grip as new")
	condition.set_health(RoverCondition.Part.TIRES, 0.1)
	await _frames(5)
	_check(rover.surface_grip < grip_new * 0.85, "nearly bald tires lose grip (%.2f -> %.2f)" % [grip_new, rover.surface_grip])
	condition.set_health(RoverCondition.Part.ENGINE, 0.1)
	_check(rover.power_scale < 0.7 and fuel.burn_scale > 0.85 * 1.1, "a wrecked engine loses power and burns more (power x%.2f, burn x%.2f)" % [rover.power_scale, fuel.burn_scale])
	condition.set_health(RoverCondition.Part.CHASSIS, 0.05)
	var before := fuel.litres
	await _frames(240)
	_check(fuel.litres < before - 0.03, "a wrecked chassis leaks fuel (%.2f L in 2 s)" % (before - fuel.litres))
	condition.repair_all()
	fuel.set_level(45.0)


func _check_arm() -> void:
	print("-- robot arm")
	var yard: Node3D = roads.get_node("Site_yard")
	await _place(Transform3D(Basis.IDENTITY, yard.global_position + Vector3(0, 0.6, 0)))
	var crates := arm.nearby_crates()
	_check(crates.size() == 4, "all four crates are in the arm's reach from the yard's centre (%d)" % crates.size())
	var labels := arm.actions().map(func(a): return a.label)
	print("arm menu: ", labels)
	_check(labels.any(func(l): return l.begins_with("Salvage: fuel")), "the menu offers the fuel crate")
	# Open the menu as the player would and take the fuel.
	var panel := hud.arm_panel
	_check(panel.open() and rover.parked, "Tab opens the arm menu and parks the rover")
	fuel.set_level(30.0)
	var fuel_index := arm.actions().map(func(a): return a.label.begins_with("Salvage: fuel")).find(true)
	var litres := fuel.litres
	_check(panel.choose(fuel_index) and arm.busy, "picking an action starts the arm")
	await _frames(int((arm.tuning.salvage_seconds + 0.2) * Engine.physics_ticks_per_second))
	_check(not arm.busy and not rover.parked, "the arm finishes and the rover is free again")
	_check(fuel.litres > litres + 17.0, "salvaged fuel goes into the tank (%.1f -> %.1f L)" % [litres, fuel.litres])
	_check(hud.prompt_text().begins_with("FUEL TRANSFERRED"), "a prompt says what the arm did (\"%s\")" % hud.prompt_text())
	# The spare part goes into the hold, adding its weight.
	var mass := rover.mass
	await _do_arm(func(a): return a.label.begins_with("Salvage: Skid plate"))
	_check(cargo.parts.size() == 1 and cargo.parts[0].display_name == "Skid plate", "the spare part is loaded into the cargo hold")
	_check(rover.mass > mass + 100.0, "carried parts add their weight (%.0f -> %.0f kg)" % [mass, rover.mass])
	# Field repair with a kit; slower when hungry.
	condition.set_health(RoverCondition.Part.TIRES, 0.3)
	cargo.fed = false
	var repair: Dictionary = arm.actions().filter(func(a): return a.label.begins_with("Repair tires"))[0]
	_check(is_equal_approx(repair.seconds, arm.tuning.repair_seconds * arm.tuning.hungry_time_scale), "repairs take twice as long when hungry")
	var kits := cargo.repair_kits
	await _do_arm(func(a): return a.label.begins_with("Repair tires"))
	_check(is_equal_approx(condition.tires, 0.65) and cargo.repair_kits == kits - 1, "a repair kit mends 35%% (tires %.2f)" % condition.tires)
	# Recovery: right a rolled rover for fuel.
	rover.global_transform = Transform3D(Basis(Vector3.BACK, PI / 2.0), rover.global_position + Vector3.UP)
	await _frames(120)
	_check(rover.is_tipped(), "the rover is on its side")
	litres = fuel.litres
	_press(&"recover")
	await _frames(int((arm.tuning.recover_seconds + 0.5) * Engine.physics_ticks_per_second))
	_check(not rover.is_tipped(), "T has the arm winch the rover back onto its wheels")
	_check(is_equal_approx(litres - fuel.litres, arm.tuning.recover_fuel_l) or litres - fuel.litres > arm.tuning.recover_fuel_l,
		"winching costs %.0f L (spent %.1f)" % [arm.tuning.recover_fuel_l, litres - fuel.litres])
	# Moving: no arm.
	rover.linear_velocity = rover.global_basis.z * 8.0
	await physics_frame
	_check(not panel.open(), "the arm menu won't open while driving")
	condition.repair_all()


func _check_drone() -> void:
	print("-- drone")
	await _place(Transform3D(Basis.IDENTITY, Vector3(150.0, 0.6, -1300.0)))
	var litres := fuel.litres
	_press(&"drone")
	await _process_frames(30)
	_check(drone.flying and drone.current, "V launches the drone and the view switches to it")
	_check(absf(litres - fuel.litres - drone.tuning.fuel_cost_l) < 0.05, "a drone flight costs %.1f L" % drone.tuning.fuel_cost_l)
	await _process_frames(90)
	_check(drone.global_position.y > rover.global_position.y + 5.0, "the drone climbs above the rover")
	var pitch := rad_to_deg(-drone.global_basis.z.angle_to(Vector3(drone.global_basis.z.x, 0.0, drone.global_basis.z.z)))
	_check(absf(pitch) < 30.0, "the drone looks out at a shallow angle (%.0f° down)" % absf(pitch))
	_check(drone.feed.visible and drone.feed.timecode() != "00:00:00:00", "the drone view shows the camcorder feed (%s)" % drone.feed.timecode())
	var t0 := Time.get_ticks_msec()
	while drone.flying and Time.get_ticks_msec() - t0 < 30000:
		await process_frame
	_check(not drone.flying and rover.get_node("CabinCamera").current, "the drone lands after its flight and the cabin view returns")
	_check(not drone.feed.visible, "the camcorder feed goes away with the drone")
	fuel.set_level(0.5)
	_press(&"drone")
	await process_frame
	_check(not drone.flying, "no drone without fuel to charge it")
	fuel.set_level(45.0)


## Gate B: a full shelter-to-shelter leg, start to finish, on a fresh run.
func _check_leg() -> void:
	print("-- Gate B: one full leg")
	await _load()
	flow.leave_shelter()
	await _frames(60)
	var start_fuel := fuel.litres
	var t0 := flow._clock
	var path: Array[Vector3] = []
	for id in [&"bend_south", &"fork", &"dry_bend_1", &"dry_bend_2", &"merge", &"collapse_south"]:
		path.append(roads.stop_position(id))
	# Off the road before the barrier, around the east side of the rubble, via the yard.
	var span: RoadSpan = roads.layout.spans.filter(func(s): return s.is_broken())[0]
	var a := roads.stop_position(span.from)
	var b := roads.stop_position(span.to)
	var along := (b - a).normalized()
	var east := Vector3(along.z, 0.0, -along.x)
	if east.x < 0.0:
		east = -east
	path.append(a.lerp(b, 0.12))
	path.append(a.lerp(b, span.broken_from) + east * 48.0 - along * 15.0)
	var yard := roads.stop_position(&"yard")
	var reached := await _drive(path)
	_check(reached, "the autopilot reaches the collapse")
	var fuel_crate: SalvageCrate = get_nodes_in_group(&"salvage").filter(func(c): return c.kind == SalvageCrate.Kind.FUEL)[0]
	reached = await _drive([yard + (a.lerp(b, span.broken_from) + east * 48.0 - yard).normalized() * 20.0, fuel_crate.global_position + (yard - fuel_crate.global_position).normalized() * 7.0], 3.0, 9.0)
	_check(reached, "the autopilot reaches the salvage yard")
	await _stop()
	var before := fuel.litres
	await _do_arm(func(x): return x.label.begins_with("Salvage: fuel"))
	var salvaged := fuel.litres - before
	_check(salvaged > 10.0, "picked up %.1f L at the yard" % salvaged)
	path = [a.lerp(b, span.broken_to) + east * 48.0 + along * 15.0, a.lerp(b, 0.75), b]
	var shelter_b := roads.shelter(&"shelter_b")
	path.append(shelter_b.global_transform * Vector3(0.0, 0.0, 30.0))
	path.append(shelter_b.global_transform * Vector3(0.0, 0.0, 0.0))
	reached = await _drive(path, 5.0)
	_check(reached, "the autopilot drives into Shelter 12")
	await _stop()
	await _frames(60)
	_check(hud.prompt_text().contains("get out"), "a prompt offers to get out (\"%s\")" % hud.prompt_text())
	_press(&"interact")
	await process_frame
	var minutes := (flow._clock - t0) / 60.0
	var used := start_fuel + salvaged - fuel.litres
	print("leg: %.1f min, %.2f km, %.1f L used (%.0f%% of a full tank), %.1f L left; tires %.0f%%, chassis %.0f%%" % [
		minutes, flow.distance_m / 1000.0, used, used / fuel.tuning.capacity_l * 100.0, fuel.litres, condition.tires * 100.0, condition.chassis * 100.0])
	_check(flow.state == GameFlow.State.SHELTER and screen.shelter == shelter_b, "F gets out at Shelter 12")
	_check(flow.legs_completed == 1 and screen._status.text.begins_with("Leg complete"), "the leg counts as complete (\"%s\")" % screen._status.text.get_slice("\n", 0))
	_check(not cargo.fed, "the meal is used up by the leg")
	_check(fuel.litres > 0.0, "the leg can be driven on the starting fuel plus the yard's")


## Follow points on the ground; true if the last is reached. Steers by the angle to the next
## point, and slows for corners and rough ground.
func _drive(points: Array, final_radius := 12.0, cruise := 17.0) -> bool:
	var i := 0
	var frames := 0
	var stuck := 0.0
	while i < points.size():
		frames += 1
		if frames > 120 * 400:
			return false
		var target: Vector3 = points[i]
		var to := target - rover.global_position
		to.y = 0.0
		var radius := final_radius if i == points.size() - 1 else 12.0
		if to.length() < radius:
			i += 1
			continue
		var fwd := rover.global_basis.z
		fwd.y = 0.0
		var angle := fwd.signed_angle_to(to, Vector3.UP)
		var want := cruise
		if rover.surface and rover.surface.display_name == "Rough":
			want = minf(want, 9.0)
		if to.length() < 45.0:
			want = minf(want, 8.0 if i < points.size() - 1 else 4.0)
		want *= clampf(1.0 - absf(angle) / 1.2, 0.3, 1.0)
		var speed := rover.forward_speed
		var accel := clampf((want - speed) * 0.25 + want / 40.0, 0.0, 1.0)
		var brake := clampf((speed - want - 1.0) * 0.3, 0.0, 1.0)
		if brake > 0.0:
			accel = 0.0
		var steer := clampf(angle * 2.0, -1.0, 1.0)
		rover.input_override = func(): return {accelerate = accel, reverse = brake, steer = steer, handbrake = false}
		await physics_frame
		if speed < 0.5 and accel > 0.5:
			stuck += 1.0 / Engine.physics_ticks_per_second
			if stuck > 4.0:
				print("autopilot stuck at ", rover.global_position, " heading for ", target)
				return false
		else:
			stuck = 0.0
	rover.input_override = Callable()
	return true


## Brake to a standstill (holding brake alone would start reversing), then hold the handbrake.
func _stop() -> void:
	rover.input_override = func(): return {accelerate = 0.0, reverse = 1.0 if rover.forward_speed > 0.3 else 0.0, steer = 0.0, handbrake = rover.forward_speed <= 0.3}
	await _frames(180)
	rover.input_override = Callable()


func _do_arm(pick: Callable) -> void:
	var list := arm.actions().filter(pick)
	if list.is_empty():
		print("arm menu at ", rover.global_position, ": ", arm.actions().map(func(x): return x.label))
		_check(false, "arm action available")
		return
	if not arm.start(list[0]):
		print("arm would not start: ", list[0].label, " (", list[0].why, "), speed %.2f" % rover.linear_velocity.length())
	while arm.busy:
		await physics_frame


func _wear_per_km(at: Transform3D) -> float:
	await _place(at)
	condition.repair_all()
	var start := rover.global_position
	rover.input_override = func(): return {accelerate = clampf((8.0 - rover.forward_speed) * 0.5, 0.0, 1.0), reverse = 0.0, steer = 0.0, handbrake = false}
	await _frames(int(6.0 * Engine.physics_ticks_per_second))
	var km := rover.global_position.distance_to(start) / 1000.0
	return (1.0 - condition.tires) / maxf(km, 0.001)


func _load() -> void:
	if level:
		paused = false
		level.free()
	level = load(ROUTE).instantiate()
	root.add_child(level)
	rover = level.get_node("Rover")
	fuel = rover.get_node("FuelTank")
	flow = level.get_node("GameFlow")
	hud = level.get_node("Hud")
	screen = level.get_node("ShelterScreen")
	roads = level.get_node("Roads")
	condition = rover.get_node("RoverCondition")
	loadout = rover.get_node("Loadout")
	cargo = rover.get_node("Cargo")
	arm = rover.get_node("RobotArm")
	drone = rover.get_node("DroneCamera")
	await _process_frames(10)


func _place(at: Transform3D) -> void:
	rover.input_override = Callable()
	rover.global_transform = at
	rover.linear_velocity = Vector3.ZERO
	rover.angular_velocity = Vector3.ZERO
	condition.settle()
	rover.input_override = _throttle.bind(0.0, 0.0)
	await _frames(60)


func _throttle(accel: float, brake: float) -> Dictionary:
	return {accelerate = accel, reverse = brake, steer = 0.0, handbrake = false}


func _ray_down(from: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 20.0)
	q.exclude = [rover.get_rid()]
	return rover.get_world_3d().direct_space_state.intersect_ray(q)


func _press(action: StringName) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)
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
