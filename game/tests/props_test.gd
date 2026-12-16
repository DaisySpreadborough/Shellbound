extends SceneTree
## Headless checks for the world's detailed props: the Blender models load with the
## game's materials (systems/region/prop_library.gd), yards draw containers, tanks and
## sheds with them and fill the ContainerDetail pool near the camera, the shelter's
## garage door opens for a rover and shuts behind it, and the tower is modelled to the
## roof with near and far models.
##   godot --headless --path game --script res://tests/props_test.gd

const ROVER := "res://systems/vehicle/rover.tscn"
const MODELS := ["Container", "ContainerFar", "Tank", "TankFar", "ShedRoof", "Dock", "Vent", "Downpipe",
	"CraneRail", "RailBed", "RobotFrame", "RobotTrolley", "RobotSpreader", "RobotRope", "HallRib",
	"HallTruss", "FrozenStock", "OvenTray", "Shelter", "DoorPanel", "DoorPanelGlazed"]

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# Every model is there and every surface wears a world material.
	var missing: Array[String] = []
	var undressed: Array[String] = []
	for m: String in MODELS:
		var mesh := PropLibrary.mesh(m)
		if mesh == null or mesh.get_surface_count() == 0 or mesh is BoxMesh:
			missing.append(m)
			continue
		for i in mesh.get_surface_count():
			var mat := mesh.surface_get_material(i) as ShaderMaterial
			if mat == null or not PropLibrary.LOOKS.has(String(mat.resource_name)):
				undressed.append("%s/%d" % [m, i])
	_check(missing.is_empty(), "all %d prop models load from props.glb %s" % [MODELS.size(), missing])
	_check(undressed.is_empty(), "every surface wears a PropLibrary look %s" % [undressed])
	var c := PropLibrary.mesh("Container").get_aabb()
	_check(c.size.is_equal_approx(ContainerYard.MODEL) or c.size.distance_to(ContainerYard.MODEL) < 0.6,
		"the container model is 5x a 40 ft box (%s)" % c.size)
	var far := PropLibrary.mesh("ContainerFar").get_aabb()
	_check(c.encloses(far.grow(-0.01)), "the light container sits inside the detailed one, so detail can cover it")
	_check(PropLibrary.mesh("Shelter", {bend = false}) != PropLibrary.mesh("Shelter"), "shelters get unbent copies")
	var unbent := PropLibrary.mesh("Shelter", {bend = false}).surface_get_material(0) as ShaderMaterial
	_check(unbent.get_shader_parameter(&"bend") == false, "...that don't bend with the planet twice")

	# A shed's parts.
	var shed := ContainerYard.shed_parts(Vector3.ZERO, Vector3(220.0, 32.0, 80.0), true, 0.4)
	for part in ["shed_wall", "shed_roof", "dock", "vent", "downpipe", "plinth"]:
		_check(shed.has(part) and not (shed[part] as PackedFloat32Array).is_empty(), "a shed has its %s" % part)
	_check((shed.dock as PackedFloat32Array).size() / 16 >= 10, "...docks down both long sides (%d)" % ((shed.dock as PackedFloat32Array).size() / 16))

	# The detail pool: only boxes near the camera get the detailed model.
	var world := Node3D.new()
	root.add_child(world)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.make_current()
	var chunk := Node3D.new()
	world.add_child(chunk)
	var boxes := PackedFloat32Array()
	for i in 40:
		var xf := Transform3D(Basis.IDENTITY, Vector3(i * 25.0, 6.0, 0.0))
		boxes.append_array([1, 0, 0, xf.origin.x, 0, 1, 0, xf.origin.y, 0, 0, 1, xf.origin.z, 0.5, 0.5, 0.5, 0.5])
	var pool := ContainerDetail.new()
	world.add_child(pool)
	pool.add_chunk(chunk, boxes)
	await _frames(3)
	var n := pool.multimesh.instance_count
	_check(n > 0 and n < 15, "the detail pool holds only boxes within %.0f m (%d of 40)" % [pool.radius_m, n])
	cam.position = Vector3(900.0, 0.0, 0.0)
	await _frames(3)
	var drawn := pool.drawn()
	_check(drawn.size() > 0 and drawn[3] > 600.0, "...and follows the camera")
	pool.remove_chunk(chunk)
	await _frames(1)
	pool.invalidate()
	await _frames(2)
	_check(pool.multimesh.instance_count == 0, "...and lets go of a chunk that streams out")
	world.queue_free()

	# The shelter's garage door.
	var level := Node3D.new()
	root.add_child(level)
	var shelter := Shelter.new()
	level.add_child(shelter)
	var rover: Rover = load(ROVER).instantiate()
	rover.position = Vector3(0.0, 0.6, 400.0)
	rover.freeze = true  # no ground here
	level.add_child(rover)
	await _frames(10)
	_check(shelter.door_open_amount() < 0.01, "the shelter's door is shut with no rover near")
	var door_col := shelter.get_node("DoorBody").get_child(0) as CollisionShape3D
	_check(not door_col.disabled, "...and solid")
	var panels := shelter.get_node("Door").get_children()
	_check(panels.size() >= 8, "a sectional door of %d panels" % panels.size())
	var low := (panels[0] as Node3D).position
	rover.global_position = shelter.to_global(Vector3(0.0, 0.6, 30.0))
	await _until(func() -> bool: return shelter.door_open_amount() >= 1.0, 6.0)
	_check(shelter.door_open_amount() > 0.99, "it opens as the rover comes near (%.2f)" % shelter.door_open_amount())
	_check(door_col.disabled, "...and lets it through")
	var up := (panels[0] as Node3D).position
	_check(up.y > shelter.door_height_m and up.z < low.z - 1.0, "the panels roll up onto the ceiling (%s)" % up)
	rover.global_position = shelter.to_global(Vector3(0.0, 0.6, 300.0))
	await _until(func() -> bool: return shelter.door_open_amount() <= 0.0, 6.0)
	_check(shelter.door_open_amount() < 0.01 and not door_col.disabled, "it shuts again when the rover has gone")
	var mount := shelter.tablet_mount()
	_check(mount.origin.x < -shelter.inner_size.x * 0.5 + 0.3 and mount.basis.z.x > 0.9, "the tablet mount is on the left wall, facing in")
	level.queue_free()

	# The tower: modelled to the roof, hazed as the sky is, near and far models swap.
	var tower := TowerModel.build(220.0, 1500.0)
	var body := tower.get_node("Body") as MeshInstance3D
	var top := body.mesh.get_aabb().end.y * body.scale.y
	_check(top > 5900.0, "the tower is modelled up to the roof (%.0f m)" % top)
	var tmat := body.mesh.surface_get_material(0) as ShaderMaterial
	_check(tmat != null and tmat.shader.resource_path.ends_with("tower.gdshader"), "...hazed the way the sky is")
	_check(body.visibility_range_end == TowerModel.SWAP_M, "...in detail only near it")
	var far_t := TowerModel.build(220.0, 0.0, 0, 6000.0, null, 0.0, true)
	var fb := far_t.get_node("Body") as MeshInstance3D
	_check(fb.visibility_range_begin == TowerModel.SWAP_M and fb.mesh != body.mesh, "...and as a light model beyond")
	far_t.free()
	tower.free()
	_finish()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "FAILED: ") + what)
	if not ok:
		_failures.append(what)


func _finish() -> void:
	if _failures.is_empty():
		print("PROPS TEST PASSED")
		quit(0)
	else:
		print("PROPS TEST FAILED (%d)" % _failures.size())
		quit(1)


func _until(done: Callable, timeout_s: float) -> void:
	var end := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while not done.call() and Time.get_ticks_msec() < end:
		await physics_frame


func _frames(n: int) -> void:
	for i in n:
		await process_frame
