extends SceneTree
## Renders still frames of a generated region, for checking the procedural map by eye.
## Needs a real renderer (not --headless):
##   godot --path game --script res://tools/capture_region.gd -- <out_dir> [seed] [quality]

const REGION := "res://levels/region/region.tscn"

var level: Node
var world: RegionWorld
var plan: RegionPlan
var rover: Rover
var spare: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://region_shots"
	var seed_text: String = args[1] if args.size() > 1 else "KT4-MZ8"
	var quality: String = args[2] if args.size() > 2 else "medium"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	var script = load("res://levels/region/region.gd")
	script.next_seed = seed_text
	level = load(REGION).instantiate()
	root.add_child(level)
	root.get_node("VisualQuality").call(&"set_quality", quality)
	world = level.world
	plan = level.plan
	rover = level.get_node("Rover")
	await _frames(5)
	# The shelter map at the start.
	await _shot(out_dir, "chart")
	level.flow.leave_shelter()
	spare = Camera3D.new()
	spare.far = 40000.0
	spare.fov = 70.0
	level.add_child(spare)

	# On the road out of the start shelter, in the cab.
	var si := plan.start_shelter
	var road: Dictionary = plan.roads[plan.shelters[si].links[0]]
	var pts: PackedVector2Array = road.points
	# Road surface: the ground beside it plus the embankment's lift.
	var hs := PackedFloat32Array()
	for m in pts.size():
		hs.append(road.heights[m] + road.lift[m])
	if road.a != si:
		pts.reverse()
		hs.reverse()
	var k := mini(14, pts.size() - 3)
	await _place_rover(pts[k], hs[k], pts[k + 2])
	level.get_node("Rover/CabinCamera").make_current()
	await _shot(out_dir, "cabin_road")
	# Behind and above the rover, looking down the road.
	var at := world.map_to_world(pts[k], hs[k])
	var ahead := world.map_to_world(pts[mini(k + 25, pts.size() - 1)], hs[mini(k + 25, pts.size() - 1)])
	await _look(at + (at - ahead).normalized() * 25.0 + Vector3.UP * 9.0, ahead + Vector3.UP * 2.0)
	await _shot(out_dir, "road_ahead")
	# The nearest towers on the horizon.
	var ti := plan.nearest_tower(pts[k])
	var tw := world.map_to_world(plan.towers[ti].pos, 0.0)
	var to_tower := (tw - at).normalized()
	var beside := at + to_tower.cross(Vector3.UP) * 14.0 + Vector3.UP * 3.0
	await _look(beside, beside + to_tower * 1000.0 + Vector3.UP * 150.0)
	await _shot(out_dir, "towers_horizon")
	# Up high: the road network, shelters and the ground falling away with the planet.
	await _look(at + Vector3.UP * 220.0, at + (ahead - at).normalized() * 3000.0)
	await _shot(out_dir, "drone_high")
	# A depot.
	var best := -1
	for i in plan.depots.size():
		if best < 0 or plan.depots[i].pos.distance_to(pts[k]) < plan.depots[best].pos.distance_to(pts[k]):
			best = i
	var dp: Dictionary = plan.depots[best]
	await _place_rover(dp.pos + Vector2(60.0, 0.0), dp.height, dp.pos)
	var dw := world.map_to_world(dp.pos, dp.height)
	await _look(dw + Vector3(40.0, 9.0, 30.0), dw + Vector3.UP * 4.0)
	await _shot(out_dir, "depot")
	# The yards: down a road between container stacks, and a gantry robot from the air.
	await _place_rover(pts[k], hs[k], pts[k + 2])
	await _frames(60)
	await _look(at + Vector3.UP * 6.0 + (at - ahead).normalized() * 10.0, ahead + Vector3.UP * 20.0)
	await _shot(out_dir, "yard_road")
	var robots: Array = world.get_node("Chunks").find_children("*", "YardRobot", true, false)
	if not robots.is_empty():
		var best_r: YardRobot = robots[0]
		for rb: YardRobot in robots:
			if rb.global_position.distance_to(rover.global_position) < best_r.global_position.distance_to(rover.global_position):
				best_r = rb
		var rp := best_r.global_position
		await _look(rp + Vector3(160.0, 120.0, 140.0), rp + Vector3.UP * 30.0)
		await _shot(out_dir, "yard_robot")
		await _look(rp + Vector3(40.0, 4.0, 30.0), rp + Vector3.UP * 60.0)
		await _shot(out_dir, "robot_below")
	await _look(at + Vector3.UP * 600.0 + (at - ahead).normalized() * 600.0, ahead)
	await _shot(out_dir, "yards_drone")
	# Looking up: roof beams radiating from the tower tops and joining tower to tower.
	await _look(at + Vector3.UP * 3.0, at + Vector3(0.0, 1000.0, 0.0) + to_tower * 700.0)
	await _shot(out_dir, "roof_beams")
	var others := []
	for i in plan.towers.size():
		if i != ti:
			others.append(i)
	await _look(at + Vector3.UP * 3.0, world.map_to_world(plan.towers[ti].pos.lerp(plan.towers[others[0]].pos, 0.5), 2500.0))
	await _shot(out_dir, "roof_link")
	# A freezer and an oven: the door from outside, then the cab inside.
	for kind in [RegionPlan.HallKind.FREEZER, RegionPlan.HallKind.OVEN]:
		await _hall_shots(out_dir, kind)
	# A tower's base and ramp gate, seen from its base shelter road.
	var t: Dictionary = plan.towers[plan.true_tower]
	var base: Dictionary = plan.shelters[t.base_shelter]
	await _place_rover(base.pos, base.height, t.ramp)
	var bw := world.map_to_world(base.pos, base.height)
	var rw := world.map_to_world(t.ramp, t.ramp_height)
	await _look(bw + (bw - rw).normalized() * 60.0 + Vector3.UP * 14.0, rw + Vector3.UP * 60.0)
	await _shot(out_dir, "tower_base")
	quit(0)


