extends SceneTree
## Renders the world's props (PropLibrary) in a small yard under the region's light, for
## checking the models and materials by eye without generating a region.
## Needs a real renderer (not --headless):
##   godot --path game --script res://tools/capture_props.gd -- <out_dir> [only_shot]

const SKY := preload("res://art/environment/shell_sky.gdshader")

var _root: Node3D
var _cam: Camera3D
var _shelter: Shelter
var _env: Environment


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://prop_shots"
	var only: String = args[1] if args.size() > 1 else ""
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_root = Node3D.new()
	root.add_child(_root)
	_environment()
	_build()
	_cam = Camera3D.new()
	_cam.far = 40000.0
	_cam.fov = 70.0
	_root.add_child(_cam)
	_cam.make_current()
	var shots := {
		"containers_near": [Vector3(48, 3, 30), Vector3(0, 8, -10)],
		"container_doors": [Vector3(70, 4, 10), Vector3(30, 7, -2)],
		"containers_far": [Vector3(-60, 40, 160), Vector3(-60, 0, -200)],
		"tank": [Vector3(-130, 8, 70), Vector3(-200, 20, 0)],
		"robot": [Vector3(90, 25, 60), Vector3(0, 45, -27)],
		"shed": [Vector3(200, 10, 120), Vector3(260, 15, 0)],
		"shelter_out": [Vector3(-14, 4, -262), Vector3(0, 3, -292)],
		"shelter_in": [Vector3(3, 2.2, -295), Vector3(-6, 1.6, -299)],
		"rails": [Vector3(-30, 2, 55), Vector3(30, 0, 55)],
		"tower_join": [Vector3(-300, 3, 1200), Vector3(-1500, 1500, 4300)],
		"tower_join_near": [Vector3(-1100, 3, 2600), Vector3(-1500, 1450, 4300)],
		"tower_far": [Vector3(0, 3, -2000), Vector3(-1500, 900, 4300)],
		"tower_base": [Vector3(-700, 40, 3000), Vector3(-1500, 300, 4300)],
		"tower_up": [Vector3(-1300, 30, 3300), Vector3(-1500, 4500, 4300)],
	}
	for name: String in shots:
		if only != "" and name != only:
			continue
		var s: Array = shots[name]
		_cam.look_at_from_position(s[0], s[1], Vector3.UP)
		_shelter.auto_door = false
		if name == "shelter_out":
			_shelter.set_door(0.6)
		elif name == "shelter_in":
			_shelter.set_door(1.0)
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.save_png(out_dir.path_join(name + ".png"))
		print("shot ", name)
	quit()


func _environment() -> void:
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SKY
	sky_mat.set_shader_parameter(&"draw_trunks", false)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.85
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.05
	env.ssao_enabled = true
	env.ssao_radius = 1.5
	env.ssao_intensity = 1.5
	env.glow_enabled = true
	env.glow_hdr_threshold = 1.2
	env.fog_enabled = true
	env.fog_light_color = Color(0.62, 0.58, 0.62)
	env.fog_density = 0.00032
	env.fog_aerial_perspective = 0.55
	env.fog_light_energy = 0.9
	env.fog_sky_affect = 0.15
	env.fog_height = 6.0
	env.fog_height_density = 0.006
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.004
	env.volumetric_fog_albedo = Color(0.9, 0.86, 0.88)
	env.volumetric_fog_emission = Color(0.08, 0.07, 0.08)
	env.volumetric_fog_length = 220.0
	env.volumetric_fog_ambient_inject = 0.4
	env.volumetric_fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	_root.add_child(we)
	_env = env
	var light := DirectionalLight3D.new()
	light.transform = Transform3D(Basis(Vector3(0.768221, 0, -0.640184), Vector3(-0.589294, 0.390727, -0.707153), Vector3(0.250138, 0.920506, 0.300165)), Vector3(0, 60, 0))
	light.light_color = Color(1, 0.9, 0.76)
	light.light_energy = 0.9
	light.shadow_enabled = true
	light.directional_shadow_max_distance = 300.0
	_root.add_child(light)


func _mmi(mesh: Mesh, xfs: Array, tints := []) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
		var c: Color = tints[i] if i < tints.size() else Color(1, 1, 1, randf())
		mm.set_instance_custom_data(i, c)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	_root.add_child(mmi)


