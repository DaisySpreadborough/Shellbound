extends SceneTree
## Headless checks for the procedural map prototype: the generator's rules (towers, one
## true tower, shelters thinning toward towers, a joined-up road graph with two ways into
## every tower, depots on every link longer than a tank, freezers and ovens over roads,
## container yards clear of the roads), seeds (same seed, same map),
## then the streamed level: the rover starts in a shelter on the ground, drives a road,
## the floating origin shifts without a jolt, curvature is on, depots pump and stay
## spent, yard robots roll, the halls stream in with icy and hot floors, and shelters
## refill the tank.
##   godot --headless --path game --script res://tests/region_test.gd

const REGION := "res://levels/region/region.tscn"
const FULL := preload("res://data/region.tres")
const SMALL := preload("res://data/region_test.tres")
const SEEDS := ["KT4-MZ8", "daisy", "HQ7-W3N"]

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_seeds()
	for s in SEEDS:
		_check_plan(RegionGenerator.generate(s, FULL))
	_check_plan(RegionGenerator.generate("KT4-MZ8", SMALL))
	await _check_level()
	if _failures.is_empty():
		print("REGION TEST PASSED")
		quit(0)
	else:
		for f in _failures:
			printerr("FAILED: ", f)
		quit(1)


func _check_seeds() -> void:
	print("seeds")
	_check(RegionSeed.format(" kt4mz8 ") == "KT4-MZ8", "typed seeds are tidied (%s)" % RegionSeed.format(" kt4mz8 "))
	_check(RegionSeed.to_int("kt4-mz8") == RegionSeed.to_int("KT4MZ8"), "case and dashes don't change a seed")
	var code := RegionSeed.random_code()
	_check(code.length() == 7 and code[3] == "-", "random seeds read like ABC-DEF (%s)" % code)
	var a := RegionGenerator.generate("KT4-MZ8", FULL)
	var b := RegionGenerator.generate("KT4-MZ8", FULL)
	var c := RegionGenerator.generate("KT4-MZ9", FULL)
	_check(a.summary() == b.summary(), "the same seed builds the same map")
	var same := a.shelters.size() == b.shelters.size()
	for i in mini(a.shelters.size(), b.shelters.size()):
		same = same and a.shelters[i].pos == b.shelters[i].pos
	same = same and a.true_tower == b.true_tower and a.depots.size() == b.depots.size()
	_check(same, "...down to every shelter and the true tower")
	_check(a.summary() != c.summary(), "a different seed builds a different map")
	var key := a.chunk_key_of(a.shelters[a.start_shelter].pos)
	_check(a.chunk_heights(key, 8.0) == b.chunk_heights(key, 8.0), "...and the same ground")


