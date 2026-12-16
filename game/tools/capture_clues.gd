extends SceneTree
## Stills of the tower clues (TowerClues), for checking by eye: the chart with the tower
## marks, the crates outside the start shelter, the roof lamps from the start, a convoy,
## a worn road with its cable trays, the true tower's gate and a false one's.
## Needs a real renderer (not --headless):
##   godot --path game --script res://tools/capture_clues.gd -- <out_dir> [seed] [quality] [only]
## `only` is a comma list of parts to take (chart, crates, roof, convoy, cables, gates).
## Also writes marks.png, every tower mark side by side.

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
	var out_dir: String = args[0] if args.size() > 0 else "user://clue_shots"
	var seed_text: String = args[1] if args.size() > 1 else "KT4-MZ8"
	var quality: String = args[2] if args.size() > 2 else "medium"
	only = args[3].split(",") if args.size() > 3 else PackedStringArray()
	DirAccess.make_dir_recursive_absolute(out_dir)
	_save_marks(out_dir)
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
	print("true tower: ", plan.towers[plan.true_tower].name)
	level.chart.reveal_true_tower = false
	if _want("chart"):
		await _shot(out_dir, "chart")
	level.flow.leave_shelter()
	spare = Camera3D.new()
	spare.far = 40000.0
	spare.fov = 65.0
	level.add_child(spare)

	# The crates outside the start shelter.
	var si := plan.start_shelter
	var sp: Vector2 = plan.shelters[si].pos
	var sh := world.shelter_node(si)
	var stack := sh.get_node("Manifest") as Node3D
	var sw := stack.global_position
	var front := stack.global_basis.z
	if _want("crates"):
		await _look(sw + front * 16.0 + stack.global_basis.x * 4.0 + Vector3.UP * 3.0, sw + Vector3.UP * 2.0)
		await _shot(out_dir, "start_crates")
		await _look(sh.global_position + sh.global_basis.z * 60.0 + sh.global_basis.x * 20.0 + Vector3.UP * 6.0, sh.global_position + Vector3.UP * 3.0)
		await _shot(out_dir, "start_shelter")

	# The roof from the start: look up toward the true tower, and away from it.
	var tw: Dictionary = plan.towers[plan.true_tower]
	var to_true: Vector2 = (tw.pos - sp).normalized()
	# From the forecourt, clear of the shelter's roof.
	var eye := sh.global_position + sh.global_basis.z * 45.0 + Vector3.UP * 3.0
	var t3 := Vector3(to_true.x, 0.0, to_true.y)
	if _want("roof"):
		await _look(eye, eye + t3 * 1000.0 + Vector3.UP * 900.0)
		await _shot(out_dir, "roof_toward_true")
		await _look(eye, eye - t3 * 1000.0 + Vector3.UP * 900.0)
		await _shot(out_dir, "roof_away")

	# The convoy nearest the start, from behind and from above.
	var ci := 0
	for i in plan.convoys.size():
		if plan.convoys[i].pos.distance_to(sp) < plan.convoys[ci].pos.distance_to(sp):
			ci = i
	var cv: Dictionary = plan.convoys[ci]
	var cdir: Vector2 = cv.dir
	if _want("convoy"):
		await _convoy_shots(out_dir, cv, cdir)
	if _want("cables"):
		await _cable_shots(out_dir, sp)
	if _want("gates"):
		await _gate_shots(out_dir)
	quit(0)


func _want(part: String) -> bool:
	return only.is_empty() or only.has(part)


func _convoy_shots(out_dir: String, cv: Dictionary, cdir: Vector2) -> void:
	await _place_rover(cv.pos - cdir * 120.0 + cdir.orthogonal() * 30.0, cv.height, cv.pos)
	var cw := world.map_to_world(cv.pos, cv.height)
	var c3 := Vector3(cdir.x, 0.0, cdir.y)
	await _look(cw - c3 * 30.0 + Vector3(c3.z, 0.0, -c3.x) * 14.0 + Vector3.UP * 4.0, cw + c3 * 30.0)
	await _shot(out_dir, "convoy")
	await _look(cw - c3 * 40.0 + Vector3.UP * 60.0, cw + c3 * 40.0)
	await _shot(out_dir, "convoy_above")


## A worn road with cable trays, near the true tower.
func _cable_shots(out_dir: String, sp: Vector2) -> void:
	var best := Vector2i(-1, -1)
	var bd := INF
	for ri in plan.roads.size():
		var r: Dictionary = plan.roads[ri]
		if not r.cable or r.b < 0:
			continue
		var pts: PackedVector2Array = r.points
		for k in range(10, pts.size() - 10, 3):
			if r.lift[k] < plan.tuning.road_raise_m - 0.01 or plan.hall_at(pts[k], 200.0) >= 0:
				continue
			var d: float = pts[k].distance_to(sp)
			if d < bd:
				bd = d
				best = Vector2i(ri, k)
	if best.x >= 0:
		var r: Dictionary = plan.roads[best.x]
		var pts: PackedVector2Array = r.points
		var k := best.y
		var top: float = r.heights[k] + r.lift[k]
		await _place_rover(pts[k], top, pts[k + 3])
		level.get_node("Rover/CabinCamera").make_current()
		await _shot(out_dir, "cabin_worn_road")
		var at := world.map_to_world(pts[k + 2], top)
		var dir := (pts[k + 3] - pts[k + 1]).normalized()
		var d3 := Vector3(dir.x, 0.0, dir.y)
		var s3 := Vector3(dir.orthogonal().x, 0.0, dir.orthogonal().y)
		await _look(at + s3 * 9.0 - d3 * 6.0 + Vector3.UP * 3.5, at + d3 * 40.0)
		await _shot(out_dir, "cables")


## The gates: the true one, then each false one.
func _gate_shots(out_dir: String) -> void:
	for ti in plan.towers.size():
		var t: Dictionary = plan.towers[ti]
		var base: Dictionary = plan.shelters[t.base_shelter]
		var out: Vector2 = (base.pos - t.ramp).normalized()
		await _place_rover(t.ramp + out * 90.0, t.ramp_height, t.ramp)
		await _frames(30)
		var g := world.map_to_world(t.ramp, t.ramp_height)
		var o3 := Vector3(out.x, 0.0, out.y)
		await _look(g + o3 * 55.0 + Vector3(o3.z, 0.0, -o3.x) * 12.0 + Vector3.UP * 6.0, g + Vector3.UP * 12.0)
		await _shot(out_dir, "gate_%s_%s" % [t.name.right(1).to_lower(), t.ramp_state])
		if t.is_true:
			await _look(g + o3 * 200.0 + Vector3.UP * 4.0, g + o3 * 200.0 + Vector3.UP * 900.0 - o3 * 500.0)
			await _shot(out_dir, "roof_at_true")


func _save_marks(out_dir: String) -> void:
	var sheet := Image.create(TowerMarks.COUNT * 140 + 20, 160, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.09, 0.07, 0.12))
	for m in TowerMarks.COUNT:
		var img := TowerMarks.texture(m).get_image()
		img.clear_mipmaps()
		img.convert(Image.FORMAT_RGBA8)
		for y in img.get_height():
			for x in img.get_width():
				var a := img.get_pixel(x, y).a
				if a > 0.0:
					sheet.set_pixel(20 + m * 140 + x, 16 + y, Color(0.09, 0.07, 0.12).lerp(Color("f4a259"), a))
	sheet.save_png(out_dir.path_join("marks.png"))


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
	await _frames(20)
	var img := root.get_texture().get_image()
	var path := out_dir.path_join("%s.png" % name)
	img.save_png(path)
	print("saved ", path)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
