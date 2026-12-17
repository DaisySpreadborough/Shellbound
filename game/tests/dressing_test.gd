extends SceneTree
## Headless checks for the roadside work sites (SiteDressing) and their robots (Walker):
## the models load dressed, the equipment's sizes match its models, sites sit off the
## roads, pads and container stacks and come out the same for a seed, and a robot walks
## between its jobs, stays on its site, keeps out of the rover's way, turns to watch the
## rover with brighter eyes, and rests far from it. Then the region level streams robots
## and equipment in round the start.
##   godot --headless --path game --script res://tests/dressing_test.gd

const REGION := "res://levels/region/region.tscn"
const FULL := preload("res://data/region.tres")
const WALKER_PARTS := ["Hips", "Torso", "Head", "Eyes", "Thigh", "Shin", "Foot", "UpperArm", "Forearm"]

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_models()
	_check_plan(RegionGenerator.generate("KT4-MZ8", FULL))
	_check_plan(RegionGenerator.generate("daisy", FULL))
	await _check_walker()
	await _check_level()
	if _failures.is_empty():
		print("DRESSING TEST PASSED")
		quit(0)
	else:
		for f in _failures:
			printerr("FAILED: ", f)
		quit(1)


func _check_models() -> void:
	print("models")
	var missing: Array[String] = []
	var undressed: Array[String] = []
	var names: Array[String] = []
	for kind in ["Box", "Round"]:
		for part: String in WALKER_PARTS:
			names.append("Walker" + kind + part)
	for piece: String in SiteDressing.SIZES:
		names.append(piece)
	for m in names:
		var mesh := PropLibrary.mesh(m)
		if mesh == null or mesh.get_surface_count() == 0 or mesh is BoxMesh:
			missing.append(m)
			continue
		for i in mesh.get_surface_count():
			var mat := mesh.surface_get_material(i) as ShaderMaterial
			if mat == null or not PropLibrary.LOOKS.has(String(mat.resource_name)):
				undressed.append("%s/%d" % [m, i])
	_check(missing.is_empty(), "all %d robot parts and equipment pieces load from site_props.glb %s" % [names.size(), missing])
	_check(undressed.is_empty(), "every surface wears a PropLibrary look %s" % [undressed])
	# Colliders are each piece's body: inside its model, and most of it (hoses, steps and
	# the light mast's outriggers stand out).
	var off: Array[String] = []
	for piece: String in SiteDressing.SIZES:
		var box := PropLibrary.mesh(piece).get_aabb()
		var want: Vector3 = SiteDressing.SIZES[piece]
		var least := 0.2 if piece == "SiteLightMast" else 0.6
		var ok := absf(box.position.y) < 0.12
		for k in 3:
			ok = ok and want[k] <= box.size[k] + 0.3 and want[k] >= box.size[k] * least
		if not ok:
			off.append("%s %s vs %s" % [piece, box.size, want])
	_check(off.is_empty(), "equipment colliders fit their models, standing on the ground %s" % [off])
	var a := PropLibrary.mesh("WalkerBoxTorso", {}, {"w_bot": {tint = Color(1, 0, 0)}})
	var b := PropLibrary.mesh("WalkerBoxTorso", {}, {"w_bot": {tint = Color(0, 0, 1)}})
	var tinted := false
	var steel_shared := false
	for i in a.get_surface_count():
		var ma := a.surface_get_material(i) as ShaderMaterial
		var mb := b.surface_get_material(i) as ShaderMaterial
		if ma.resource_name == "w_bot":
			tinted = ma.get_shader_parameter(&"tint") == Color(1, 0, 0) and mb.get_shader_parameter(&"tint") == Color(0, 0, 1)
		elif ma.resource_name == "w_steel":
			steel_shared = ma == mb
	_check(tinted, "each robot's paint can be tinted on its own")
	_check(steel_shared, "...while its bare steel shares one material")
	var eyes := Walker.eye_material(false)
	_check(eyes.emission_enabled and eyes.emission.r > 0.8 and eyes.emission.g < 0.2, "robots' eyes glow red")
	_check(Walker.eye_material(true).emission_energy_multiplier > eyes.emission_energy_multiplier, "...brighter while they watch")


