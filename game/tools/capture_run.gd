extends SceneTree
## Renders the run loop's scenes on the small test map: the flare going up seen from the
## cabin, the roof crane coming down and carrying the rover off, the shelter tablet's run
## card, the cabin going cold, and the drone's last look with the nearest depot marked.
## Needs a real renderer (not --headless):
##   godot --path game --script res://tools/capture_run.gd -- <out_dir> [quality] [seed]

const REGION := "res://levels/region/region.tscn"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://run_shots"
	var quality: String = args[1] if args.size() > 1 else "medium"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	root.get_node("VisualQuality").set_quality(quality)
	var script = load("res://levels/region/region.gd")
	script.next_seed = args[2] if args.size() > 2 else "KT4-MZ8"
	script.next_test_scale = true
	var level: Node = load(REGION).instantiate()
	var run: RunLoop = level.get_node("RunLoop")
	run.tuning = run.tuning.duplicate()
	run.tuning.succumb_s = 20.0
	root.add_child(level)
	var rover: Rover = level.get_node("Rover")
	var flow: GameFlow = level.flow
	var world: RegionWorld = level.world
	var screen: ShelterScreen = level.get_node("ShelterScreen")
	var kit := RunKit.of(rover)
	await _frames(70)
	kit.add_salvage(6)
	screen.call(&"_refresh")
	await _frames(8)
	await _shot(out_dir, "tablet_run_card")

	flow.leave_shelter()
	var home := world.shelter_node(level.plan.start_shelter)
	rover.global_transform = home.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 1.0, 90.0))
	rover.input_override = func(): return {accelerate = 0.0, reverse = 0.0, steer = 0.0, handbrake = true}
	await _frames(90)
	var cab := rover.get_node("CabinCamera") as Camera3D
	run.fire_flare()
	cab.rotation_degrees.x = 28.0
	await _frames(150)
	await _shot(out_dir, "flare_from_cabin")
	cab.rotation_degrees.x = 0.0
	# Crane coming down, then in the claws, then lifting.
	while run.rescue and run.rescue.step != CraneRescue.Step.DESCEND:
		await physics_frame
	await _seconds(run.tuning.crane_descend_s * 0.55)
	await _shot(out_dir, "crane_descending")
	while run.rescue and run.rescue.step != CraneRescue.Step.LIFT:
		await physics_frame
	await _shot(out_dir, "crane_grab")
	await _seconds(run.tuning.crane_lift_s * 0.55)
	await _shot(out_dir, "crane_lift")
	while flow.state != GameFlow.State.SHELTER:
		await physics_frame
	await _frames(70)
	await _shot(out_dir, "set_down_tablet")

	# Out again, run dry with no flare: the cold, then the drone.
	flow.leave_shelter()
	rover.global_transform = home.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 1.0, 90.0))
	(rover.get_node("FuelTank") as FuelTank).set_level(0.0)
	await _seconds(run.tuning.stranded_after_s + 1.0)
	await _seconds(run.tuning.succumb_s * 0.32)
	await _shot(out_dir, "cold_cabin")
	while run.drone_camera == null:
		await physics_frame
	await _seconds(run.tuning.succumb_s * 0.45)
	await _shot(out_dir, "last_drone")
	while flow.state != GameFlow.State.LOST:
		await physics_frame
	await _frames(20)
	await _shot(out_dir, "lost_to_the_cold")
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _seconds(s: float) -> void:
	for i in int(s * Engine.physics_ticks_per_second):
		await physics_frame


func _shot(dir: String, name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(dir.path_join(name + ".png"))
	print("saved ", name)
