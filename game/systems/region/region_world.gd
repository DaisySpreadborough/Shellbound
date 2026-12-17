class_name RegionWorld
extends Node3D
## Streams a RegionPlan into the scene around the rover:
## - terrain chunks (detailed with collision near the rover, coarse further out), built
##   on worker threads, with the roads, ice and reflector posts that fall in them
## - shelters, depots and towers within reach, removed again when far behind
## - a floating origin: when the rover gets `rebase_m` from the origin, the world and
##   rover shift back so physics and rendering stay precise across a 60 km region
## - the planet's curvature: ground, roads and posts bend in their shaders; shelters,
##   depots and towers sink by distance^2 / (2 x radius) as nodes
## - the sky: the nearest tower anchors the roof's ribs, the rest are drawn as trunks.
## Map positions are the plan's metres; world = map - origin.

signal origin_shifted(by: Vector3)

const ROAD := preload("res://data/surfaces/road.tres")
const ICE := preload("res://data/surfaces/ice.tres")
const DIRT := preload("res://data/surfaces/dirt.tres")
const ROUGH := preload("res://data/surfaces/rough.tres")
const HOT := preload("res://data/surfaces/hot.tres")
const ROAD_LIFT := RegionPlan.ROAD_LIFT
## Detailed terrain (with collision) out to this far; coarse beyond.
const NEAR_M := 1500.0
const FAR_CELL := 16.0
## How often streaming is reconsidered.
const STREAM_INTERVAL := 0.25
## Yard fittings by distance: tanks swap to their light model past TANK_DETAIL_M, and
## small shed fittings (docks, vents, downpipes) are left out past FITTINGS_M. Decided a
## YARD_TILE square of a chunk at a time.
const TANK_DETAIL_M := 520.0
## Containers: the detailed model within ContainerDetail's radius, the light one out to
## here, plain boxes beyond.
const CONTAINER_LIGHT_M := 700.0
const FITTINGS_M := 900.0
const YARD_TILE := 256.0
const SMALL_PARTS := ["dock", "vent", "downpipe"]
## Work site equipment is drawn out to here (tall pieces a little farther).
const SITE_M := 700.0
const SITE_TALL_M := 1100.0

## The planet radius the curvature globals are set to right now (0 = flat). Shader
## globals can't be read back at runtime, so this mirrors them.
static var curve_radius := 0.0

var plan: RegionPlan
var rover: Rover
## The map point at the world's origin. Kept in doubles (GDScript floats).
var origin_x := 0.0
var origin_z := 0.0

var _chunks := {}  # Vector2i -> {lod, node, pending}
var _jobs := {}  # task id -> [key, lod]
var _done: Array = []
var _mutex := Mutex.new()
var _shelters := {}  # shelter index -> Shelter
var _depots := {}  # depot index -> FuelDepot
var _caches := {}  # cache index -> SalvageCache
var _towers := {}  # tower index -> TowerSite
var _halls := {}  # hall index -> IndustrialHall
var _convoys := {}  # convoy truck index -> ConvoyWreck
var _shelter_state := {}  # shelter index -> {visited}
var _props: Array = []  # [node, map position, base height]
var _stream_clock := 0.0
var _ground_mats := {}  # rough? -> ShaderMaterial
var _road_mat: ShaderMaterial
var _freezer_floor_mat: ShaderMaterial
var _oven_floor_mat: ShaderMaterial
var _worn_mat: ShaderMaterial
var _ice_mat: ShaderMaterial
var _hot_mat: ShaderMaterial
var _bank_mat: ShaderMaterial
var _post_mesh: BoxMesh
var _cap_mesh: BoxMesh
var _sky: ShaderMaterial
var _chunk_root: Node3D
var _prop_root: Node3D
var _container_detail: ContainerDetail
var _flow: GameFlow


## Set the plan and put the world's origin at a map point (usually the start shelter).
func setup(p: RegionPlan, start_map: Vector2, r: Rover, sky: ShaderMaterial, flow: GameFlow) -> void:
	plan = p
	rover = r
	_sky = sky
	_flow = flow
	origin_x = snappedf(start_map.x, plan.tuning.chunk_size_m)
	origin_z = snappedf(start_map.y, plan.tuning.chunk_size_m)
	_chunk_root = Node3D.new()
	_chunk_root.name = "Chunks"
	add_child(_chunk_root)
	_prop_root = Node3D.new()
	_prop_root.name = "Props"
	add_child(_prop_root)
	_container_detail = ContainerDetail.new()
	_container_detail.chunk_half = plan.tuning.chunk_size_m * 0.5
	add_child(_container_detail)
	_make_materials()
	YardRobot.clock = 0.0
	Walker.target = r
	Walker.look_m = plan.tuning.walker_look_m
	curve_radius = plan.tuning.planet_radius_m
	RenderingServer.global_shader_parameter_set(&"sb_curve_radius", curve_radius)
	_set_origin_uniform()
	_spawn_far_towers()


func _exit_tree() -> void:
	if _sky:
		_sky.set_shader_parameter(&"clue_lamps", false)
	curve_radius = 0.0
	RenderingServer.global_shader_parameter_set(&"sb_curve_radius", 0.0)
	RenderingServer.global_shader_parameter_set(&"sb_origin", Vector2.ZERO)
	# Let any chunk still building finish before the plan goes away.
	for id: int in _jobs.keys():
		WorkerThreadPool.wait_for_task_completion(id)
	_jobs.clear()


func map_to_world(p: Vector2, h := 0.0) -> Vector3:
	return Vector3(p.x - origin_x, h, p.y - origin_z)


func world_to_map(v: Vector3) -> Vector2:
	return Vector2(v.x + origin_x, v.z + origin_z)


## The rover's map position.
func rover_map() -> Vector2:
	return world_to_map(rover.global_position)


## Build the ground right around a map point now, without threads (the start, or a
## teleport), plus the props in reach. Streaming fills in the rest.
func build_around(p: Vector2) -> void:
	for key in plan.chunks_near(p, 700.0):
		_apply_chunk(_build_chunk(key, plan.tuning.cell_m, true))
	_update_props(p)
	_update_sky()