func _check_plan(plan: RegionPlan) -> void:
	_check(plan != null, "a map is generated")
	if plan == null:
		return
	var t := plan.tuning
	print(plan.summary())
	_check(plan.towers.size() >= 4, "at least four towers (%d)" % plan.towers.size())
	var trues := plan.towers.filter(func(x): return x.is_true).size()
	_check(trues == 1, "exactly one true tower (%d)" % trues)
	var spacing := t.s(t.tower_spacing_m)
	var ok_spacing := true
	for i in plan.towers.size():
		var nearest := INF
		for j in plan.towers.size():
			if i != j:
				nearest = minf(nearest, plan.towers[i].pos.distance_to(plan.towers[j].pos))
		ok_spacing = ok_spacing and absf(nearest - spacing) < spacing * 0.25
	_check(ok_spacing, "towers about %.1f km from their nearest neighbour" % (spacing / 1000.0))
	var start: Dictionary = plan.shelters[plan.start_shelter]
	_check(start.zone == RegionPlan.Zone.OPEN, "the start shelter is in open land")
	# Every shelter reachable; every tower's base by two roads.
	var seen := {plan.start_shelter: true}
	var stack: Array[int] = [plan.start_shelter]
	while not stack.is_empty():
		for n in plan.neighbours(stack.pop_back()):
			if not seen.has(n):
				seen[n] = true
				stack.append(n)
	_check(seen.size() == plan.shelters.size(), "every shelter can be reached (%d/%d)" % [seen.size(), plan.shelters.size()])
	var bases_ok := true
	for tw in plan.towers:
		bases_ok = bases_ok and plan.neighbours(tw.base_shelter).size() >= 2
	_check(bases_ok, "every tower's base shelter has at least two roads in")
	var degrees_ok := true
	var two_plus := 0
	for i in plan.shelters.size():
		var d := plan.neighbours(i).size()
		degrees_ok = degrees_ok and d >= 1 and d <= t.max_links + 1
		if d >= 2:
			two_plus += 1
	_check(degrees_ok, "every shelter has 1 to %d links" % (t.max_links + 1))
	_check(two_plus >= plan.shelters.size() * 0.9, "almost every shelter has two ways out (%d/%d)" % [two_plus, plan.shelters.size()])
	# Shelters thin out toward the towers: links are longer there.
	var by_zone := {}
	for r in plan.roads:
		if r.b < 0:
			continue
		if not by_zone.has(r.zone):
			by_zone[r.zone] = []
		by_zone[r.zone].append(r.length)
	var open := _mean(by_zone.get(RegionPlan.Zone.OPEN, []))
	var near := _mean(by_zone.get(RegionPlan.Zone.BASE, []) + by_zone.get(RegionPlan.Zone.APPROACH, []))
	_check(near > open * 1.3, "links near towers are longer (%.1f km vs %.1f km in open land)" % [near / 1000.0, open / 1000.0])
	# Depots on every long link, never dry where a link depends on them.
	var depots_ok := true
	for ri in plan.roads.size():
		var r: Dictionary = plan.roads[ri]
		if r.b < 0 or r.length <= t.s(t.depot_link_m):
			continue
		var on := plan.depots.filter(func(d): return d.road == ri and not d.dry)
		depots_ok = depots_ok and not on.is_empty()
	_check(depots_ok, "every link longer than %.1f km has a working depot" % (t.s(t.depot_link_m) / 1000.0))
	_check(plan.depots.all(func(d): return not (d.required and d.dry)), "no depot a link needs is dry")
	_check_halls(plan)
	# Each chunk carries exactly the road that runs through it, so its collision comes with it.
	var pieces_ok := true
	for key: Vector2i in plan.chunk_pieces:
		for piece: Array in plan.chunk_pieces[key]:
			var rp: PackedVector2Array = plan.roads[piece[0]].points
			for k in range(piece[1], piece[2]):
				pieces_ok = pieces_ok and plan.chunk_key_of(rp[k]) == key
	_check(pieces_ok, "road pieces stay inside the chunk that builds them")
	# Roads are flat where they run: the ground under a road point is the road's height.
	var r0: Dictionary = plan.roads[0]
	var mid: int = r0.points.size() / 2
	var dh := absf(plan.height_at(r0.points[mid]) - r0.heights[mid])
	_check(dh < 0.1, "ground under a road sits at the road's height (%.3f m off)" % dh)


