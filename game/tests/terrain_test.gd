extends SceneTree
## Headless climb checks on the terrain area: the rocky hill road and the grade ramps.
## Run: godot --headless --path game --script res://tests/terrain_test.gd

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failed = true


## Upright is only checked while the rover is short of watch_until_z (a ramp's far edge).
func _drive(spawn: Transform3D, seconds: float, steer_fn := Callable(), watch_until_z := INF) -> Dictionary:
	var track: Node = load("res://levels/test_track/test_track.tscn").instantiate()
	root.add_child(track)
	var rover: Rover = track.get_node("Rover")
	rover.global_transform = spawn
	rover.linear_velocity = Vector3.ZERO
	rover.angular_velocity = Vector3.ZERO
	for i in 60:
		await physics_frame
	var start := rover.global_position
	var max_y := start.y
	var min_up := 1.0
	var frames := int(seconds * 120)
	for i in frames:
		var steer := 0.0
		if steer_fn.is_valid():
			steer = steer_fn.call(rover)
		rover.input_override = func(): return {accelerate = 1.0, reverse = 0.0, steer = steer, handbrake = false}
		await physics_frame
		max_y = maxf(max_y, rover.global_position.y)
		if rover.global_position.z < watch_until_z:
			min_up = minf(min_up, rover.global_basis.y.y)
	var result := {climb = max_y - start.y, min_up = min_up, end = rover.global_position, start = start}
	track.queue_free()
	await process_frame
	return result


func _run() -> void:
	var probe: Node = load("res://levels/test_track/test_track.tscn").instantiate()
	var hill_spawn: Transform3D = probe.get_node("SpawnHill").transform
	var terrain_spawn: Transform3D = probe.get_node("SpawnTerrain").transform
	probe.free()

	# Rocky hill road: heads +X toward the summit 22 m up.
	var hill := await _drive(hill_spawn, 30.0)
	print("hill road: climbed %.1f m, min up.y %.2f, ended at %s" % [hill.climb, hill.min_up, hill.end])
	_check(hill.climb > 15.0, "rover climbs most of the rocky hill road")
	_check(hill.min_up > 0.3, "rover stays upright on the hill")

	var rises := {}
	for i in 3:
		var grade: int = [15, 22, 30][i]
		var spawn := Transform3D(Basis.IDENTITY, Vector3(170.0 + 14.0 * i, 0.6, -82.0))
		# The platform at the top ends in a 4 m drop; driving off it is a crash, not a climb.
		var platform_end := -100.0 + 30.0 + 4.0 / tan(deg_to_rad(grade)) + 12.0
		var r := await _drive(spawn, 12.0, Callable(), platform_end - 1.0)
		rises[grade] = r.climb
		print("%d° ramp: climbed %.1f m, min up.y %.2f" % [grade, r.climb, r.min_up])
		_check(r.min_up > 0.3, "rover stays upright on the %d° ramp" % grade)
	_check(rises[15] > 3.5 and rises[22] > 3.5, "rover tops the 15° and 22° ramps")

	var t := await _drive(terrain_spawn, 3.0)
	_check(t.min_up > 0.5, "terrain spawn is a sane place to start")

	print("TERRAIN TEST " + ("FAILED" if _failed else "PASSED"))
	quit(1 if _failed else 0)
