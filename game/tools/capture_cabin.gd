extends SceneTree
## Renders the rover cabin (systems/cabin/rover_cabin.gd) in the route level and saves
## views: straight ahead, the dash, a glance right, a look back at the hatch, the wheel
## turned with the wipers mid-sweep, and the outside from the drone. Needs a real renderer:
##   godot --path game --script res://tools/capture_cabin.gd -- <out_dir> [quality] [views]
## views is a comma list (forward,dash,right,back,wheel,drone,side,rear,arm); all by default.
## rear opens the airlock door; arm has the arm reach for a point beside the rover.

const ROUTE := "res://levels/route/route.tscn"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://cabin"
	var quality: String = args[1] if args.size() > 1 else "high"
	var views := (args[2] if args.size() > 2 else "forward,dash,right,back,wheel,drone,side,rear,arm").split(",")
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	root.get_node("VisualQuality").set_quality(quality)
	var level: Node = load(ROUTE).instantiate()
	root.add_child(level)
	var rover: Rover = level.get_node("Rover")
	var flow: GameFlow = level.get_node("GameFlow")
	var roads: RoadNetwork = level.get_node("Roads")
	await _frames(20)
	flow.leave_shelter()
	await _frames(10)
	level.get_node("Hud").get_node("Prompt").visible = false
	var a := roads.stop_position(&"merge")
	var b := roads.stop_position(&"collapse_south")
	_put(rover, a.lerp(b, 0.35) + Vector3(0, 0.6, 0), b)
	await _frames(90)
	var cabin: RoverCabin = rover.get_node("Body/Cabin")
	var cam: Camera3D = rover.get_node("CabinCamera")
	cam.set_process(false)
	var rest := Transform3D(Basis(Vector3.UP, PI), Vector3(0.45, 1.72, 0.35))
	if "forward" in views:
		await _view(out_dir, "cabin_forward", cam, rest, 0.0, 0.0)
	if "dash" in views:
		await _view(out_dir, "cabin_dash", cam, rest, 0.0, -20.0)
	if "right" in views:
		await _view(out_dir, "cabin_glance_right", cam, rest, -55.0, -8.0)
	if "back" in views:
		await _view(out_dir, "cabin_look_back", cam, rest, 155.0, -8.0)
	if "wheel" in views:
		# Steering held left, wipers caught mid-sweep.
		rover.input_override = func() -> Dictionary:
			return {accelerate = 0.0, reverse = 0.0, steer = 0.6, handbrake = true, direct_steer = true}
		cabin.set_wipers(true)
		await _frames(40)
		cabin.set("_wiper_t", 0.3)  # catch the blades up on the glass
		await _frames(1)
		cabin.set_process(false)
		await _view(out_dir, "cabin_wheel_wipers", cam, rest, 0.0, -10.0)
		cabin.set_process(true)
		cabin.set_wipers(false)
		rover.input_override = Callable()
	var drone: Camera3D = rover.get_node("DroneCamera")
	drone.set_process(false)
	if "drone" in views:
		await _outside(out_dir, "body_front", drone, rover, Vector3(3.2, 3.4, 4.8), Vector3(0, 1.2, 0.3))
	if "side" in views:
		await _outside(out_dir, "body_side", drone, rover, Vector3(-6.0, 1.6, 0.6), Vector3(0, 1.1, 0.0))
	if "rear" in views:
		var body: RoverBody = rover.get_node("Body/Exterior")
		body.set_airlock_open(true)
		await _frames(120)
		await _outside(out_dir, "body_rear_airlock", drone, rover, Vector3(2.6, 2.6, -6.0), Vector3(0, 1.3, -1.6))
		body.set_airlock_open(false)
	if "arm" in views:
		var arm: RobotArm = rover.get_node("RobotArm")
		arm.start({label = "Capture", enabled = true, seconds = 30.0, target = rover.to_global(Vector3(-2.3, 0.3, -1.2)), run = func() -> String: return ""})
		await _frames(150)
		await _outside(out_dir, "body_arm_working", drone, rover, Vector3(-4.5, 3.6, 3.5), Vector3(-0.8, 1.6, -0.6))
	cam.current = true
	quit(0)


func _view(dir: String, name: String, cam: Camera3D, rest: Transform3D, yaw: float, pitch: float) -> void:
	var b := rest.basis * Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(pitch))
	cam.transform = Transform3D(b, rest.origin)
	await _frames(30)
	_save(dir, name)


func _outside(dir: String, name: String, drone: Camera3D, rover: Rover, from: Vector3, at: Vector3) -> void:
	drone.current = true
	drone.global_position = rover.to_global(from)
	drone.look_at(rover.to_global(at), Vector3.UP)
	await _frames(30)
	_save(dir, name)


func _save(dir: String, name: String) -> void:
	var path := dir.path_join(name + ".png")
	root.get_texture().get_image().save_png(path)
	print("saved ", path)


func _put(rover: Rover, at: Vector3, look: Vector3) -> void:
	var d := look - at
	d.y = 0.0
	rover.global_transform = Transform3D(Basis.looking_at(-d.normalized()), at)
	rover.linear_velocity = Vector3.ZERO
	rover.angular_velocity = Vector3.ZERO
	rover.get_node("RoverCondition").settle()


func _frames(n: int) -> void:
	for i in n:
		await process_frame