## Teleport the rover to a map point (the roof crane setting it down): the origin moves
## there, the ground and props around it are built now, and every prop's curvature is
## measured from the new spot.
func move_rover_to(p: Vector2, h: float) -> void:
	rover.global_position = map_to_world(p, h)
	var c := plan.tuning.chunk_size_m
	var at := rover.global_position
	_shift(Vector3(snappedf(at.x, c), 0.0, snappedf(at.z, c)))
	build_around(p)
	_update_chunks(p)
	_update_curvature(p)


func shelter_node(index: int) -> Shelter:
	return _shelters.get(index)


func shelter_index(node: Shelter) -> int:
	for i: int in _shelters:
		if _shelters[i] == node:
			return i
	return -1


func loaded_chunk_count() -> int:
	return _chunks.size()


## Shelter indices the player has got out at this run.
func visited_shelters() -> Array[int]:
	var out: Array[int] = []
	for i: int in _shelter_state:
		if _shelter_state[i].visited:
			out.append(i)
	for i: int in _shelters:
		if _shelters[i].visited and not out.has(i):
			out.append(i)
	return out


func _physics_process(delta: float) -> void:
	if plan == null or rover == null:
		return
	YardRobot.clock += delta
	var p := rover.global_position
	if Vector2(p.x, p.z).length() > plan.tuning.rebase_m:
		var c := plan.tuning.chunk_size_m
		_shift(Vector3(snappedf(p.x, c), 0.0, snappedf(p.z, c)))


func _process(delta: float) -> void:
	if plan == null or rover == null:
		return
	_collect_finished()
	_stream_clock -= delta
	if _stream_clock > 0.0:
		return
	_stream_clock = STREAM_INTERVAL
	var here := rover_map()
	_update_chunks(here)
	_update_props(here)
	_update_curvature(here)
	_update_sky()


# Floating origin ---------------------------------------------------------------------

## Move the origin by `by` (world metres): everything in the world shifts back by it.
func _shift(by: Vector3) -> void:
	origin_x += by.x
	origin_z += by.z
	for root in [_chunk_root, _prop_root]:
		for n: Node3D in root.get_children():
			n.position -= by
	rover.global_position -= by
	# Things that follow the rover in world space (the drone) shift too.
	for n in rover.find_children("*", "Node3D", true, false):
		if (n as Node3D).top_level:
			(n as Node3D).global_position -= by
	_container_detail.invalidate()
	_set_origin_uniform()
	_update_sky()
	origin_shifted.emit(by)


func _set_origin_uniform() -> void:
	# Wrapped, so the patterns' float maths stay precise; they jump only every 16 km.
	RenderingServer.global_shader_parameter_set(&"sb_origin",
		Vector2(fposmod(origin_x, 16384.0), fposmod(origin_z, 16384.0)))


# Terrain chunks ----------------------------------------------------------------------

func _update_chunks(here: Vector2) -> void:
	var t := plan.tuning
	var want := {}
	for key in plan.chunks_near(here, t.view_m):
		want[key] = FAR_CELL
	for key in plan.chunks_near(here, NEAR_M):
		want[key] = t.cell_m
	# The chunk under the rover can't wait for a thread.
	var under := plan.chunk_key_of(here)
	var c: Dictionary = _chunks.get(under, {})
	if c.get("lod", 0.0) != t.cell_m:
		_apply_chunk(_build_chunk(under, t.cell_m, true))
	for key: Vector2i in want:
		var have: Dictionary = _chunks.get(key, {})
		if have.get("lod", 0.0) == want[key] or have.get("pending", 0.0) == want[key]:
			continue
		if not have.is_empty() and have.get("pending", 0.0) != 0.0:
			continue  # a build is on its way; look again when it lands
		_queue_chunk(key, want[key])
	for key: Vector2i in _chunks.keys():
		if not want.has(key) and _chunks[key].get("pending", 0.0) == 0.0:
			var gone: Dictionary = _chunks[key]
			if gone.node:
				_container_detail.remove_chunk(gone.node)
				gone.node.queue_free()
			_chunks.erase(key)


func _queue_chunk(key: Vector2i, cell: float) -> void:
	if not _chunks.has(key):
		_chunks[key] = {lod = 0.0, node = null, pending = cell}
	else:
		_chunks[key].pending = cell
	var near := cell == plan.tuning.cell_m
	var id := WorkerThreadPool.add_task(_threaded_chunk.bind(key, cell, near), false, "region chunk")
	_jobs[id] = [key, cell]


func _threaded_chunk(key: Vector2i, cell: float, near: bool) -> void:
	var built := _build_chunk(key, cell, near)
	_mutex.lock()
	_done.append(built)
	_mutex.unlock()


func _collect_finished() -> void:
	for id: int in _jobs.keys():
		if WorkerThreadPool.is_task_completed(id):
			WorkerThreadPool.wait_for_task_completion(id)
			_jobs.erase(id)
	_mutex.lock()
	var ready := _done
	_done = []
	_mutex.unlock()
	for built: Dictionary in ready:
		var have: Dictionary = _chunks.get(built.key, {})
		if have.is_empty() or have.get("pending", 0.0) != built.cell:
			continue  # no longer wanted, or superseded
		_apply_chunk(built)


