extends SceneTree
## Stills of the raised roads, level crossings and remote fuel depots, for checking by eye.
## Needs a real renderer (not --headless):
##   godot --path game --script res://tools/capture_roads.gd -- <out_dir> [seed] [quality]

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
	var out_dir: String = args[0] if args.size() > 0 else "user://road_shots"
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
	# The shelter map: remote depots are marked from the start.
	await _shot(out_dir, "chart_remote_depots")
	level.flow.leave_shelter()
	spare = Camera3D.new()
	spare.far = 40000.0
	spare.fov = 65.0
	level.add_child(spare)

	# A raised stretch of road near the start.
	var start: Vector2 = plan.shelters[plan.start_shelter].pos
	var pick := _raised_point(start)
	var r: Dictionary = plan.roads[pick.x]
	var k: int = pick.y
	var pts: PackedVector2Array = r.points
	var dir := (pts[k + 1] - pts[k - 1]).normalized()
	var side := dir.orthogonal()
	var top: float = r.heights[k] + r.lift[k]
	await _place_rover(pts[k], top, pts[k + 2])
	level.get_node("Rover/CabinCamera").make_current()
	await _shot(out_dir, "cabin_raised_road")
	var at := world.map_to_world(pts[k], top)
	var s3 := Vector3(side.x, 0.0, side.y)
	var d3 := Vector3(dir.x, 0.0, dir.y)
	await _look(at + s3 * 16.0 - d3 * 18.0 + Vector3.UP * 0.6, at + d3 * 30.0)
	await _shot(out_dir, "embankment_side")
	await _look(at + s3 * 40.0 + d3 * 10.0 + Vector3.UP * 18.0, at - d3 * 10.0)
	await _shot(out_dir, "embankment_above")

	# The nearest level crossing.
	var signals: Array = world.get_node("Chunks").find_children("*", "RailSignal", true, false)
	var best: RailSignal = null
	for sg: RailSignal in signals:
		if best == null or sg.global_position.distance_to(rover.global_position) < best.global_position.distance_to(rover.global_position):
			best = sg
	if best:
		var sm := world.world_to_map(best.global_position)
		# Nearest road point to it.
		var bi := Vector2i(-1, -1)
		var bd := INF
		for ri in plan.roads.size():
			var rp: PackedVector2Array = plan.roads[ri].points
			if rp[0].distance_to(sm) > plan.roads[ri].length + 50.0:
				continue
			for m in range(1, rp.size() - 1):
				if rp[m].distance_to(sm) < bd:
					bd = rp[m].distance_to(sm)
					bi = Vector2i(ri, m)
		var cr: Dictionary = plan.roads[bi.x]
		var cp: PackedVector2Array = cr.points
		var m: int = bi.y
		var back := mini(m + 3, cp.size() - 1)
		var cam_map := cp[back]
		await _place_rover(cp[maxi(m - 6, 1)], cr.heights[maxi(m - 6, 1)] + cr.lift[maxi(m - 6, 1)], cp[maxi(m - 8, 0)])
		# Moving the rover rebuilt the chunk: find the signal again and show its lamps lit,
		# as when the bay's robot is near.
		for sg: RailSignal in world.get_node("Chunks").find_children("*", "RailSignal", true, false):
			if world.world_to_map(sg.global_position).distance_to(sm) < 30.0:
				sg.set_process(false)
				for l: MeshInstance3D in sg.get(&"_lamps"):
					l.visible = true
		var cam := world.map_to_world(cam_map, cr.heights[back] + cr.lift[back] + 2.6)
		await _look(cam, world.map_to_world(cp[m], cr.heights[m] + cr.lift[m] + 1.0))
		await _shot(out_dir, "crossing_road")
		var c3 := world.map_to_world(cp[m], cr.heights[m] + cr.lift[m])
		await _look(c3 + Vector3(30.0, 22.0, 26.0), c3)
		await _shot(out_dir, "crossing_above")

	# The nearest remote depot: from afar (its beacon), close up, and from the air.
	var di := -1
	for i in plan.depots.size():
		if plan.depots[i].remote and (di < 0 or plan.depots[i].pos.distance_to(start) < plan.depots[di].pos.distance_to(start)):
			di = i
	var dp: Dictionary = plan.depots[di]
	var away: Vector2 = (start - dp.pos).normalized()
	await _place_rover(dp.pos + away * 50.0, dp.height, dp.pos)
	var node: FuelDepot = null
	for n in rover.get_tree().get_nodes_in_group(&"depot"):
		if (n as FuelDepot).record == dp:
			node = n
	var dw := world.map_to_world(dp.pos, dp.height)
	var a3 := Vector3(away.x, 0.0, away.y)
	node.set(&"_clock", 0.05)
	node.set_process(false)
	node.get_node(^"Strobe").visible = true
	await _look(dw + a3 * 450.0 + Vector3.UP * 4.0, dw + Vector3.UP * 20.0)
	await _shot(out_dir, "remote_depot_far")
	await _look(dw + a3 * 45.0 + a3.cross(Vector3.UP) * 25.0 + Vector3.UP * 8.0, dw + Vector3.UP * 10.0)
	await _shot(out_dir, "remote_depot_near")
	await _look(dw + a3 * 500.0 + Vector3.UP * 380.0, dw)
	await _shot(out_dir, "remote_depot_drone")
	quit(0)


## (road, point) of a fully raised road point near a map point, away from halls.
func _raised_point(near: Vector2) -> Vector2i:
	var best := Vector2i(0, 4)
	var bd := INF
	for ri in plan.roads.size():
		var r: Dictionary = plan.roads[ri]
		var pts: PackedVector2Array = r.points
		for k in range(6, pts.size() - 6, 2):
			if r.lift[k] < plan.tuning.road_raise_m - 0.01:
				continue
			var d := pts[k].distance_to(near)
			if d > 250.0 and d < bd:
				bd = d
				best = Vector2i(ri, k)
	return best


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
	await _frames(25)
	var img := root.get_texture().get_image()
	var path := out_dir.path_join("%s.png" % name)
	img.save_png(path)
	print("saved ", path)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
