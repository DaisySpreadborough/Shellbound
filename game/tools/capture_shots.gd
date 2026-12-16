extends SceneTree
## Renders still frames of the test track from a few fixed views, for comparing
## visual passes. Needs a real renderer (not --headless):
##   godot --path game --script res://tools/capture_shots.gd -- <out_dir> [quality]
## quality is low, medium or high (default high).

const TRACK := "res://levels/test_track/test_track.tscn"

## name, camera position, look-at target. The first is the driver's seat at spawn.
const VIEWS := [
	["cabin_spawn", null, null],
	["road_ahead", Vector3(-3.0, 2.2, 40.0), Vector3(0.0, 2.0, 400.0)],
	["tower_view", Vector3(6.0, 3.0, 200.0), Vector3(0.0, 40.0, 1600.0)],
	["looking_back", Vector3(4.0, 2.5, 120.0), Vector3(-200.0, 20.0, -300.0)],
	["terrain", Vector3(170.0, 6.0, -60.0), Vector3(230.0, 2.0, -160.0)],
	["look_up", Vector3(12.0, 2.0, -15.0), Vector3(-1500.0, 3800.0, 4300.0)],
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://shots"
	var quality: String = args[1] if args.size() > 1 else "high"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	var track: Node = load(TRACK).instantiate()
	root.add_child(track)
	if track.has_method(&"apply_quality"):
		track.apply_quality(quality)
	await _frames(30)
	var spare := Camera3D.new()
	spare.far = 40000.0
	spare.fov = 75.0
	track.add_child(spare)
	for v in VIEWS:
		if v[1] == null:
			track.get_node("Rover/CabinCamera").make_current()
		else:
			spare.make_current()
			spare.global_position = v[1]
			spare.look_at(v[2])
		await _frames(25)  # let fog and GI settle
		var img := root.get_texture().get_image()
		var path: String = out_dir.path_join("%s.png" % v[0])
		img.save_png(path)
		print("saved ", path)
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