## Heights, mesh arrays, road ribbons and post spots for one chunk. Touches no nodes, so
## it runs on a worker thread.
func _build_chunk(key: Vector2i, cell: float, near: bool) -> Dictionary:
	var t := plan.tuning
	var heights := plan.chunk_heights(key, cell)
	var n := int(round(t.chunk_size_m / cell))
	var w := n + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	verts.resize(w * w)
	normals.resize(w * w)
	for j in w:
		for i in w:
			var idx := j * w + i
			verts[idx] = Vector3(i * cell, heights[idx], j * cell)
			var hl := heights[j * w + maxi(i - 1, 0)]
			var hr := heights[j * w + mini(i + 1, n)]
			var hd := heights[maxi(j - 1, 0) * w + i]
			var hu := heights[mini(j + 1, n) * w + i]
			normals[idx] = Vector3((hl - hr) / (cell * float(mini(i + 1, n) - maxi(i - 1, 0))), 1.0,
				(hd - hu) / (cell * float(mini(j + 1, n) - maxi(j - 1, 0)))).normalized()
	var indices := PackedInt32Array()
	indices.resize(n * n * 6)
	var k := 0
	for j in n:
		for i in n:
			var a := j * w + i
			var b := a + 1
			var c := a + w
			var d := c + 1
			# Wound so the faces point up.
			indices[k] = a; indices[k + 1] = b; indices[k + 2] = c
			indices[k + 3] = b; indices[k + 4] = d; indices[k + 5] = c
			k += 6
	# Split the ground where it lies inside a hall: the hall's floor is its own surface.
	var origin := Vector2(key) * t.chunk_size_m
	var groups := {-1: indices}
	if plan.chunk_halls.has(key):
		groups = {}
		for m in range(0, indices.size(), 3):
			var cen := (verts[indices[m]] + verts[indices[m + 1]] + verts[indices[m + 2]]) / 3.0
			var hi := plan.hall_in_chunk(key, origin + Vector2(cen.x, cen.z))
			var kind: int = -1 if hi < 0 else plan.halls[hi].kind
			if not groups.has(kind):
				groups[kind] = PackedInt32Array()
			var arr: PackedInt32Array = groups[kind]
			arr.append_array([indices[m], indices[m + 1], indices[m + 2]])
			groups[kind] = arr
	var ground: Array = []
	for kind: int in groups:
		var idx: PackedInt32Array = groups[kind]
		var faces := PackedVector3Array()
		if near:
			faces.resize(idx.size())
			for m in idx.size():
				faces[m] = verts[idx[m]]
		ground.append({kind = kind, indices = idx, faces = faces})
	var roads: Array = []
	var posts := PackedVector3Array()
	var cables: Array[Transform3D] = []
	for piece: Array in plan.chunk_pieces.get(key, []):
		roads.append(_ribbon(piece, origin, near))
		if near:
			_post_spots(piece, origin, posts)
		_cable_spans(piece, origin, cables)
	var yard := ContainerYard.layout(plan, key, heights, cell, near)
	var dressing := SiteDressing.layout(plan, key, heights, cell) if near else {}
	return {key = key, cell = cell, near = near, verts = verts, normals = normals, ground = ground,
		roads = roads, posts = posts, cables = cables, yard = yard, dressing = dressing}


