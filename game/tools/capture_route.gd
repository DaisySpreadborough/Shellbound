extends SceneTree
## Renders still frames of the Phase 2 route: the start shelter's screen, the cabin view
## leaving it, the fork, the collapse, the salvage yard with the arm menu open, and the
## drone view. Needs a real renderer (not --headless):
##   godot --path game --script res://tools/capture_route.gd -- <out_dir> [quality]

const ROUTE := "res://levels/route/route.tscn"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://route_shots"
	var quality: String = args[1] if args.size() > 1 else "medium"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	VisualQuality_set(quality)
	var level: Node = load(ROUTE).instantiate()
	root.add_child(level)
	var rover: Rover = level.get_node("Rover")
	var flow: GameFlow = level.get_node("GameFlow")
	var roads: RoadNetwork = level.get_node("Roads")
	var hud: Hud = level.get_node("Hud")
	await _frames(40)
	await _shot(out_dir, "shelter_screen")
	flow.leave_shelter()
	await _frames(60)
	await _shot(out_dir, "cabin_leaving_shelter")
	_put(rover, Vector3(30.0, 0.6, -640.0), roads.stop_position(&"fork"))
	await _frames(40)
	await _shot(out_dir, "fork_sign")
	_put(rover, Vector3(92.0, 0.6, 790.0), Vector3(60.0, 0.0, 920.0))
	await _frames(40)
	await _shot(out_dir, "collapse_ahead")
	var yard := roads.stop_position(&"yard")
	_put(rover, yard + Vector3(0.0, 0.6, -2.0), yard + Vector3(0.0, 0.0, 40.0))
	await _frames(60)
	hud.arm_panel.open()
	await _frames(20)
	await _shot(out_dir, "yard_arm_menu")
	hud.arm_panel.close()
	rover.get_node("RoverCondition").set_health(RoverCondition.Part.TIRES, 0.42)
	rover.get_node("DroneCamera").launch()
	await _frames(150)
	await _shot(out_dir, "drone_view")
	quit(0)


func VisualQuality_set(q: String) -> void:
	root.get_node("VisualQuality").set_quality(q)


func _put(rover: Rover, at: Vector3, look: Vector3) -> void:
	var dir := (look - at)
	dir.y = 0.0
	rover.global_transform = Transform3D(Basis.looking_at(-dir.normalized()), at)
	rover.linear_velocity = Vector3.ZERO
	rover.angular_velocity = Vector3.ZERO
	rover.get_node("RoverCondition").settle()


func _shot(dir: String, name: String) -> void:
	await _frames(20)
	var path := dir.path_join(name + ".png")
	root.get_texture().get_image().save_png(path)
	print("saved ", path)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
