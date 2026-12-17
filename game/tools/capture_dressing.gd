extends SceneTree
## Stills of the roadside work sites and their robots, for checking by eye.
## Needs a real renderer (not --headless):
##   godot --path game --script res://tools/capture_dressing.gd -- <out_dir> [gallery|region] [seed] [quality]
## gallery: both robot silhouettes and every piece of equipment on a flat yard.
## region: the work sites nearest the start of a seed, from the road and the cabin.

const REGION := "res://levels/region/region.tscn"
const SKY := preload("res://art/environment/shell_sky.gdshader")

var level: Node
var world: RegionWorld
var plan: RegionPlan
var rover: Rover
var spare: Camera3D
var _root: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://dressing_shots"
	var mode: String = args[1] if args.size() > 1 else "gallery"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	if mode == "gallery":
		await _gallery(out_dir)
	else:
		await _region(out_dir, args[2] if args.size() > 2 else "KT4-MZ8", args[3] if args.size() > 3 else "medium")
	quit()


# Gallery -----------------------------------------------------------------------------

func _gallery(out_dir: String) -> void:
	_root = Node3D.new()
	root.add_child(_root)
	_environment()
	var ground := MeshInstance3D.new()
	ground.mesh = PropLibrary.box("w_concrete", {seam_across = 6.0, streak_amount = 0.0})
	ground.scale = Vector3(4000, 1, 4000)
	ground.position = Vector3(0, -0.5, 0)
	_root.add_child(ground)
	var chunk := Node3D.new()
	_root.add_child(chunk)
	var n := 16
	var heights := PackedFloat32Array()
	heights.resize((n + 1) * (n + 1))
	var ground_data := {heights = heights, cell = 8.0, n = n}
	# The equipment in a row, and a site of each theme behind it.
	var out := {pieces = {}, colliders = [], lamps = [], walkers = [], sites = []}
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var x := 10.0
	for piece: String in SiteDressing.SIZES:
		var size: Vector3 = SiteDressing.SIZES[piece]
		x += size.x * 0.5 + 2.5
		SiteDressing._put(piece, Vector2(x, 40.0), 0.0, ground_data, rng, out)
		x += size.x * 0.5
	for k in SiteDressing.Kind.size():
		var site := {pos = Vector2(30.0 + k * 50.0, 80.0), radius = 20.0, yaw = 0.0, theme = k, toward_road = Vector2(0, -1)}
		SiteDressing._site(site, ground_data, rng, _tuning(), out)
	var walkers: Array = out.walkers
	out.walkers = []
	RegionWorld.new()._apply_dressing(chunk, out)
	for w: Dictionary in walkers:
		var node := Walker.new()
		node.data = w
		chunk.add_child(node)
	# Two robots side by side for a portrait: boxy and rounded.
	var pose: Array[Walker] = []
	for k in 2:
		var w := Walker.new()
		w.data = {kind = ["Box", "Round"][k], pos = Vector2(60.0 + k * 4.0, 20.0), yaw = 0.0,
			spots = [], obstacles = PackedVector3Array(), heights = heights, cell = 8.0, n = n, size = 1.0,
			paint = k * 2, seed = 3 + k}
		chunk.add_child(w)
		pose.append(w)
	spare = Camera3D.new()
	spare.far = 20000.0
	spare.fov = 50.0
	_root.add_child(spare)
	var watcher := Node3D.new()
	_root.add_child(watcher)
	Walker.target = watcher
	# Let them get on with it, watched from far off.
	watcher.position = Vector3(62, 0, 300)
	await _tick(chunk, 20.0)
	await _look(Vector3(62, 3.2, 31), Vector3(62, 2.6, 20))
	await _shot(out_dir, "robots_pair")
	await _look(Vector3(-6, 7, 30), Vector3(60, 1, 42))
	await _shot(out_dir, "equipment_row")
	await _look(Vector3(30, 22, 36), Vector3(95, 0, 86))
	await _shot(out_dir, "sites_above")
	await _look(Vector3(50, 3, 52), Vector3(70, 2, 85))
	await _shot(out_dir, "site_working")
	# Now the watcher steps up beside the camera: heads turn.
	watcher.position = Vector3(58, 2.0, 32)
	await _tick(chunk, 4.0)
	await _look(Vector3(62, 3.2, 31), Vector3(62, 2.6, 20))
	await _shot(out_dir, "robots_watching")
	watcher.position = Vector3(50, 2.0, 58)
	await _tick(chunk, 5.0)
	await _look(Vector3(50, 3, 52), Vector3(70, 2, 85))
	await _shot(out_dir, "site_watching")


## The tuning the gallery's sites are laid out with.
func _tuning() -> RegionTuning:
	return RegionTuning.new()