## A road piece as a flat ribbon following its centre line, relative to the chunk corner,
## on its embankment: a gravel shoulder each side, then a side slope down into the ground.
func _ribbon(piece: Array, origin: Vector2, near: bool) -> Dictionary:
	var r: Dictionary = plan.roads[piece[0]]
	var pts: PackedVector2Array = r.points
	var hs: PackedFloat32Array = r.heights
	var ls: PackedFloat32Array = r.lift
	var half := plan.tuning.road_width_m / 2.0
	var batter := plan.tuning.road_batter
	var icy: bool = r.ice_from >= 0 and piece[1] >= r.ice_from and piece[2] <= r.ice_to
	var hot: bool = r.heat_from >= 0 and piece[1] >= r.heat_from and piece[2] <= r.heat_to
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var bank := PackedVector3Array()
	var bank_n := PackedVector3Array()
	var bank_i := PackedInt32Array()
	var along := 0.0
	for k in range(piece[1], piece[2] + 1):
		var dir := (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized()
		var side := dir.orthogonal()
		var p := pts[k] - origin
		var y := hs[k] + ls[k] + ROAD_LIFT + (0.01 if icy else 0.0)
		if k > piece[1]:
			along += pts[k].distance_to(pts[k - 1])
		verts.append(Vector3(p.x + side.x * half, y, p.y + side.y * half))
		verts.append(Vector3(p.x - side.x * half, y, p.y - side.y * half))
		normals.append(Vector3.UP)
		normals.append(Vector3.UP)
		uvs.append(Vector2(0.0, along))
		uvs.append(Vector2(1.0, along))
		# Embankment cross-section, four points a side: road edge, shoulder edge (twice, so
		# the slope gets its own normal), foot of the slope below the ground.
		var sh := plan.shoulder_width(ls[k])
		var foot := sh + (ls[k] + ROAD_LIFT + 0.4) * batter
		for sgn: float in [1.0, -1.0]:
			var out := side * sgn
			var out3 := Vector3(out.x, 0.0, out.y)
			var slope_n := (out3 + Vector3.UP * batter).normalized()
			var e := p + out * half
			var o := p + out * (half + sh)
			var f := p + out * (half + foot)
			bank.append(Vector3(e.x, y, e.y))
			bank.append(Vector3(o.x, y, o.y))
			bank.append(Vector3(o.x, y, o.y))
			bank.append(Vector3(f.x, hs[k] - 0.4, f.y))
			bank_n.append_array([Vector3.UP, Vector3.UP, slope_n, slope_n])
	var indices := PackedInt32Array()
	for k in range(0, verts.size() - 2, 2):
		_quad(verts, indices, k, k + 1, k + 2, k + 3, Vector3.UP)
	# Bank: 8 vertices a point; strips (0,1) and (2,3) on the left, (4,5) and (6,7) right.
	for k in range(0, bank.size() - 8, 8):
		for pair: Array in [[0, 1, Vector3.UP], [2, 3, bank_n[k + 2]], [4, 5, Vector3.UP], [6, 7, bank_n[k + 6]]]:
			_quad(bank, bank_i, k + pair[0], k + pair[1], k + 8 + pair[0], k + 8 + pair[1], pair[2])
	var faces := PackedVector3Array()
	var bank_faces := PackedVector3Array()
	if near:
		for m in indices:
			faces.append(verts[m])
		for m in bank_i:
			bank_faces.append(bank[m])
	return {icy = icy, hot = hot, worn = r.get("worn", false), verts = verts, normals = normals, uvs = uvs, indices = indices, faces = faces,
		bank = bank, bank_normals = bank_n, bank_indices = bank_i, bank_faces = bank_faces}


## Two triangles across a quad (a, b this point; c, d the next), wound so they face
## `facing` (clockwise seen from the front, as Godot draws front faces).
static func _quad(v: PackedVector3Array, out: PackedInt32Array, a: int, b: int, c: int, d: int, facing: Vector3) -> void:
	for tri: Array in [[a, b, c], [b, d, c]]:
		var n := (v[tri[1]] - v[tri[0]]).cross(v[tri[2]] - v[tri[0]])
		if n.dot(facing) > 0.0:
			out.append_array([tri[0], tri[2], tri[1]])
		else:
			out.append_array([tri[0], tri[1], tri[2]])


## Reflector posts both sides of a road piece, every 40 m, off the ice.
func _post_spots(piece: Array, origin: Vector2, out: PackedVector3Array) -> void:
	var r: Dictionary = plan.roads[piece[0]]
	if r.ice_from >= 0 and piece[1] >= r.ice_from and piece[2] <= r.ice_to:
		return
	if r.heat_from >= 0 and piece[1] >= r.heat_from and piece[2] <= r.heat_to:
		return
	var pts: PackedVector2Array = r.points
	var hs: PackedFloat32Array = r.heights
	var ls: PackedFloat32Array = r.lift
	var off := plan.tuning.road_width_m / 2.0 + 1.7
	var step := maxi(int(40.0 / plan.tuning.road_step_m), 1)
	for k in range(piece[1], piece[2], step):
		# Keep shelter and ramp approaches clear.
		if k < 4 or k > pts.size() - 5:
			continue
		var dir := (pts[k + 1] - pts[k]).normalized()
		for s: float in [-1.0, 1.0]:
			var p := pts[k] + dir.orthogonal() * s * off - origin
			var bank := plan.embankment(off, ls[k])
			out.append(Vector3(p.x, hs[k] + (0.0 if is_nan(bank) else bank), p.y))


## Cable trays along the left verge of a road that carries them (TowerClues), one span a
## road step, on the shoulder, stretched to reach the next point. Off the ice and heat.
func _cable_spans(piece: Array, origin: Vector2, out: Array[Transform3D]) -> void:
	var r: Dictionary = plan.roads[piece[0]]
	if not r.get("cable", false):
		return
	var pts: PackedVector2Array = r.points
	var hs: PackedFloat32Array = r.heights
	var ls: PackedFloat32Array = r.lift
	var off := plan.tuning.road_width_m / 2.0 + plan.tuning.road_shoulder_m * 0.6
	for k in range(piece[1], piece[2]):
		# Clear of the shelter pad at the start (the ramp road runs right to the gate).
		if k < 4 or (r.b >= 0 and k > pts.size() - 6):
			continue
		if (r.ice_from >= 0 and k >= r.ice_from and k <= r.ice_to) or (r.heat_from >= 0 and k >= r.heat_from and k <= r.heat_to):
			continue
		var a := pts[k] + (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized().orthogonal() * off
		var b := pts[k + 1] + (pts[mini(k + 2, pts.size() - 1)] - pts[k]).normalized().orthogonal() * off
		var ya := hs[k] + _bank_or_ground(off, ls[k])
		var yb := hs[k + 1] + _bank_or_ground(off, ls[k + 1])
		var from := Vector3(a.x - origin.x, ya, a.y - origin.y)
		var to := Vector3(b.x - origin.x, yb, b.y - origin.y)
		var along := to - from
		if along.length() < 1.0:
			continue
		var z := along / 20.0
		var x := Vector3.UP.cross(along).normalized()
		out.append(Transform3D(Basis(x, Vector3.UP, z), from))


func _bank_or_ground(off: float, lift: float) -> float:
	var bank := plan.embankment(off, lift)
	return 0.0 if is_nan(bank) else bank


func _apply_chunk(built: Dictionary) -> void:
	var key: Vector2i = built.key
	var old: Dictionary = _chunks.get(key, {})
	if old.get("node") != null:
		_container_detail.remove_chunk(old.node)
		old.node.queue_free()
	var t := plan.tuning
	var node := Node3D.new()
	node.name = "Chunk_%d_%d" % [key.x, key.y]
	var corner := map_to_world(Vector2(key) * t.chunk_size_m)
	node.position = corner
	var rough := plan.chunk_zone(key) >= RegionPlan.Zone.APPROACH
	# Ground, and hall floors.
	var mesh := ArrayMesh.new()
	for g: Dictionary in built.ground:
		if (g.indices as PackedInt32Array).is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = built.verts
		arrays[Mesh.ARRAY_NORMAL] = built.normals
		arrays[Mesh.ARRAY_INDEX] = g.indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mat: Material = _ground_mats[rough]
		var surface: SurfaceType = ROUGH if rough else DIRT
		if g.kind == RegionPlan.HallKind.FREEZER:
			mat = _freezer_floor_mat
			surface = ICE
		elif g.kind == RegionPlan.HallKind.OVEN:
			mat = _oven_floor_mat
			surface = HOT
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
		if built.near:
			var body := StaticBody3D.new()
			body.name = "GroundBody" if g.kind < 0 else ("FreezerFloor" if g.kind == RegionPlan.HallKind.FREEZER else "OvenFloor")
			body.set_meta(&"surface", surface)
			var shape := ConcavePolygonShape3D.new()
			shape.backface_collision = true
			shape.set_faces(g.faces)
			var col := CollisionShape3D.new()
			col.shape = shape
			body.add_child(col)
			node.add_child(body)
	var view := MeshInstance3D.new()
	view.name = "Ground"
	view.mesh = mesh
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Curvature moves vertices down in the shader; keep culling from dropping them.
	view.extra_cull_margin = 40.0
	node.add_child(view)
	# Roads.
	for rb: Dictionary in built.roads:
		if (rb.verts as PackedVector3Array).size() < 4:
			continue
		var ra := []
		ra.resize(Mesh.ARRAY_MAX)
		ra[Mesh.ARRAY_VERTEX] = rb.verts
		ra[Mesh.ARRAY_NORMAL] = rb.normals
		ra[Mesh.ARRAY_TEX_UV] = rb.uvs
		ra[Mesh.ARRAY_INDEX] = rb.indices
		var rm := ArrayMesh.new()
		rm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ra)
		rm.surface_set_material(0, _ice_mat if rb.icy else (_hot_mat if rb.hot else (_worn_mat if rb.worn else _road_mat)))
		if not (rb.bank_indices as PackedInt32Array).is_empty():
			var ba := []
			ba.resize(Mesh.ARRAY_MAX)
			ba[Mesh.ARRAY_VERTEX] = rb.bank
			ba[Mesh.ARRAY_NORMAL] = rb.bank_normals
			ba[Mesh.ARRAY_INDEX] = rb.bank_indices
			rm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ba)
			rm.surface_set_material(1, _bank_mat)
		var rv := MeshInstance3D.new()
		rv.mesh = rm
		rv.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rv.extra_cull_margin = 40.0
		if built.near:
			var body := StaticBody3D.new()
			body.name = "Ice" if rb.icy else ("HotRoad" if rb.hot else "Road")
			body.set_meta(&"surface", ICE if rb.icy else (HOT if rb.hot else ROAD))
			var shape := ConcavePolygonShape3D.new()
			shape.backface_collision = true
			shape.set_faces(rb.faces)
			var col := CollisionShape3D.new()
			col.shape = shape
			body.add_child(col)
			body.add_child(rv)
			node.add_child(body)
			if not (rb.bank_faces as PackedVector3Array).is_empty():
				# The embankment is gravel and earth: drivable, but not tarmac.
				var bank_body := StaticBody3D.new()
				bank_body.name = "Embankment"
				bank_body.set_meta(&"surface", DIRT)
				var bank_shape := ConcavePolygonShape3D.new()
				bank_shape.backface_collision = true
				bank_shape.set_faces(rb.bank_faces)
				var bank_col := CollisionShape3D.new()
				bank_col.shape = bank_shape
				bank_body.add_child(bank_col)
				node.add_child(bank_body)
		else:
			node.add_child(rv)
	# Posts.
	var posts: PackedVector3Array = built.posts
	if not posts.is_empty():
		for pair in [[_post_mesh, 0.5], [_cap_mesh, 1.1]]:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = pair[0]
			mm.instance_count = posts.size()
			for i in posts.size():
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, posts[i] + Vector3.UP * pair[1]))
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.add_child(mmi)
	var cables: Array[Transform3D] = built.cables
	if not cables.is_empty():
		var cm := MultiMesh.new()
		cm.transform_format = MultiMesh.TRANSFORM_3D
		cm.mesh = PropLibrary.mesh("ClueCableSpan")
		cm.instance_count = cables.size()
		for i in cables.size():
			cm.set_instance_transform(i, cables[i])
		var cmi := MultiMeshInstance3D.new()
		cmi.name = "Cables"
		cmi.multimesh = cm
		cmi.extra_cull_margin = 40.0
		cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Thin: not worth drawing past where a 0.7 m tray is a pixel or two.
		cmi.visibility_range_end = 1400.0
		node.add_child(cmi)
	_apply_yard(node, built.yard, built.near)
	if not (built.dressing as Dictionary).is_empty():
		_apply_dressing(node, built.dressing)
	_chunk_root.add_child(node)
	_chunks[key] = {lod = built.cell, node = node, pending = 0.0}