func _check_level() -> void:
	print("level")
	var script = load("res://levels/region/region.gd")
	script.next_seed = "KT4-MZ8"
	script.next_test_scale = true
	var level: Node = load(REGION).instantiate()
	root.add_child(level)
	await _frames(10)
	var rover: Rover = level.get_node("Rover")
	var world: RegionWorld = level.world
	var flow: GameFlow = level.flow
	var fuel: FuelTank = rover.get_node("FuelTank")
	var plan: RegionPlan = level.plan
	_check(plan.tuning.scale < 1.0, "--test-scale / the panel picks the small map")
	_check(flow.state == GameFlow.State.SHELTER, "the run starts in a shelter")
	_check(is_equal_approx(fuel.tuning.capacity_l, 45.0) and is_equal_approx(fuel.litres, 45.0), "with the stock 45 L tank, full (%.1f L)" % fuel.litres)
	_check(RegionWorld.curve_radius > 1e6, "planet curvature is on")
	var chart: RegionChart = level.chart
	_check(chart != null and chart.get_parent() != null, "the shelter screen shows the region's chart")

	# Out of the door and along the first road.
	flow.leave_shelter()
	await _frames(120)
	var y0 := rover.global_position.y
	var start_map := world.rover_map()
	var si := plan.start_shelter
	var road: Dictionary = plan.roads[plan.shelters[si].links[0]]
	var pts: PackedVector2Array = road.points
	if road.a != si:
		pts.reverse()
	var target := [3]
	# Pure pursuit: aim 30 m ahead of the nearest centre-line point.
	rover.input_override = func():
		var here := world.rover_map()
		var c: int = target[0]
		for m in range(maxi(c - 3, 0), mini(c + 6, pts.size())):
			if here.distance_to(pts[m]) < here.distance_to(pts[c]):
				c = m
		target[0] = c
		var aim := mini(c + 2, pts.size() - 1)
		var want := world.map_to_world(pts[aim], rover.global_position.y) - rover.global_position
		var steer := clampf(rover.global_basis.z.signed_angle_to(want, Vector3.UP) * 1.5, -1.0, 1.0)
		return {accelerate = 0.7 if rover.forward_speed < 14.0 else 0.0, reverse = 0.0, steer = steer, handbrake = false}
	for k in 5:
		await _seconds(5.0)
		var here := world.rover_map()
		var off := INF
		for m in pts.size() - 1:
			off = minf(off, here.distance_to(Geometry2D.get_closest_point_to_segment(here, pts[m], pts[m + 1])))
		print("  t=%ds target %d/%d, %.1f m off the centre line, on %s" % [(k + 1) * 5, target[0], pts.size(), off, rover.surface.display_name])
	var moved := world.rover_map().distance_to(start_map)
	print("drove %.0f m along the road, %.1f km/h, on %s, y %.2f -> %.2f" % [moved, rover.forward_speed * 3.6,
		rover.surface.display_name, y0, rover.global_position.y])
	_check(moved > 250.0, "the rover drives out along a road (%.0f m)" % moved)
	# The road out may run into a freezer or an oven (its floor is the road there).
	_check(rover.surface.display_name in ["Road", "Ice", "Oven floor"], "...on the road surface (%s)" % rover.surface.display_name)
	_check(not rover.is_tipped(), "...upright")
	_check(world.loaded_chunk_count() > 9, "chunks stream in around it (%d)" % world.loaded_chunk_count())

	# The floating origin: drive past the rebase distance and the world shifts back.
	var before := world.rover_map()
	var v_before := rover.linear_velocity
	var tw := rover.global_position
	tw.x = signf(tw.x if absf(tw.x) > 1.0 else 1.0) * (plan.tuning.rebase_m + 40.0)
	# Put the rover beyond the rebase line on the same map spot by moving the world
	# origin instead, then let the shift happen.
	world.origin_x -= tw.x - rover.global_position.x
	for n: Node3D in world.get_node("Chunks").get_children() + world.get_node("Props").get_children():
		n.position.x += tw.x - rover.global_position.x
	rover.global_position = tw
	await _frames(2)
	var after := world.rover_map()
	_check(absf(rover.global_position.x) < plan.tuning.rebase_m, "the origin shifts back near the rover (x %.0f)" % rover.global_position.x)
	_check(after.distance_to(before) < 3.0, "...without moving it on the map (%.2f m)" % after.distance_to(before))
	await _seconds(2.0)
	_check(rover.linear_velocity.length() > v_before.length() * 0.6 and not rover.is_tipped(), "...and it drives on (%.1f m/s)" % rover.linear_velocity.length())
	rover.input_override = func(): return {accelerate = 0.0, reverse = 1.0, steer = 0.0, handbrake = true}
	await _seconds(4.0)

	# A depot pumps into the tank and stays spent after streaming out and back.
	var di := -1
	for i in plan.depots.size():
		if plan.depots[i].stock > 10.0 and world.rover_map().distance_to(plan.depots[i].pos) < 3000.0:
			di = i
			break
	_check(di >= 0, "a full depot within 3 km")
	if di >= 0:
		await _visit_depot(level, world, rover, fuel, plan, di)

	# The giant halls and the yard robots.
	await _check_robots(world)
	await _visit_hall(world, rover, plan, RegionPlan.HallKind.FREEZER)
	await _visit_hall(world, rover, plan, RegionPlan.HallKind.OVEN)
	rover.input_override = Callable()

	# The shelter pump fills the tank for free.
	var shelter := world.shelter_node(plan.start_shelter)
	if shelter == null:
		world.build_around(plan.shelters[plan.start_shelter].pos)
		shelter = world.shelter_node(plan.start_shelter)
	rover.input_override = Callable()
	fuel.set_level(5.0)
	rover.global_transform = shelter.spawn_transform()
	rover.linear_velocity = Vector3.ZERO
	await _frames(30)
	flow.enter_shelter(shelter)
	_check(is_equal_approx(fuel.litres, 45.0), "a shelter fills the tank (%.1f L)" % fuel.litres)
	flow.leave_shelter()

	# Leaving the level turns the curvature off again for the hand-built levels.
	level.queue_free()
	await process_frame
	await process_frame
	_check(is_zero_approx(RegionWorld.curve_radius), "curvature is off once the region is gone")


