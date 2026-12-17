extends SceneTree
## Renders the V drone's view on the route level, for checking its angle and the
## camcorder feed. Needs a real renderer (not --headless):
##   godot --path game --script res://tools/capture_drone.gd -- <out_dir> [old]
## Pass "old" for the original steep view (22 m up, 20 m back, aimed at the rover, no
## camcorder feed) for a before/after.

const LEVEL := "res://levels/route/route.tscn"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://drone_shots"
	var old := args.size() > 1 and args[1] == "old"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1280, 720)
	var level: Node = load(LEVEL).instantiate()
	root.add_child(level)
	var rover: Rover = level.get_node("Rover")
	var drone: DroneCamera = rover.get_node("DroneCamera")
	drone.tuning = drone.tuning.duplicate()
	drone.tuning.flight_seconds = 600.0
	if old:
		drone.tuning.height_m = 22.0
		drone.tuning.distance_m = 20.0
		drone.tuning.aim_above_m = 0.0
		drone.tuning.sway_deg = 0.0
		drone.feed.free()
		drone.feed = null
	await _frames(20)
	if level.get("flow") and level.flow.has_method(&"leave_shelter"):
		level.flow.leave_shelter()
		await _frames(10)
	# Out on the road past the first stretch, as the phase 2 test does.
	rover.global_transform = Transform3D(Basis.IDENTITY, Vector3(150.0, 0.6, -1300.0))
	rover.linear_velocity = Vector3.ZERO
	await _frames(20)
	rover.get_node("FuelTank").litres = 40.0
	drone.launch()
	await _frames(50)
	await _shot(out_dir, "drone_behind")
	drone._orbit = 100.0
	await _frames(45)
	await _shot(out_dir, "drone_side")
	quit()


func _shot(out_dir: String, name: String) -> void:
	await _frames(5)
	var img := root.get_texture().get_image()
	var path := out_dir.path_join("%s.png" % name)
	img.save_png(path)
	print("saved ", path)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
