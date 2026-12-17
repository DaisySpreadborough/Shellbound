extends SceneTree
## Stills for the atmosphere and lighting pass: the cab on a road out of the start
## shelter, the road and the towers in the haze, the roof lamps' light shafts, a yard
## road between container stacks, and the cab inside a freezer and an oven.
## Needs a real renderer (not --headless):
##   godot --path game --script res://tools/capture_atmosphere.gd -- <out_dir> [seed] [quality] [only]
## `only` is a comma list of shots (cabin_road, road_ahead, towers, roof, yard, freezer, oven).

const REGION := "res://levels/region/region.tscn"

var level: Node
var world: RegionWorld
var plan: RegionPlan
var rover: Rover
var spare: Camera3D
var only: PackedStringArray


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://atmosphere_shots"
	var seed_text: String = args[1] if args.size() > 1 else "KT4-MZ8"
	var quality: String = args[2] if args.size() > 2 else "high"
	only = args[3].split(",") if args.size() > 3 else PackedStringArray()
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1280, 720)
	var script = load("res://levels/region/region.gd")
	script.next_seed = seed_text
	level = load(REGION).instantiate()
	root.add_child(level)
	root.get_node("VisualQuality").call(&"set_quality", quality)
	world = level.world
	plan = level.plan
	rover = level.get_node("Rover")
	await _frames(5)
	level.flow.leave_shelter()
	spare = Camera3D.new()
	spare.far = 40000.0
	spare.fov = 70.0
	level.add_child(spare)

	var si := plan.start_shelter
	var road: Dictionary = plan.roads[plan.shelters[si].links[0]]
	var pts: PackedVector2Array = road.points
	var hs := PackedFloat32Array()
	for m in pts.size():
		hs.append(road.heights[m] + road.lift[m])
	if road.a != si:
		pts.reverse()
		hs.reverse()
	var k := mini(14, pts.size() - 3)
	await _place_rover(pts[k], hs[k], pts[k + 2])
	var at := world.map_to_world(pts[k], hs[k])
	var ahead := world.map_to_world(pts[mini(k + 25, pts.size() - 1)], hs[mini(k + 25, pts.size() - 1)])
	var ti := plan.nearest_tower(pts[k])
	var tw := world.map_to_world(plan.towers[ti].pos, 0.0)
	var to_tower := (tw - at).normalized()
	if _want("cabin_road"):
		level.get_node("Rover/CabinCamera").make_current()
		await _shot(out_dir, "cabin_road")
	if _want("road_ahead"):
		await _look(at + (at - ahead).normalized() * 25.0 + Vector3.UP * 9.0, ahead + Vector3.UP * 2.0)
		await _shot(out_dir, "road_ahead")
	if _want("towers"):
		var beside := at + to_tower.cross(Vector3.UP) * 14.0 + Vector3.UP * 3.0
		await _look(beside, beside + to_tower * 1000.0 + Vector3.UP * 150.0)
		await _shot(out_dir, "towers_horizon")
	if _want("roof"):
		var eye := at + Vector3.UP * 3.0
		await _look(eye, eye + (ahead - at).normalized() * 1000.0 + Vector3.UP * 420.0)
		await _shot(out_dir, "roof_shafts")
	if _want("yard"):
		await _look(at + Vector3.UP * 6.0 + (at - ahead).normalized() * 10.0, ahead + Vector3.UP * 20.0)
		await _shot(out_dir, "yard_road")
	for kind in [RegionPlan.HallKind.FREEZER, RegionPlan.HallKind.OVEN]:
		if _want(RegionPlan.HALL_NAMES[kind]):
			await _hall_shots(out_dir, kind)
	quit(0)


func _want(part: String) -> bool:
	return only.is_empty() or only.has(part)


func _hall_shots(out_dir: String, kind: int) -> void:
	var hi := -1
	for i in plan.halls.size():
		if plan.halls[i].kind == kind and (hi < 0 or (plan.halls[i].half as Vector2).x > (plan.halls[hi].half as Vector2).x):
			hi = i
	if hi < 0:
		return
	var h: Dictionary = plan.halls[hi]
	var r: Dictionary = plan.roads[h.link]
	var from: int = r.ice_from if kind == RegionPlan.HallKind.FREEZER else r.heat_from
	var to: int = r.ice_to if kind == RegionPlan.HallKind.FREEZER else r.heat_to
	var p: PackedVector2Array = r.points
	var hs := PackedFloat32Array()
	for m in p.size():
		hs.append(r.heights[m] + r.lift[m])
	var name: String = RegionPlan.HALL_NAMES[kind]
	var k := mini(from + 8, to - 2)
	await _place_rover(p[k], hs[k], p[k + 2])
	await _frames(30)
	level.get_node("Rover/CabinCamera").make_current()
	await _shot(out_dir, name + "_cab")
	var at := world.map_to_world(p[k], hs[k])
	var ahead := world.map_to_world(p[k + 6], hs[k + 6])
	var side := (ahead - at).normalized().cross(Vector3.UP)
	await _look(at + side * 30.0 + Vector3.UP * 12.0, ahead + Vector3.UP * 25.0 - side * 40.0)
	await _shot(out_dir, name + "_inside")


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
	await _frames(25)  # let fog, particles and streaming settle
	var img := root.get_texture().get_image()
	var path := out_dir.path_join("%s.png" % name)
	img.save_png(path)
	print("saved ", path)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