## Freezers and ovens: enough of each, ice and heat exactly inside them, a door at each
## end of the road through, flat floors, no shelter inside; yards keep clear of roads.
func _check_halls(plan: RegionPlan) -> void:
	var t := plan.tuning
	var freezers := plan.halls.filter(func(h): return h.kind == RegionPlan.HallKind.FREEZER).size()
	var ovens := plan.halls.size() - freezers
	_check(freezers >= t.hall_min_count and ovens >= t.hall_min_count, "freezers and ovens on the map (%d, %d)" % [freezers, ovens])
	var stretches_ok := true
	var through_ok := true
	for ri in plan.roads.size():
		var r: Dictionary = plan.roads[ri]
		var pts: PackedVector2Array = r.points
		for pair in [["ice", RegionPlan.HallKind.FREEZER], ["heat", RegionPlan.HallKind.OVEN]]:
			var from: int = r[pair[0] + "_from"]
			if from < 0:
				continue
			for k in range(from, r[pair[0] + "_to"] + 1):
				var hi := plan.hall_at(pts[k], 1.0)
				stretches_ok = stretches_ok and hi >= 0 and plan.halls[hi].kind == pair[1]
	for h in plan.halls:
		var r: Dictionary = plan.roads[h.link]
		var key := "ice_from" if h.kind == RegionPlan.HallKind.FREEZER else "heat_from"
		through_ok = through_ok and r[key] >= 0 and (h.doors as Array).size() >= 2
	_check(stretches_ok, "ice lies only inside freezers and heat only inside ovens")
	_check(through_ok, "every hall's road runs through it, in one door and out another")
	var flat_ok := true
	var empty_ok := true
	for h in plan.halls:
		for f: float in [-0.7, 0.7]:
			var p := RegionPlan.hall_to_map(h, Vector2(0.0, f * (h.half as Vector2).y))
			flat_ok = flat_ok and absf(plan.height_at(p) - h.floor) < 0.05
		for s in plan.shelters:
			empty_ok = empty_ok and plan.hall_at(s.pos, t.pad_radius_m) < 0
	_check(flat_ok, "hall floors are flat")
	_check(empty_ok, "no shelter stands in a hall")
	# Yards near the start: stacks keep clear of roads, robots have rail to run on.
	var key := plan.chunk_key_of(plan.shelters[plan.start_shelter].pos)
	var clear_ok := true
	var boxes := 0
	var robots := 0
	for dj in range(-2, 3):
		for di in range(-2, 3):
			var k := key + Vector2i(di, dj)
			var yard := ContainerYard.layout(plan, k, plan.chunk_heights(k, 16.0), 16.0, false)
			boxes += (yard.boxes as PackedFloat32Array).size() / 16
			robots += (yard.robots as Array).size()
			var origin := Vector2(k) * t.chunk_size_m
			for c: Array in yard.colliders:
				var centre := origin + Vector2(c[0].origin.x, c[0].origin.z)
				var segs: PackedInt32Array = plan.chunk_segments.get(k, PackedInt32Array())
				for m in range(0, segs.size(), 2):
					var rp: PackedVector2Array = plan.roads[segs[m]].points
					var d := Geometry2D.get_closest_point_to_segment(centre, rp[segs[m + 1]], rp[segs[m + 1] + 1]).distance_to(centre)
					# A box's half width is at least 6 m: its centre stays beyond the road's edge.
					clear_ok = clear_ok and d > t.road_width_m * 0.5 + 6.0
	_check(boxes > 1000, "container yards fill the land between the roads (%d boxes in 25 chunks)" % boxes)
	_check(robots > 0, "...with gantry robots on their rails (%d)" % robots)
	_check(clear_ok, "...and nothing stacked on a road")