func _hall_shots(out_dir: String, kind: int) -> void:
	var hi := -1
	for i in plan.halls.size():
		if plan.halls[i].kind == kind and (hi < 0 or (plan.halls[i].half as Vector2).x > (plan.halls[hi].half as Vector2).x):
			hi = i
	var h: Dictionary = plan.halls[hi]
	var r: Dictionary = plan.roads[h.link]
	var from: int = r.ice_from if kind == RegionPlan.HallKind.FREEZER else r.heat_from
	var to: int = r.ice_to if kind == RegionPlan.HallKind.FREEZER else r.heat_to
	var p: PackedVector2Array = r.points
	var hs := PackedFloat32Array()
	for m in p.size():
		hs.append(r.heights[m] + r.lift[m])
	var name: String = RegionPlan.HALL_NAMES[kind]
	# Outside, a little way back from the door, in the cab.
	var k := maxi(from - 6, 1)
	await _place_rover(p[k], hs[k], p[k + 2])
	await _frames(40)
	level.get_node("Rover/CabinCamera").make_current()
	await _shot(out_dir, name + "_door")
	var at := world.map_to_world(p[k], hs[k])
	var ahead := world.map_to_world(p[from], hs[from])
	var side := (ahead - at).normalized().cross(Vector3.UP)
	await _look(at - (ahead - at).normalized() * 150.0 + side * 120.0 + Vector3.UP * 60.0, ahead + Vector3.UP * 30.0)
	await _shot(out_dir, name + "_outside")
	# Inside, in the cab, and a wide look from the floor.
	k = mini(from + 8, to - 2)
	await _place_rover(p[k], hs[k], p[k + 2])
	await _frames(40)
	level.get_node("Rover/CabinCamera").make_current()
	await _shot(out_dir, name + "_cab")
	at = world.map_to_world(p[k], hs[k])
	ahead = world.map_to_world(p[k + 6], hs[k + 6])
	side = (ahead - at).normalized().cross(Vector3.UP)
	await _look(at + side * 30.0 + Vector3.UP * 12.0, ahead + Vector3.UP * 25.0 - side * 40.0)
	await _shot(out_dir, name + "_inside")


## Move the rover (and with it the streamed world) to a map point, facing another.
func _place_rover(p: Vector2, h: float, face: Vector2) -> void:
	world.build_around(p)
	var pos := world.map_to_world(p, h + 0.8)
	var dir := world.map_to_world(face, h + 0.8) - pos
	rover.global_transform = Transform3D(Basis.looking_at(-dir, Vector3.UP), pos)
	rover.linear_velocity = Vector3.ZERO
	await _frames(40)


func _look(from: Vector3, to: Vector3) -> void:
	spare.make_current()
	spare.global_position = from
	spare.look_at(to)
	await _frames(5)


func _shot(out_dir: String, name: String) -> void:
	await _frames(25)  # let fog and streaming settle
	var img := root.get_texture().get_image()
	var path := out_dir.path_join("%s.png" % name)
	img.save_png(path)
	print("saved ", path)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