func _check_plan(plan: RegionPlan) -> void:
	print("sites: ", plan.seed_text)
	var t := plan.tuning
	var c := t.chunk_size_m
	var reach := plan.embankment_reach()
	# Chunks a road runs through, round the start.
	var start: Vector2 = plan.shelters[plan.start_shelter].pos
	var keys: Array[Vector2i] = []
	for key in plan.chunks_near(start, 6000.0):
		if plan.chunk_segments.has(key):
			keys.append(key)
	var n_sites := 0
	var n_walkers := 0
	var kinds := {}
	var themes := {}
	var on_road: Array[String] = []
	var on_pad: Array[String] = []
	var under_stacks: Array[String] = []
	var pieces_on_road := 0
	var walkers_off_site := 0
	var same := true
	var pad_sites := 0
	for key in keys:
		var sites := SiteDressing.sites(plan, key)
		same = same and str(sites) == str(SiteDressing.sites(plan, key))
		var origin := Vector2(key) * c
		for s: Dictionary in sites:
			n_sites += 1
			themes[s.theme] = true
			if s.toward_road == Vector2.ZERO:
				pad_sites += 1
			var m: Vector2 = s.pos + origin
			if plan.road_distance(m) < reach + s.radius:
				on_road.append(str(m))
			for pad: Dictionary in plan.pads:
				if m.distance_to(pad.pos) < pad.radius + s.radius:
					on_pad.append(str(m))
		var heights := plan.chunk_heights(key, t.cell_m)
		var yard := ContainerYard.layout(plan, key, heights, t.cell_m, true)
		var boxes: PackedFloat32Array = yard.boxes
		for s: Dictionary in sites:
			for i in range(0, boxes.size(), 16):
				var xf := Transform3D(Basis(Vector3(boxes[i], boxes[i + 4], boxes[i + 8]), Vector3(boxes[i + 1], boxes[i + 5], boxes[i + 9]),
					Vector3(boxes[i + 2], boxes[i + 6], boxes[i + 10])), Vector3(boxes[i + 3], boxes[i + 7], boxes[i + 11]))
				var half := Vector2(xf.basis.x.length(), xf.basis.z.length()) * Vector2(ContainerYard.MODEL.x, ContainerYard.MODEL.z) * 0.5
				var p: Vector2 = s.pos
				var local := xf.affine_inverse() * Vector3(p.x, xf.origin.y, p.y)
				var q := Vector2(local.x * xf.basis.x.length(), local.z * xf.basis.z.length())
				var outside := Vector2(maxf(absf(q.x) - half.x, 0.0), maxf(absf(q.y) - half.y, 0.0)).length()
				if outside < s.radius:
					under_stacks.append(str(p + origin))
					break
		var dressing := SiteDressing.layout(plan, key, heights, t.cell_m)
		for piece: String in dressing.pieces:
			var buf: PackedFloat32Array = dressing.pieces[piece]
			for i in range(0, buf.size(), 16):
				if plan.road_distance(Vector2(buf[i + 3], buf[i + 11]) + origin) < reach + 1.0:
					pieces_on_road += 1
		for w: Dictionary in dressing.walkers:
			n_walkers += 1
			kinds[w.kind] = true
			for sp: Dictionary in w.spots:
				var p: Vector2 = sp.p
				if p.x < 0.0 or p.y < 0.0 or p.x > c or p.y > c:
					walkers_off_site += 1
	print("  %d road chunks, %d sites (%d by pads), %d robots" % [keys.size(), n_sites, pad_sites, n_walkers])
	_check(n_sites >= keys.size(), "plenty of work sites along the roads (%d in %d chunks)" % [n_sites, keys.size()])
	_check(pad_sites > 0, "...some beside shelters and depots")
	_check(themes.size() == SiteDressing.Kind.size(), "...of every theme")
	_check(n_walkers >= n_sites, "at least a robot a site (%d)" % n_walkers)
	_check(kinds.has("Box") and kinds.has("Round"), "both robot silhouettes turn up")
	_check(on_road.is_empty(), "no site reaches a road's embankment %s" % [on_road.slice(0, 3)])
	_check(on_pad.is_empty(), "no site on a shelter or depot pad %s" % [on_pad.slice(0, 3)])
	_check(under_stacks.is_empty(), "container stacks keep off the sites %s" % [under_stacks.slice(0, 3)])
	_check(pieces_on_road == 0, "no equipment on a road (%d)" % pieces_on_road)
	_check(walkers_off_site == 0, "robots' spots stay in their chunk (%d off)" % walkers_off_site)
	_check(same, "the same seed puts the same sites down")


