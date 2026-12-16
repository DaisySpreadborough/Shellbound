extends SceneTree
## Renders the shelter terminal: the tablet as you walk up to it at the start of the route,
## with the mouse over a button, and in standby seen from across the shelter after you
## leave. Needs a real renderer (not --headless):
##   godot --path game --script res://tools/capture_tablet.gd -- <out_dir> [quality] [region]

const ROUTE := "res://levels/route/route.tscn"
const REGION := "res://levels/region/region.tscn"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://tablet_shots"
	var quality: String = args[1] if args.size() > 1 else "medium"
	var region := args.size() > 2 and args[2] == "region"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	root.get_node("VisualQuality").set_quality(quality)
	var level: Node = load(REGION if region else ROUTE).instantiate()
	root.add_child(level)
	var flow: GameFlow = level.get_node("GameFlow")
	var screen: ShelterScreen = level.get_node("ShelterScreen")
	await _frames(70)
	var prefix := "region_" if region else ""
	await _shot(out_dir, prefix + "tablet")
	# Hover the mouse over the repair button.
	var b: Button = screen._eat
	var target := b.get_global_rect().get_center() / Vector2(ShelterScreen.UI_SIZE)
	var pos := _screen_to_window(screen.tablet, target)
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	motion.global_position = pos
	root.push_input(motion)
	await _frames(6)
	await _shot(out_dir, prefix + "tablet_hover")
	if region:
		quit(0)
		return
	var shelter := screen.shelter
	flow.leave_shelter()
	var rover: Rover = level.get_node("Rover")
	rover.global_position += rover.global_basis.z * 40.0
	var cam := Camera3D.new()
	shelter.add_child(cam)
	cam.position = Vector3(1.5, 2.0, -2.5)
	cam.look_at(shelter.get_node("Tablet").global_position + Vector3(0.0, -0.2, 0.0))
	cam.fov = 60.0
	cam.make_current()
	await _frames(30)
	await _shot(out_dir, "tablet_standby")
	quit(0)


func _screen_to_window(tablet: ShelterTablet, uv: Vector2) -> Vector2:
	var local := Vector3((uv.x - 0.5) * tablet.screen_size.x, (0.5 - uv.y) * tablet.screen_size.y, 0.0)
	return tablet.camera.unproject_position(tablet.screen.global_transform * local)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(dir: String, name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(dir.path_join(name + ".png"))
	print("saved ", name)
