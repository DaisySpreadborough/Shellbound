extends SceneTree
## Headless checks for the run loop on a generated region: salvage caches in the plan
## (seeded, beside the roads, out in the open, a stash with a flare at every tower), the
## run kit (one flare, no salvage, the stock 45 L tank), salvage from a cache that stays
## taken, tank upgrades bought at a shelter, the flare and the roof crane carrying the
## rover back to the last shelter, and running dry with no flare: the cold, the drone's
## last flight to the nearest depot, the end of the run, and a new seed after it.
##   godot --headless --path game --script res://tests/run_test.gd

const REGION := "res://levels/region/region.tscn"
const FULL := preload("res://data/region.tres")
const SMALL := preload("res://data/region_test.tres")

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_caches(RegionGenerator.generate("KT4-MZ8", FULL), "full scale")
	_check_caches(RegionGenerator.generate("daisy", FULL), "full scale")
	_check_caches(RegionGenerator.generate("KT4-MZ8", SMALL), "quarter scale")
	_check_kit()
	await _check_level()
	if _failures.is_empty():
		print("RUN TEST PASSED")
		quit(0)
	else:
		for f in _failures:
			printerr("FAILED: ", f)
		quit(1)


func _check_caches(plan: RegionPlan, what: String) -> void:
	print("caches (%s): %s" % [what, plan.summary()])
	var t := plan.tuning
	_check(plan.caches.size() > 20, "salvage caches are scattered over the map (%d)" % plan.caches.size())
	var again := RegionGenerator.generate(plan.seed_text, t)
	var same := again.caches.size() == plan.caches.size()
	for i in mini(again.caches.size(), plan.caches.size()):
		same = same and again.caches[i].pos == plan.caches[i].pos and again.caches[i].crates.size() == plan.caches[i].crates.size()
	_check(same, "the same seed puts the same caches in the same places")
	var costs := 0
	for c in RunTuning.new().tank_costs:
		costs += c
	_check(plan.salvage_left() >= costs * 3, "enough salvage on the map for every tank upgrade, three times over (%d, need %d)" % [plan.salvage_left(), costs])
	_check(plan.flares_left() >= plan.towers.size(), "flares to be found (%d)" % plan.flares_left())
	var towers := {}
	var clear := true
	var on_road := 0
	var remote := 0
	for c in plan.caches:
		if c.tower >= 0:
			towers[c.tower] = c.crates.any(func(x): return x.kind == SalvageCrate.Kind.FLARE)
		if c.remote:
			remote += 1
		clear = clear and plan.hall_at(c.pos) < 0 and plan.tower_distance(c.pos) > t.tower_radius_m
		if plan.road_distance(c.pos) < t.road_width_m:
			on_road += 1
	_check(towers.size() == plan.towers.size() and not towers.values().has(false), "every tower's base has a stash with a flare in it")
	_check(remote > 0, "some caches are out in the open, off the roads (%d)" % remote)
	_check(clear, "no cache stands in a hall or a tower")
	_check(on_road == 0, "no cache sits on a road (%d)" % on_road)


func _check_kit() -> void:
	print("tuning")
	var t: RunTuning = load("res://data/run.tres")
	_check(t.tank_tiers_l == [45.0, 70.0, 100.0, 140.0], "tank sizes are 45 / 70 / 100 / 140 L")
	_check(t.start_flares == 1 and t.max_flares == 1, "one flare to start, one in the rack at a time")