## A robot on flat ground with three jobs, and a stand-in rover.
func _check_walker() -> void:
	print("walker")
	var chunk := Node3D.new()
	root.add_child(chunk)
	var rover := Node3D.new()
	chunk.add_child(rover)
	rover.position = Vector3(5000, 0, 5000)
	Walker.target = rover
	var n := 16
	var heights := PackedFloat32Array()
	heights.resize((n + 1) * (n + 1))
	heights.fill(2.0)
	var spots := [{p = Vector2(40, 40), face = 0.0, rest = false}, {p = Vector2(56, 44), face = 1.0, rest = false},
		{p = Vector2(46, 58), face = 2.0, rest = true}]
	var w := Walker.new()
	w.data = {kind = "Box", pos = Vector2(48, 48), yaw = 0.0, spots = spots,
		obstacles = PackedVector3Array([Vector3(48, 52, 2.0)]), heights = heights, cell = 8.0, n = n, size = 0.85,
		paint = 1, seed = 4}
	chunk.add_child(w)
	_check(absf(w.position.y - 2.0) < 0.01, "the robot stands on the ground")
	var foot := (w.get_node("Hips/Thigh/Shin/Foot") as Node3D)
	_check(foot != null, "it has jointed legs")
	# Far from the rover it doesn't move at all.
	var before := w.spot()
	for i in 200:
		w._process(0.1)
	_check(w.spot() == before, "it rests while the rover is far away")
	# Rover near but out of sight range: it goes about its work.
	rover.position = Vector3(48, 0, 48 + 300)
	var states := {}
	var farthest := 0.0
	var start := w.spot()
	var moved := 0.0
	for i in 2400:
		w._process(0.05)
		states[w.state_name()] = true
		farthest = maxf(farthest, w.spot().distance_to(Vector2(48, 48)))
		moved = maxf(moved, w.spot().distance_to(start))
	_check(moved > 5.0, "it walks between jobs (%.1f m)" % moved)
	_check(states.has("walk") and (states.has("work") or states.has("rest")), "...and stops to work or rest %s" % [states.keys()])
	_check(farthest < 20.0, "...without leaving its site (%.1f m out)" % farthest)
	_check(not states.has("look"), "...and pays no heed to a rover 300 m off")
	# The rover pulls up near it: it turns to watch.
	var here := w.spot()
	rover.position = Vector3(here.x + 9.0, 1.5, here.y + 6.0)
	var watched := false
	for i in 120:
		w._process(0.05)
	watched = w.state_name() == "look" and w.looking
	var head := w.get_node("Hips/Torso/Head") as Node3D
	var fwd := head.global_basis.z.normalized()
	var to := (rover.global_position - head.global_position).normalized()
	_check(watched, "a rover close by makes it stop and watch")
	_check(fwd.dot(to) > 0.85, "...head turned toward it (%.2f)" % fwd.dot(to))
	_check((w.get_node("Hips/Torso/Head/Eyes") as MeshInstance3D).material_override == Walker.eye_material(true), "...eyes burning brighter")
	# Parked in its path, the rover isn't walked into.
	var nearest := INF
	rover.position = Vector3(46, 0, 54)
	for i in 1600:
		w._process(0.05)
		nearest = minf(nearest, Vector2(rover.position.x, rover.position.z).distance_to(w.spot()))
	_check(nearest > 3.0, "it never walks into the rover (closest %.1f m)" % nearest)
	# Now and then at middle distance: watch for a while, then back to work.
	rover.position = Vector3(48, 0, 48 + 60)
	var looks := 0
	var was := false
	for i in 3000:
		w._process(0.05)
		var now := w.state_name() == "look"
		if now and not was:
			looks += 1
		was = now
	_check(looks >= 2 and looks < 40, "at 60 m it glances over now and then (%d times in 150 s)" % looks)
	chunk.queue_free()
	await process_frame


func _check_level() -> void:
	print("level")
	var script = load("res://levels/region/region.gd")
	script.next_seed = "KT4-MZ8"
	script.next_test_scale = false
	var level: Node = load(REGION).instantiate()
	root.add_child(level)
	var world: RegionWorld = level.world
	var rover: Rover = level.get_node("Rover")
	# Let the near chunks stream in.
	for i in 400:
		await process_frame
		if world.loaded_chunk_count() > 8:
			break
	await _frames(120)
	var walkers := root.find_children("*", "Walker", true, false)
	var bodies := root.find_children("SiteBodies", "StaticBody3D", true, false)
	var masts := root.find_children("MastLight", "SpotLight3D", true, false)
	print("  %d robots, %d sites' bodies, %d mast lights" % [walkers.size(), bodies.size(), masts.size()])
	_check(walkers.size() > 4, "robots stream in round the start (%d)" % walkers.size())
	_check(bodies.size() > 0, "...with solid equipment")
	_check(masts.size() > 0, "...and light masts lighting it")
	_check(Walker.target == rover, "the robots watch the rover")
	level.queue_free()
	await process_frame


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