func _build() -> void:
	seed(7)
	# Hardstand.
	var ground := MeshInstance3D.new()
	ground.mesh = PropLibrary.box("w_concrete", {seam_across = 0.0, streak_amount = 0.0})
	ground.scale = Vector3(16000, 1, 16000)
	ground.position = Vector3(0, -0.5, 0)
	_root.add_child(ground)
	# A container bay: five rows, stacks of one to four, and a far block behind.
	var near: Array = []
	var tints: Array = []
	var far: Array = []
	var ftints: Array = []
	for row in 5:
		for slot in 3:
			var stack := 1 + (row * 7 + slot * 3) % 4
			for k in stack:
				near.append(Transform3D(Basis.IDENTITY, Vector3(-40 + slot * 64.0, 6.475 + k * 13.05, -row * 13.6)))
				var t: Color = PropLibrary.CONTAINER_TINTS[randi() % PropLibrary.CONTAINER_TINTS.size()]
				tints.append(Color(t.r, t.g, t.b, randf()))
	for row in 10:
		for slot in 6:
			var stack := 1 + (row * 5 + slot * 3) % 4
			far.append(Transform3D(Basis.from_scale(Vector3(1, stack, 1)), Vector3(-200 + slot * 64.0, 6.475 * stack, -120 - row * 13.6)))
			var t: Color = PropLibrary.CONTAINER_TINTS[randi() % PropLibrary.CONTAINER_TINTS.size()]
			ftints.append(Color(t.r, t.g, t.b, randf()))
	_mmi(ContainerYard.part_mesh("container"), near, tints)
	_mmi(ContainerYard.part_mesh("container_far"), near, tints)
	_mmi(ContainerYard.part_mesh("container_far"), far, ftints)
	# Rails either side of the bay and the robot over it.
	for z: float in [20.0, -75.0]:
		for k in 8:
			var bed := Transform3D(Basis.from_scale(Vector3(32, 0.5, 7)), Vector3(-60 + k * 32.0, 0.05, z))
			_mmi(PropLibrary.mesh("RailBed"), [bed])
			_mmi(PropLibrary.mesh("CraneRail"), [Transform3D(Basis.from_scale(Vector3(32, 0.7, 1.6)), Vector3(-60 + k * 32.0, 0.6, z))])
	var robot := YardRobot.new()
	robot.data = {along_x = true, u_from = 0.0, u_to = 0.0, v = -27.5, gauge = 95.0, profile = PackedFloat32Array([0.0]),
		step = 16.0, phase = 0.0, speed = 5.0, carrying = true, box = Vector3(60.95, 12.95, 12.2)}
	_root.add_child(robot)
	robot.position = Vector3(10, 0, -27.5)
	# A tank pair.
	for i in 2:
		var r := 22.0 + i * 6.0
		var h := 30.0 + i * 10.0
		var t: Color = PropLibrary.PALE_TINTS[i]
		_mmi(ContainerYard.part_mesh("tank"), [Transform3D(Basis.from_scale(Vector3(r / 25.0, h / 34.0, r / 25.0)), Vector3(-200 + i * 70.0, h * 0.5 - 0.8, -i * 30.0))], [Color(t.r, t.g, t.b, 0.3)])
	# A shed.
	var shed := ContainerYard.shed_parts(Vector3(260, 0, 0), Vector3(220, 32, 80), true, 0.4)
	for look: String in shed:
		var buf: PackedFloat32Array = shed[look]
		var xfs: Array = []
		var cs: Array = []
		for i in range(0, buf.size(), 16):
			xfs.append(Transform3D(Basis(Vector3(buf[i], buf[i + 4], buf[i + 8]), Vector3(buf[i + 1], buf[i + 5], buf[i + 9]), Vector3(buf[i + 2], buf[i + 6], buf[i + 10])), Vector3(buf[i + 3], buf[i + 7], buf[i + 11])))
			cs.append(Color(buf[i + 12], buf[i + 13], buf[i + 14], buf[i + 15]))
		_mmi(ContainerYard.part_mesh(look), xfs, cs)
	# The sky's default tower (shell_sky.gdshader's tower_position), to check the join.
	var tower := TowerModel.build(220.0, 1500.0, 3, 6000.0, _env)
	tower.position = Vector3(-1500.0, 0.0, 4300.0)
	_root.add_child(tower)
	var far_tower := TowerModel.build(220.0, 0.0, 0, 6000.0, null, 0.0, true)
	far_tower.position = tower.position
	_root.add_child(far_tower)
	# A shelter, door toward +Z.
	_shelter = Shelter.new()
	_shelter.position = Vector3(0, 0, -300)
	_root.add_child(_shelter)