## A chunk's yard: stacks, sheds and tanks as MultiMeshes, rails, solid bodies near the
## rover (rails included), the gantry robots and crossing signals. Near the rover the containers' detailed model comes from
## the ContainerDetail pool; tanks and shed fittings switch to lighter models (or none)
## by distance, a tile of the chunk at a time.
func _apply_yard(node: Node3D, yard: Dictionary, near: bool) -> void:
	var boxes: PackedFloat32Array = yard.boxes
	if not boxes.is_empty():
		if near:
			_yard_tiles(node, "Boxes", ContainerYard.part_mesh("container_far"), boxes, 0.0, CONTAINER_LIGHT_M)
			_yard_tiles(node, "BoxesFar", ContainerYard.part_mesh("container_box"), boxes, CONTAINER_LIGHT_M, 0.0)
			_container_detail.add_chunk(node, boxes)
		else:
			_yard_mmi(node, "BoxesFar", ContainerYard.part_mesh("container_box"), boxes, false)
	var tanks: PackedFloat32Array = yard.tanks
	if not tanks.is_empty():
		if near:
			_yard_tiles(node, "Tanks", ContainerYard.part_mesh("tank"), tanks, 0.0, TANK_DETAIL_M)
			_yard_tiles(node, "TanksFar", ContainerYard.part_mesh("tank_far"), tanks, TANK_DETAIL_M, 0.0)
		else:
			_yard_mmi(node, "TanksFar", ContainerYard.part_mesh("tank_far"), tanks, false)
	for part: String in yard.parts:
		var buf: PackedFloat32Array = yard.parts[part]
		if part in SMALL_PARTS:
			if near:
				_yard_tiles(node, part.capitalize(), ContainerYard.part_mesh(part), buf, 0.0, FITTINGS_M)
		else:
			_yard_mmi(node, part.capitalize(), ContainerYard.part_mesh(part), buf, near)
	var panels: PackedFloat32Array = yard.panels
	if not panels.is_empty():
		_yard_mmi(node, "Panels", PropLibrary.box("w_concrete", {seam_across = 2.0, streak_amount = 0.0}), panels, false)
	for part in [["rails", "CraneRail"], ["beds", "RailBed"]]:
		var buf: PackedFloat32Array = yard[part[0]]
		if not buf.is_empty():
			_yard_mmi(node, (part[0] as String).capitalize(), PropLibrary.mesh(part[1]), buf, false)
	if near and not (yard.colliders as Array).is_empty():
		var body := StaticBody3D.new()
		body.name = "Yard"
		for c: Array in yard.colliders:
			var shape: Shape3D
			if c[2]:
				var cyl := CylinderShape3D.new()
				cyl.radius = c[1].x
				cyl.height = c[1].y
				shape = cyl
			else:
				var box := BoxShape3D.new()
				box.size = c[1]
				shape = box
			var owner_id := body.create_shape_owner(body)
			body.shape_owner_add_shape(owner_id, shape)
			body.shape_owner_set_transform(owner_id, c[0])
		node.add_child(body)
	var robots: Array[YardRobot] = []
	for r: Dictionary in yard.robots:
		var robot := YardRobot.new()
		robot.data = r
		node.add_child(robot)
		robots.append(robot)
	if near:
		for sig: Dictionary in yard.signals:
			var signal_node := RailSignal.new()
			signal_node.data = sig
			if sig.robot >= 0:
				signal_node.robot = robots[sig.robot]
			node.add_child(signal_node)