## Drive into a hall on its road: the hall is built round the rover and the floor is its
## surface (ice in a freezer, hot plate in an oven).
func _visit_hall(world: RegionWorld, rover: Rover, plan: RegionPlan, kind: int) -> void:
	var hi := -1
	for i in plan.halls.size():
		if plan.halls[i].kind == kind:
			hi = i
			break
	var h: Dictionary = plan.halls[hi]
	var r: Dictionary = plan.roads[h.link]
	var from: int = r.ice_from if kind == RegionPlan.HallKind.FREEZER else r.heat_from
	var to: int = r.ice_to if kind == RegionPlan.HallKind.FREEZER else r.heat_to
	var k := (from + to) / 2
	var pts: PackedVector2Array = r.points
	world.build_around(pts[k])
	await _frames(2)
	var at := world.map_to_world(pts[k], r.heights[k] + 0.8)
	var ahead := world.map_to_world(pts[k + 1], r.heights[k + 1] + 0.8)
	rover.global_transform = Transform3D(Basis.looking_at(at - ahead, Vector3.UP), at)
	rover.linear_velocity = Vector3.ZERO
	rover.angular_velocity = Vector3.ZERO
	rover.input_override = func(): return {accelerate = 0.0, reverse = 0.0, steer = 0.0, handbrake = true}
	await _seconds(2.0)
	var node := world.hall_node(hi)
	var want := "Ice" if kind == RegionPlan.HallKind.FREEZER else "Oven floor"
	_check(node != null and node.is_inside_tree(), "the %s streams in round the rover" % RegionPlan.HALL_NAMES[kind])
	_check(rover.surface.display_name == want, "...and its road is %s (%s)" % [want, rover.surface.display_name])
	_check(not rover.is_tipped(), "...the rover sits upright inside")


func _check_robots(world: RegionWorld) -> void:
	var robots: Array = world.get_node("Chunks").find_children("*", "YardRobot", true, false)
	_check(not robots.is_empty(), "gantry robots work the yards round the rover (%d)" % robots.size())
	if robots.is_empty():
		return
	var moved := 0
	var before := {}
	for rb: YardRobot in robots:
		before[rb] = rb.global_position
	await _seconds(12.0)
	for rb: YardRobot in robots:
		if is_instance_valid(rb) and rb.global_position.distance_to(before[rb]) > 5.0:
			moved += 1
	_check(moved > 0, "...and they roll along their rails (%d of %d moved)" % [moved, robots.size()])


func _visit_depot(_level: Node, world: RegionWorld, rover: Rover, fuel: FuelTank, plan: RegionPlan, di: int) -> void:
	var dp: Dictionary = plan.depots[di]
	world.build_around(dp.pos)
	await _frames(2)
	var node: FuelDepot = null
	for n in rover.get_tree().get_nodes_in_group(&"depot"):
		if (n as FuelDepot).record == dp:
			node = n
	_check(node != null, "the depot streams in near the rover")
	if node == null:
		return
	fuel.set_level(10.0)
	var pump_spot := node.global_transform * Vector3(4.0, 0.8, 0.0)
	rover.input_override = func(): return {accelerate = 0.0, reverse = 0.0, steer = 0.0, handbrake = true}
	rover.global_transform = Transform3D(Basis.IDENTITY, pump_spot)
	rover.linear_velocity = Vector3.ZERO
	rover.angular_velocity = Vector3.ZERO
	await _seconds(1.5)
	var stock0 := node.stock()
	_check(node.rover_parked() == rover, "stopping at the pump parks the rover there")
	_check(node.toggle_pump(), "F starts the pump")
	await _seconds(3.0)
	node.toggle_pump()  # stop it
	var got := fuel.litres - 10.0
	print("pumped %.1f L, depot %.1f -> %.1f L" % [got, stock0, node.stock()])
	_check(got > 5.0, "fuel flows into the tank (%.1f L)" % got)
	_check(absf((stock0 - node.stock()) - got) < 0.2, "...out of the depot's stock")
	# Stream it out and back: the stock stays spent.
	var left := node.stock()
	var far: Vector2 = dp.pos + Vector2(plan.tuning.props_m + 2000.0, 0.0)
	world.call(&"_update_props", far)
	await _frames(2)
	world.call(&"_update_props", dp.pos)
	await _frames(2)
	var again: FuelDepot = null
	for n in rover.get_tree().get_nodes_in_group(&"depot"):
		if (n as FuelDepot).record == dp:
			again = n
	_check(again != null and again != node and is_equal_approx(again.stock(), left), "depots never refill (%.1f L after streaming back in)" % (again.stock() if again else -1.0))


func _mean(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var total := 0.0
	for v in values:
		total += v
	return total / values.size()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _seconds(s: float) -> void:
	await _frames(int(s * Engine.physics_ticks_per_second))