func _check_level() -> void:
	print("level")
	var script = load("res://levels/region/region.gd")
	script.next_seed = "KT4-MZ8"
	script.next_test_scale = true
	var level: Node = load(REGION).instantiate()
	# Short timings so the test doesn't sit through the full scenes.
	var run: RunLoop = level.get_node("RunLoop")
	run.tuning = run.tuning.duplicate()
	run.tuning.crane_delay_s = 1.0
	run.tuning.crane_descend_s = 2.0
	run.tuning.crane_grab_s = 0.5
	run.tuning.crane_lift_s = 2.0
	run.tuning.succumb_s = 6.0
	run.tuning.stranded_after_s = 0.5
	root.add_child(level)
	await _frames(10)
	var rover: Rover = level.get_node("Rover")
	var world: RegionWorld = level.world
	var flow: GameFlow = level.flow
	var plan: RegionPlan = level.plan
	var fuel: FuelTank = rover.get_node("FuelTank")
	var screen: ShelterScreen = level.get_node("ShelterScreen")
	var kit := RunKit.of(rover)
	_check(kit != null, "the rover carries a run kit")
	if kit == null:
		return
	_check(kit.flares == 1 and kit.salvage == 0 and is_equal_approx(kit.tank_l(), 45.0), "the run starts with one flare, no salvage and the 45 L tank")
	_check(is_equal_approx(fuel.tuning.capacity_l, 45.0) and is_equal_approx(fuel.litres, 45.0), "...full (%.1f / %.1f L)" % [fuel.litres, fuel.tuning.capacity_l])
	_check(flow.state == GameFlow.State.SHELTER and not flow.empty_tank_ends_run, "it starts in a shelter, and an empty tank doesn't end it by itself")
	_check(not kit.add_flare(), "a second flare doesn't fit the rack")

	# Tank upgrade at the shelter's tablet.
	_check(not screen.upgrade_tank(), "no tank upgrade without salvage")
	kit.add_salvage(5)
	fuel.set_level(30.0)
	_check(screen.upgrade_tank(), "4 salvage fits the 70 L tank")
	_check(is_equal_approx(fuel.tuning.capacity_l, 70.0) and is_equal_approx(fuel.litres, 70.0), "...and the shelter pump fills it (%.1f / %.1f L)" % [fuel.litres, fuel.tuning.capacity_l])
	_check(kit.salvage == 1 and kit.next_tank().litres == 100.0 and not kit.can_upgrade_tank(), "the next tank (100 L) needs more salvage")
	_check(is_equal_approx(load("res://data/fuel.tres").capacity_l, 60.0), "the shared fuel tuning is left alone")

	flow.leave_shelter()
	await _frames(30)

	# A salvage cache: stream it in, empty its scrap with the arm's action, and it stays empty.
	var ci := -1
	for i in plan.caches.size():
		if plan.caches[i].crates.any(func(x): return x.kind == SalvageCrate.Kind.SALVAGE) and not plan.caches[i].crates.any(func(x): return x.kind == SalvageCrate.Kind.FLARE):
			ci = i
			break
	_check(ci >= 0, "a cache with scrap and no flare")
	var home := world.rover_map()
	if ci >= 0:
		var c: Dictionary = plan.caches[ci]
		world.build_around(c.pos)
		await _frames(2)
		var node := world.cache_node(ci)
		_check(node != null, "the cache streams in near it")
		if node:
			var before := kit.salvage
			var want := 0
			for crate in node.crates:
				if crate.kind == SalvageCrate.Kind.SALVAGE:
					want += int(crate.amount)
					print("  ", crate.take_into(rover))
			_check(kit.salvage == before + want, "scrap goes into the run's salvage (%d -> %d)" % [before, kit.salvage])
			_check(node.is_empty() or node.crates.any(func(x): return x.kind == SalvageCrate.Kind.FUEL), "...and the crates are empty")
			world.call(&"_update_props", c.pos + Vector2(5000.0, 0.0))
			await _frames(2)
			world.call(&"_update_props", c.pos)
			await _frames(2)
			var back := world.cache_node(ci)
			var left := 0
			if back:
				for crate in back.crates:
					if crate.kind == SalvageCrate.Kind.SALVAGE:
						left += int(crate.amount)
			_check(back != null and back != node and left == 0, "a cache stays emptied after streaming out and back in")
		world.build_around(home)
		await _frames(2)

	# Run dry a few kilometres out (the planet's curve drops things there by metres), then
	# throw the flare switch.
	var home_pos: Vector2 = plan.shelters[plan.start_shelter].pos
	var far := -1
	for i in plan.caches.size():
		var d: float = plan.caches[i].pos.distance_to(home_pos)
		if d > 2500.0 and d < 6000.0 and (far < 0 or d > plan.caches[far].pos.distance_to(home_pos)):
			far = i
	_check(far >= 0, "a spot a few km from the start shelter")
	var out_at: Vector2 = plan.caches[maxi(far, 0)].pos + Vector2(14.0, 0.0)
	world.move_rover_to(out_at, plan.height_at(out_at) + 1.5)
	rover.linear_velocity = Vector3.ZERO
	rover.input_override = func(): return {accelerate = 0.0, reverse = 0.0, steer = 0.0, handbrake = true}
	await _seconds(1.0)
	var picked_up := rover.global_position
	_check(run.fire_flare(), "the flare switch fires the flare")
	_check(kit.flares == 0 and flow.state == GameFlow.State.CUTSCENE, "...using the flare; the crane has the rover now")
	var grabbed := [false]
	run.rescue.grabbed.connect(func(): grabbed[0] = true)
	await _seconds(CraneRescue.FLARE_RISE_S + 1.5)
	var cam := root.get_viewport().get_camera_3d()
	_check(cam != null and cam.name == "CraneCamera", "a ground camera watches the crane come down (%s)" % (cam.name if cam else "none"))
	await _seconds(2.2)
	_check(grabbed[0], "the claws close round the rover")
	await _seconds(1.5)
	var high := rover.global_position.y - picked_up.y
	high = maxf(high, rover.global_position.y - picked_up.y)
	print("  lifted %.0f m" % high)
	_check(high > 20.0, "the crane lifts the rover up (%.0f m)" % high)
	await _seconds(4.0)
	var set_down_at := world.rover_map()
	print("  picked up %.1f km from the shelter" % (out_at.distance_to(home_pos) / 1000.0))
	_check(set_down_at.distance_to(home_pos) < 40.0, "the rover is set down in the last shelter (%.0f m from it)" % set_down_at.distance_to(home_pos))
	_check(flow.state == GameFlow.State.SHELTER, "...and the driver gets out there")
	_check(run.phase == RunLoop.Phase.ROAMING and rover.gravity_scale > 0.0, "...with the rover its own again")
	_check(level.chart.rescues.size() == 1, "the chart marks where the crane came down")
	_check(not run.fire_flare(), "no flare left to fire")
	var black: ColorRect = run.get("_black")
	_check(black.color.a < 0.05, "the screen fades back in at the shelter, while its tablet is up (black %.2f)" % black.color.a)
	var start_shelter := world.shelter_node(plan.start_shelter)
	var shelter_y := start_shelter.global_position.y
	_check(absf(shelter_y - plan.shelters[plan.start_shelter].height) < 0.3, "the shelter stands on the ground, not sunk by the curve (y %.2f, ground %.2f)" % [shelter_y, plan.shelters[plan.start_shelter].height])
	flow.leave_shelter()
	await _seconds(2.0)
	var floor_y := rover.global_position.y
	_check(absf(floor_y - shelter_y) < 2.0, "the rover sits on the shelter floor and doesn't fall through the map (%.1f m from it)" % (floor_y - shelter_y))
	flow.enter_shelter(start_shelter)
	await _frames(5)

	# Run dry, no flare: the cold, the drone's last flight, the end.
	flow.leave_shelter()
	await _frames(10)
	rover.global_transform = start_shelter.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 1.0, 60.0))
	rover.linear_velocity = Vector3.ZERO
	fuel.set_level(0.0)
	await _seconds(1.5)
	_check(run.phase == RunLoop.Phase.SUCCUMBING, "stranded with no fuel and no flare, the cabin starts to go cold")
	await _seconds(3.0)
	_check(run.cabin_c < 0.0 and run.air_pct < 20.0, "the cabin gets cold and the air thin (%.0f °C, %.1f %%)" % [run.cabin_c, run.air_pct])
	cam = root.get_viewport().get_camera_3d()
	_check(run.drone_camera != null and cam == run.drone_camera, "the drone lifts off and takes the view")
	_check(run.marked_depot >= 0 and run.marked_depot == run.nearest_depot(world.rover_map()), "it marks the nearest depot with fuel")
	if run.drone_camera:
		var up := run.drone_camera.global_position.y - rover.global_position.y
		print("  drone %.0f m up" % up)
		_check(up > 10.0, "...climbing toward the roof (%.0f m)" % up)
	await _seconds(7.5)
	_check(run.phase == RunLoop.Phase.DEAD and flow.state == GameFlow.State.LOST, "the run ends")
	_check(script.next_seed == "", "...and the next run gets a new map")
	level.queue_free()
	await _frames(2)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _seconds(s: float) -> void:
	await _frames(int(s * Engine.physics_ticks_per_second))