## Advance every robot by `seconds` (they only move in _process; step it here).
func _tick(node: Node, seconds: float) -> void:
	var steps := int(seconds / 0.05)
	for i in steps:
		for w in node.find_children("*", "Walker", true, false):
			(w as Walker)._process(0.05)
	await process_frame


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
	env.glow_enabled = true
	env.glow_hdr_threshold = 1.2
	env.fog_enabled = true
	env.fog_light_color = Color(0.62, 0.58, 0.62)
	env.fog_density = 0.0006
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.006
	env.volumetric_fog_albedo = Color(0.9, 0.86, 0.88)
	env.volumetric_fog_length = 160.0
	var we := WorldEnvironment.new()
	we.environment = env
	_root.add_child(we)
	var light := DirectionalLight3D.new()
	light.transform = Transform3D(Basis(Vector3(0.768221, 0, -0.640184), Vector3(-0.589294, 0.390727, -0.707153), Vector3(0.250138, 0.920506, 0.300165)), Vector3(0, 60, 0))
	light.light_color = Color(1, 0.9, 0.76)
	light.light_energy = 0.8
	light.shadow_enabled = true
	light.directional_shadow_max_distance = 200.0
	_root.add_child(light)


# Region ------------------------------------------------------------------------------

func _region(out_dir: String, seed_text: String, quality: String) -> void:
	var script = load("res://levels/region/region.gd")
	script.next_seed = seed_text
	level = load(REGION).instantiate()
	root.add_child(level)
	root.get_node("VisualQuality").call(&"set_quality", quality)
	world = level.world
	plan = level.plan
	rover = level.get_node("Rover")
	await _frames(5)
	level.flow.leave_shelter()
	spare = Camera3D.new()
	spare.far = 40000.0
	spare.fov = 60.0
	level.add_child(spare)
	var start: Vector2 = plan.shelters[plan.start_shelter].pos
	var found: Array = []
	for key in plan.chunks_near(start, 4000.0):
		for s: Dictionary in SiteDressing.sites(plan, key):
			if s.toward_road != Vector2.ZERO:
				var m: Vector2 = s.pos + Vector2(key) * plan.tuning.chunk_size_m
				found.append([m.distance_to(start), m, s])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var shots := 0
	for f: Array in found:
		if shots >= 2:
			break
		var m: Vector2 = f[1]
		var s: Dictionary = f[2]
		var tw: Vector2 = s.toward_road
		var road_p: Vector2 = m + tw * (s.radius + plan.embankment_reach() + 5.0)
		if plan.road_distance(road_p) > 4.0:
			continue
		var along := Vector2(-tw.y, tw.x)
		var h := plan.road_top_at(road_p)
		if is_nan(h):
			h = plan.height_at(road_p)
		# Rover on the road, angled toward the site.
		var back: Vector2 = road_p - along * 25.0
		await _place_rover(back, h, back + along * 30.0 - tw * 14.0)
		await _frames(240)
		var name := "site_%d_%s" % [shots, SiteDressing.THEME_NAMES[s.theme]]
		level.get_node("Rover/CabinCamera").make_current()
		await _shot(out_dir, name + "_cabin")
		var site_w := world.map_to_world(m, plan.height_at(m))
		var rover_p := rover.global_position
		await _look(rover_p - Vector3(along.x, 0, along.y) * 12.0 + Vector3.UP * 4.0, site_w + Vector3.UP * 2.0)
		await _shot(out_dir, name + "_road")
		await _look(site_w + Vector3(tw.x, 0, tw.y) * (s.radius + 30.0) + Vector3.UP * 28.0, site_w)
		await _shot(out_dir, name + "_above")
		# The robot nearest the rover, from just beside the rover's line of sight.
		var best: Walker = null
		for w in level.find_children("*", "Walker", true, false):
			if best == null or (w as Node3D).global_position.distance_to(rover_p) < best.global_position.distance_to(rover_p):
				best = w
		if best:
			var head := best.global_position + Vector3.UP * 3.8 * float(best.data.size)
			var to_rover := (rover_p - best.global_position)
			to_rover.y = 0.0
			await _look(head + to_rover.normalized() * 7.0 + Vector3(0, -0.6, 0), head - Vector3.UP * 0.8)
			await _shot(out_dir, name + "_robot" + ("_watching" if best.looking else ""))
		shots += 1


func _place_rover(p: Vector2, h: float, face: Vector2) -> void:
	world.build_around(p)
	var pos := world.map_to_world(p, h + 0.8)
	var dir := world.map_to_world(face, h + 0.8) - pos
	dir.y = 0.0
	rover.global_transform = Transform3D(Basis.looking_at(-dir, Vector3.UP), pos)
	rover.linear_velocity = Vector3.ZERO
	await _frames(40)


func _look(from: Vector3, to: Vector3) -> void:
	spare.make_current()
	spare.global_position = from
	spare.look_at(to)
	await _frames(3)


func _shot(out_dir: String, name: String) -> void:
	await _frames(12)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := out_dir.path_join("%s.png" % name)
	img.save_png(path)
	print("saved ", path)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