## A near chunk's work sites (SiteDressing): the equipment as MultiMeshes, its colliders,
## a light under each light mast, and the robots.
func _apply_dressing(node: Node3D, dressing: Dictionary) -> void:
	for piece: String in dressing.pieces:
		var mmi := _yard_mmi(node, piece, PropLibrary.mesh(piece), dressing.pieces[piece], true)
		mmi.visibility_range_end = SITE_TALL_M if piece in SiteDressing.TALL else SITE_M
		mmi.visibility_range_end_margin = 40.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	if not (dressing.colliders as Array).is_empty():
		var body := StaticBody3D.new()
		body.name = "SiteBodies"
		for c: Array in dressing.colliders:
			var box := BoxShape3D.new()
			box.size = c[1]
			var owner_id := body.create_shape_owner(body)
			body.shape_owner_add_shape(owner_id, box)
			body.shape_owner_set_transform(owner_id, c[0])
		node.add_child(body)
	for xf: Transform3D in dressing.lamps:
		var lamp := SpotLight3D.new()
		lamp.name = "MastLight"
		lamp.transform = xf
		lamp.light_color = Color(0.85, 0.92, 1.0)
		lamp.light_energy = 6.0
		lamp.spot_range = 40.0
		lamp.spot_angle = 50.0
		lamp.spot_attenuation = 0.8
		lamp.shadow_enabled = false
		lamp.light_volumetric_fog_energy = 0.6
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 350.0
		lamp.distance_fade_length = 80.0
		node.add_child(lamp)
	for w: Dictionary in dressing.walkers:
		var walker := Walker.new()
		walker.data = w
		node.add_child(walker)


