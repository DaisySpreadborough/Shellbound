extends SceneTree
## Renders the V1 cabin look-development mockup (tools/mockups/cabin_mockup.gd) inside
## the real route level: the real cabin and the HUD are hidden, the rover sits on
## the road toward the tower, and three views are saved. Needs a real renderer:
##   godot --path game --script res://tools/capture_cabin_mockup.gd -- <out_dir> [quality]

const ROUTE := "res://levels/route/route.tscn"
const CabinMockupScript := preload("res://tools/mockups/cabin_mockup.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://cabin_mockup"
	var quality: String = args[1] if args.size() > 1 else "high"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	root.get_node("VisualQuality").set_quality(quality)
	var level: Node = load(ROUTE).instantiate()
	root.add_child(level)
	var rover: Rover = level.get_node("Rover")
	var flow: GameFlow = level.get_node("GameFlow")
	var roads: RoadNetwork = level.get_node("Roads")
	level.get_node("Hud").visible = false
	await _frames(20)
	flow.leave_shelter()
	await _frames(10)
	level.get_node("Hud").visible = false
	# The real cabin (systems/cabin/) replaced the old box interior; hide it for the mockup.
	rover.get_node("Body/Cabin").visible = false
	# The stowed arm's claw pokes over the windscreen header; tucked away for the mockup.
	rover.get_node("RobotArm").visible = false
	rover.add_child(CabinMockupScript.new())
	var a := roads.stop_position(&"merge")
	var b := roads.stop_position(&"collapse_south")
	_put(rover, a.lerp(b, 0.35) + Vector3(0, 0.6, 0), b)
	await _frames(90)
	var cam: Camera3D = rover.get_node("CabinCamera")
	cam.set_process(false)
	var rest := Transform3D(Basis(Vector3.UP, PI), Vector3(0.45, 1.72, 0.35))
	await _view(out_dir, "cabin_mockup_forward", cam, rest, 0.0, 0.0)
	await _view(out_dir, "cabin_mockup_dash", cam, rest, 0.0, -20.0)
	await _view(out_dir, "cabin_mockup_glance_right", cam, rest, -55.0, -8.0)
	quit(0)


func _view(dir: String, name: String, cam: Camera3D, rest: Transform3D, yaw: float, pitch: float) -> void:
	var b := rest.basis * Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(pitch))
	cam.transform = Transform3D(b, rest.origin)
	await _frames(30)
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