func _yard_mmi(node: Node3D, n: String, mesh: Mesh, buf: PackedFloat32Array, shadows: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = buf.size() / 16
	mm.buffer = buf
	var mmi := MultiMeshInstance3D.new()
	mmi.name = n
	mmi.multimesh = mm
	mmi.extra_cull_margin = 40.0
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(mmi)
	return mmi


## Split a buffer into square tiles of the chunk, each its own MultiMesh shown only
## between `from_m` and `to_m` (0 = no limit) from the camera, so a light and a detailed
## model can swap a tile at a time.
func _yard_tiles(node: Node3D, n: String, mesh: Mesh, buf: PackedFloat32Array, from_m: float, to_m: float) -> void:
	var tiles := yard_tiles(buf)
	for key: Vector2i in tiles:
		var mmi := _yard_mmi(node, "%s_%d_%d" % [n, key.x, key.y], mesh, tiles[key], from_m == 0.0)
		mmi.visibility_range_begin = from_m
		mmi.visibility_range_end = to_m
		mmi.visibility_range_begin_margin = 30.0 if from_m > 0.0 else 0.0
		mmi.visibility_range_end_margin = 30.0 if to_m > 0.0 else 0.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED


## A MultiMesh buffer (16 floats an instance) split by YARD_TILE square, keyed by tile.
## Each tile's instances are gathered as indices first: a PackedFloat32Array taken out of
## a Dictionary is a copy, so appending to it there would leave every tile empty.
static func yard_tiles(buf: PackedFloat32Array) -> Dictionary:
	var groups := {}
	for i in range(0, buf.size(), 16):
		var key := Vector2i(floori(buf[i + 3] / YARD_TILE), floori(buf[i + 11] / YARD_TILE))
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(i)
	var tiles := {}
	for key: Vector2i in groups:
		var starts: Array = groups[key]
		var out := PackedFloat32Array()
		out.resize(starts.size() * 16)
		var k := 0
		for i: int in starts:
			for f in 16:
				out[k + f] = buf[i + f]
			k += 16
		tiles[key] = out
	return tiles


func _make_materials() -> void:
	for rough: bool in [false, true]:
		var m := ShaderMaterial.new()
		m.shader = preload("res://art/environment/region_ground.gdshader")
		m.set_shader_parameter(&"roughness_mix", 1.0 if rough else 0.0)
		_ground_mats[rough] = m
	_road_mat = ShaderMaterial.new()
	_road_mat.shader = preload("res://art/environment/road_wet.gdshader")
	_worn_mat = ShaderMaterial.new()
	_worn_mat.shader = preload("res://art/environment/road_wet.gdshader")
	_worn_mat.set_shader_parameter(&"ruts", 1.0)
	_ice_mat = ShaderMaterial.new()
	_ice_mat.shader = preload("res://art/environment/road_wet.gdshader")
	_ice_mat.set_shader_parameter(&"tar_color", Color("cfe9f5"))
	_ice_mat.set_shader_parameter(&"wet_color", Color("a9cfe0"))
	_ice_mat.set_shader_parameter(&"dry_roughness", 0.1)
	_ice_mat.set_shader_parameter(&"puddle_amount", 0.7)
	_ice_mat.set_shader_parameter(&"frost", 1.0)
	_ice_mat.set_shader_parameter(&"ripples", 0.0)
	_hot_mat = ShaderMaterial.new()
	_hot_mat.shader = preload("res://art/environment/road_wet.gdshader")
	_hot_mat.set_shader_parameter(&"tar_color", Color("3a2620"))
	_hot_mat.set_shader_parameter(&"wet_color", Color("5a2a18"))
	_hot_mat.set_shader_parameter(&"puddle_amount", 0.0)
	_hot_mat.set_shader_parameter(&"heat", 1.0)
	_hot_mat.set_shader_parameter(&"ripples", 0.0)
	_freezer_floor_mat = ShaderMaterial.new()
	_freezer_floor_mat.shader = preload("res://art/environment/hall_floor.gdshader")
	_oven_floor_mat = ShaderMaterial.new()
	_oven_floor_mat.shader = preload("res://art/environment/hall_floor.gdshader")
	_oven_floor_mat.set_shader_parameter(&"oven", true)
	# Embankments: compacted grey gravel, a shade lighter than the soil so the raised
	# roads read from a distance.
	_bank_mat = ShaderMaterial.new()
	_bank_mat.shader = preload("res://art/environment/region_ground.gdshader")
	_bank_mat.set_shader_parameter(&"base_color", Color(0.36, 0.34, 0.37))
	_bank_mat.set_shader_parameter(&"dark_color", Color(0.25, 0.23, 0.26))
	_bank_mat.set_shader_parameter(&"moss_color", Color(0.33, 0.31, 0.3))
	var post_mat := ShaderMaterial.new()
	post_mat.shader = preload("res://art/environment/region_prop.gdshader")
	var cap_mat := ShaderMaterial.new()
	cap_mat.shader = preload("res://art/environment/region_prop.gdshader")
	cap_mat.set_shader_parameter(&"albedo", Color("ffa64d"))
	cap_mat.set_shader_parameter(&"emission", Color("ffa64d"))
	cap_mat.set_shader_parameter(&"emission_energy", 5.0)
	_post_mesh = BoxMesh.new()
	_post_mesh.size = Vector3(0.18, 1.0, 0.18)
	_post_mesh.material = post_mat
	_cap_mesh = BoxMesh.new()
	_cap_mesh.size = Vector3(0.2, 0.22, 0.2)
	_cap_mesh.material = cap_mat


# Shelters, depots, towers ------------------------------------------------------------

func _update_props(here: Vector2) -> void:
	var t := plan.tuning
	var keep := t.props_m + 600.0
	for i in plan.shelters.size():
		var s: Dictionary = plan.shelters[i]
		var d := here.distance_to(s.pos)
		if d < t.props_m and not _shelters.has(i):
			_spawn_shelter(i)
		elif d > keep and _shelters.has(i) and not _is_goal(_shelters[i]):
			_shelter_state[i] = {visited = _shelters[i].visited}
			_drop(_shelters[i])
			_shelters.erase(i)
	for i in plan.depots.size():
		var dp: Dictionary = plan.depots[i]
		var d := here.distance_to(dp.pos)
		if d < t.props_m and not _depots.has(i):
			_spawn_depot(i)
		elif d > keep and _depots.has(i):
			_drop(_depots[i])
			_depots.erase(i)
	for i in plan.convoys.size():
		var cv: Dictionary = plan.convoys[i]
		var d := here.distance_to(cv.pos)
		if d < t.props_m and not _convoys.has(i):
			_spawn_convoy(i)
		elif d > keep and _convoys.has(i):
			_drop(_convoys[i])
			_convoys.erase(i)
	# Caches are small: they stream in much closer.
	var cache_m := minf(t.props_m, 1500.0)
	for i in plan.caches.size():
		var d := here.distance_to(plan.caches[i].pos)
		if d < cache_m and not _caches.has(i):
			_spawn_cache(i)
		elif d > cache_m + 400.0 and _caches.has(i):
			_drop(_caches[i])
			_caches.erase(i)
	for i in plan.halls.size():
		var h: Dictionary = plan.halls[i]
		var q := RegionPlan.hall_local(h, here)
		var half: Vector2 = h.half
		var d := Vector2(maxf(absf(q.x) - half.x, 0.0), maxf(absf(q.y) - half.y, 0.0)).length()
		if d < t.props_m and not _halls.has(i):
			_spawn_hall(i)
		elif d > keep and _halls.has(i):
			_halls[i].queue_free()
			_halls.erase(i)
	for i in plan.towers.size():
		var tw: Dictionary = plan.towers[i]
		var d := here.distance_to(tw.pos)
		if d < t.tower_view_m and not _towers.has(i):
			_spawn_tower(i)
		elif d > t.tower_view_m + 800.0 and _towers.has(i):
			_drop(_towers[i])
			_towers.erase(i)


## The HUD's goal stays in the world however far away it is, so the readout keeps working.
func _is_goal(node: Node3D) -> bool:
	var hud := get_tree().get_first_node_in_group(&"hud") as Hud
	return hud != null and hud.goal() == node


func _spawn_shelter(i: int) -> void:
	var s: Dictionary = plan.shelters[i]
	var node := Shelter.new()
	node.name = "Shelter_%d" % i
	node.label = s.label
	node.free_fuel = true
	var state: Dictionary = _shelter_state.get(i, {})
	node.visited = state.get("visited", false)
	if not node.visited:
		node.pantry_rations = 1
		node.pantry_repair_kits = 1 if i == plan.start_shelter else 0
	# Door toward its first road.
	var facing := Vector3.FORWARD
	if not (s.links as Array).is_empty():
		var r: Dictionary = plan.roads[s.links[0]]
		var pts: PackedVector2Array = r.points
		var toward: Vector2 = pts[mini(6, pts.size() - 1)] if r.a == i else pts[maxi(pts.size() - 7, 0)]
		var dir: Vector2 = (toward - s.pos).normalized()
		facing = Vector3(dir.x, 0.0, dir.y)
	node.transform = Transform3D(Basis.looking_at(-facing, Vector3.UP), map_to_world(s.pos, s.height))
	var marks: Array = s.get("manifest", [])
	if not marks.is_empty():
		var stack := ManifestStack.new()
		stack.name = "Manifest"
		for ti: int in marks:
			stack.marks.append(plan.towers[ti].mark)
		# Beside the door, out on the forecourt, stencils toward the road.
		stack.position = Vector3(12.5, 0.0, 6.0)
		stack.rotation.y = -0.25
		node.add_child(stack)
	_add_prop(node, s.pos, s.height)
	_shelters[i] = node


func _spawn_depot(i: int) -> void:
	var dp: Dictionary = plan.depots[i]
	var node := FuelDepot.new()
	node.name = "Depot_%d" % i
	node.record = dp
	node.pump_rate_lps = plan.tuning.pump_rate_lps
	node.remote = dp.get("remote", false)
	# Pump side (+x) toward the road it serves (a remote depot's faces a seeded way).
	var to_road := Vector2.RIGHT.rotated(float(hash([plan.seed_int, i]) % 3600) * TAU / 3600.0)
	if dp.road >= 0:
		var r: Dictionary = plan.roads[dp.road]
		var nearest := _nearest_on(r.points, dp.pos)
		to_road = (nearest - dp.pos).normalized()
	var x := Vector3(to_road.x, 0.0, to_road.y)
	var basis := Basis(x, Vector3.UP, x.cross(Vector3.UP))
	node.transform = Transform3D(basis, map_to_world(dp.pos, dp.height))
	_add_prop(node, dp.pos, dp.height)
	_depots[i] = node


func _spawn_convoy(i: int) -> void:
	var cv: Dictionary = plan.convoys[i]
	var node := ConvoyWreck.new()
	node.name = "Convoy_%d" % i
	node.record = cv
	var dir: Vector2 = cv.dir
	var z := Vector3(dir.x, 0.0, dir.y)
	node.transform = Transform3D(Basis(Vector3.UP.cross(z).normalized(), Vector3.UP, z), map_to_world(cv.pos, cv.height))
	_add_prop(node, cv.pos, cv.height)
	_convoys[i] = node


func convoy_count() -> int:
	return _convoys.size()


func _spawn_cache(i: int) -> void:
	var c: Dictionary = plan.caches[i]
	var node := SalvageCache.new()
	node.name = "Cache_%d" % i
	node.record = c
	node.rotation.y = float(hash([plan.seed_int, i, "cache"]) % 3600) * TAU / 3600.0
	node.position = map_to_world(c.pos, c.height)
	_add_prop(node, c.pos, c.height)
	_caches[i] = node


## The streamed-in node for cache i, or null.
func cache_node(index: int) -> SalvageCache:
	return _caches.get(index)


## Halls bend with the planet in their shaders (they're too long to sink as one piece),
## so they go straight under the prop root without a curvature entry.
func _spawn_hall(i: int) -> void:
	var h: Dictionary = plan.halls[i]
	var node := IndustrialHall.new()
	node.plan = plan
	node.index = i
	node.hall = h
	var axis: Vector2 = h.axis
	var x := Vector3(axis.x, 0.0, axis.y)
	var z := Vector3(-axis.y, 0.0, axis.x)
	node.transform = Transform3D(Basis(x, Vector3.UP, z), map_to_world(h.centre, h.floor))
	_prop_root.add_child(node)
	_halls[i] = node


func hall_node(index: int) -> IndustrialHall:
	return _halls.get(index)


## Every tower stands in the world as a light 3D model all the time (shown only beyond
## TowerModel.SWAP_M); the detailed TowerSite takes over near it.
func _spawn_far_towers() -> void:
	for i in plan.towers.size():
		var tw: Dictionary = plan.towers[i]
		var node := TowerModel.build(plan.tuning.tower_radius_m, 0.0, 0, plan.tuning.roof_height_m, null,
			_tower_turn(i), true)
		node.name = "TowerFar_%d" % i
		node.position = map_to_world(tw.pos, tw.height)
		_add_prop(node, tw.pos, tw.height)


## The sky's turn for tower i: toward its nearest neighbour.
func _tower_turn(i: int) -> float:
	var others: Array = []
	for tw: Dictionary in plan.towers:
		others.append(tw.pos)
	return TowerModel.turn_toward(plan.towers[i].pos, others)


func _spawn_tower(i: int) -> void:
	var tw: Dictionary = plan.towers[i]
	var node := TowerSite.new()
	node.name = "Tower_%d" % i
	node.tower_name = tw.name
	node.radius_m = plan.tuning.tower_radius_m
	node.model_height_m = plan.tuning.tower_model_height_m
	node.roof_height_m = plan.tuning.roof_height_m
	node.turn = _tower_turn(i)
	node.is_true = tw.is_true
	node.mark = tw.get("mark", 0)
	node.ramp_state = tw.get("ramp_state", "open" if tw.is_true else "sealed")
	node.cabled = plan.roads.any(func(r): return r.b < 0 and r.get("tower", -1) == i and r.get("cable", false))
	var ramp: Vector2 = tw.ramp - tw.pos
	node.ramp_offset = Vector3(ramp.x, tw.ramp_height - tw.height, ramp.y)
	node.position = map_to_world(tw.pos, tw.height)
	_add_prop(node, tw.pos, tw.height)
	_towers[i] = node
	if node.goal and _flow:
		_flow.add_goal(node.goal)


func _add_prop(node: Node3D, at: Vector2, h: float) -> void:
	_prop_root.add_child(node)
	_props.append([node, at, h])
	_curve_prop(_props[-1], rover_map() if rover else at)


func _drop(node: Node3D) -> void:
	for k in range(_props.size() - 1, -1, -1):
		if _props[k][0] == node:
			_props.remove_at(k)
	node.queue_free()


func _nearest_on(pts: PackedVector2Array, p: Vector2) -> Vector2:
	var best := pts[0]
	for q in pts:
		if q.distance_squared_to(p) < best.distance_squared_to(p):
			best = q
	return best


# Curvature and sky -------------------------------------------------------------------

func _update_curvature(here: Vector2) -> void:
	for prop: Array in _props:
		_curve_prop(prop, here)


## Sink a node below the flat world by the planet's curve, seen from `here`. Nearby props
## stay put (under 2 cm of drop within 300 m), so nothing the rover touches moves.
func _curve_prop(prop: Array, here: Vector2) -> void:
	var node: Node3D = prop[0]
	if not is_instance_valid(node):
		return
	var d: float = here.distance_to(prop[1])
	var drop := 0.0 if d < 300.0 else d * d / (2.0 * plan.tuning.planet_radius_m)
	var y: float = prop[2] - drop
	if absf(node.position.y - y) > 0.01:
		node.position.y = y


func _update_sky() -> void:
	if _sky == null:
		return
	var here := rover_map()
	var nearest := plan.nearest_tower(here)
	var tw: Dictionary = plan.towers[nearest]
	var d: float = here.distance_to(tw.pos)
	_sky.set_shader_parameter(&"tower_position", map_to_world(tw.pos, tw.height - d * d / (2.0 * plan.tuning.planet_radius_m)))
	_sky.set_shader_parameter(&"tower_radius", plan.tuning.tower_radius_m)
	_sky.set_shader_parameter(&"tower_spread", clampf(4500.0 / maxf(d, 1.0), 0.05, 1.0))
	_sky.set_shader_parameter(&"roof_height", plan.tuning.roof_height_m)
	_sky.set_shader_parameter(&"draw_trunks", false)
	var others: Array[Vector4] = []
	for i in plan.towers.size():
		if i == nearest:
			continue
		var w := map_to_world(plan.towers[i].pos)
		others.append(Vector4(w.x, w.z, plan.tuning.tower_radius_m, 0.0))
	while others.size() < 7:
		others.append(Vector4.ZERO)
	_sky.set_shader_parameter(&"far_tower_count", plan.towers.size() - 1)
	# Heavy roof beams join each tower top to its neighbours.
	_sky.set_shader_parameter(&"link_distance", plan.tuning.s(plan.tuning.tower_spacing_m) * 1.45)
	_sky.set_shader_parameter(&"far_towers", PackedVector4Array(others))
	# Roof lamps: the clue line toward the true tower.
	var true_w := map_to_world(plan.towers[plan.true_tower].pos)
	_sky.set_shader_parameter(&"clue_lamps", true)
	_sky.set_shader_parameter(&"clue_tower", Vector2(true_w.x, true_w.z))
	_sky.set_shader_parameter(&"lamp_alive", plan.tuning.roof_lamp_alive)
