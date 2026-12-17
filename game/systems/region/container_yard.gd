class_name ContainerYard
extends RefCounted
## Grey-box storage filling the land between the roads and halls of a generated region.
## Each terrain chunk is one yard, of one kind picked from the seed:
## - CONTAINERS: endless rows of shipping containers five times the size of a real 40 ft
##   box (61 x 13 x 12 m), stacked one to four high in bays. Every bay is edged by a pair
##   of giant rails; some bays have a gantry robot rolling up and down them.
## - WAREHOUSES: long sheds in rows.
## - TANKS: a farm of squat storage tanks.
## - EMPTY: bare hardstand.
## Nothing stands within `yard_clearance_m` of a road, a shelter or depot pad, a hall or a
## tower's foundation. Rails stop at pads, halls and towers but run on across roads, and
## the robots cross the roads with them. Rails are solid (the rover can't hop them) except
## at level crossings: where a rail meets a road's embankment it rises in short pieces
## until its head is flush with the deck, under a crossing panel, with signals either side
## that flash while the bay's robot is near.
## layout() only reads the plan, so it runs on the chunk builder threads. Positions are
## relative to the chunk's south-west corner, like the chunk's ground mesh.

enum Kind { CONTAINERS, WAREHOUSES, TANKS, EMPTY }
const KIND_NAMES := ["container yard", "warehouses", "tank farm", "hardstand"]

## A real 40 ft container: length, height, width.
const STANDARD := Vector3(12.19, 2.59, 2.44)
## Blocked-ground grid spacing inside a chunk.
const GRID := 8.0
## Space kept clear round the chunk's edge (an aisle between neighbouring yards).
const EDGE := 24.0
## Container bay: rows across a bay, gap between rows and between boxes in a row, and
## boxes in a run before a cross aisle.
const ROWS := 5
const ROW_GAP := 1.4
const BOX_GAP := 3.0
const RUN := 4
const CROSS_AISLE := 24.0
## Rail centre lines sit this far outside a bay's outer rows; lanes between bays.
const RAIL_MARGIN := 7.6
const LANE := 12.0
const RAIL_PIECE := 32.0
const ROBOT_STEP := 16.0
## Rail pieces near a road are cut this short, so they can follow the embankment.
const CROSSING_PIECE := 4.0
## Height of the rail head above its bed's ground, and the rail's width (for collision).
const RAIL_TOP := 0.9
const RAIL_WIDTH := 1.6
## Rail collision stands taller than the rail head: the rover's ray-cast wheels would
## otherwise hop a step nearly twice their radius and the hull clears it. This stops the
## bumper at the rail, as a real 0.5 m wheel against a 0.9 m step would.
const RAIL_BLOCK := 1.8
## Crossing panels are this wide across the rail; signals stand this far outside it.
const PANEL_WIDTH := 8.5
const SIGNAL_OUT := 6.0
## Paint colours, one picked per box.
const TINTS := PropLibrary.CONTAINER_TINTS
## Size of the Container model the boxes are drawn with (PropLibrary).
const MODEL := Vector3(60.95, 12.95, 12.2)


## What one chunk's yard holds. Buffers are MultiMesh buffers (TRANSFORM_3D with custom
## data: 16 floats an instance; custom rgb is a paint tint, a a wear amount):
## - boxes: containers. Near the rover one instance per box, sized like PropLibrary's
##   60.95 x 12.95 x 12.2 Container; further out one instance per stack (stretched up).
## - tanks: storage tanks, PropLibrary's Tank (r 25, h 34) scaled to each one.
## - parts: everything else, by part name (see part_mesh()): sheds and their docks,
##   roofs, vents and downpipes.
## - rails, beds: one 32 m (or shorter, near crossings) piece each of crane rail and bed.
## - panels: crossing decks (unit boxes).
## Colliders are [Transform3D, Vector3 size, is_cylinder]; robots are dictionaries for
## YardRobot; signals are {pos: Vector3, face: Vector3 (toward the road), u, robot
## (index into robots, or -1)} for RailSignal.
static func layout(plan: RegionPlan, key: Vector2i, heights: PackedFloat32Array, cell: float, near: bool) -> Dictionary:
	var t := plan.tuning
	var c := t.chunk_size_m
	var out := {kind = Kind.EMPTY, boxes = PackedFloat32Array(), tanks = PackedFloat32Array(),
		rails = PackedFloat32Array(), beds = PackedFloat32Array(), panels = PackedFloat32Array(),
		parts = {}, colliders = [], robots = [], signals = []}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_int, key.x, key.y, "yard"])
	var roll := rng.randf()
	var kind := Kind.EMPTY
	if roll < t.container_yard_chance:
		kind = Kind.CONTAINERS
	elif roll < t.container_yard_chance + t.warehouse_chance:
		kind = Kind.WAREHOUSES
	elif roll < t.container_yard_chance + t.warehouse_chance + t.tank_farm_chance:
		kind = Kind.TANKS
	out.kind = kind
	if kind == Kind.EMPTY:
		return out
	var yard := {plan = plan, key = key, heights = heights, cell = cell, n = int(round(c / cell)),
		along_x = rng.randf() < 0.5, size = c}
	_block(yard)
	# Roadside work sites (SiteDressing) keep their ground.
	for site: Dictionary in SiteDressing.sites(plan, key):
		_mark_capsule(yard.hard, yard.cells, site.pos, site.pos, site.radius + 8.0)
	match kind:
		Kind.CONTAINERS:
			_containers(yard, rng, near, out)
		Kind.WAREHOUSES:
			_warehouses(yard, rng, out)
		Kind.TANKS:
			_tanks(yard, rng, out)
	return out


## The yard kind of a chunk, without laying it out (same pick as layout()).
static func kind_of(plan: RegionPlan, key: Vector2i) -> Kind:
	var t := plan.tuning
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_int, key.x, key.y, "yard"])
	var roll := rng.randf()
	if roll < t.container_yard_chance:
		return Kind.CONTAINERS
	if roll < t.container_yard_chance + t.warehouse_chance:
		return Kind.WAREHOUSES
	if roll < t.container_yard_chance + t.warehouse_chance + t.tank_farm_chance:
		return Kind.TANKS
	return Kind.EMPTY


static func container_size(t: RegionTuning) -> Vector3:
	return STANDARD * t.container_scale


# Blocked ground ----------------------------------------------------------------------

## Two grids over the chunk: `hard` (pads, halls, towers, convoy trucks: nothing at all,
## not even rails)
## and `road` (near a road: no stacks, but rails and robots may cross).
static func _block(yard: Dictionary) -> void:
	var plan: RegionPlan = yard.plan
	var t := plan.tuning
	var key: Vector2i = yard.key
	var cells := int(ceil(yard.size / GRID))
	var origin := Vector2(key) * t.chunk_size_m
	var hard := PackedByteArray()
	hard.resize(cells * cells)
	var road := PackedByteArray()
	road.resize(cells * cells)
	var slack := GRID * 0.71
	# Roads.
	var reach := t.road_width_m / 2.0 + t.yard_clearance_m + slack
	var segs: PackedInt32Array = plan.chunk_segments.get(key, PackedInt32Array())
	for k in range(0, segs.size(), 2):
		var pts: PackedVector2Array = plan.roads[segs[k]].points
		var a := pts[segs[k + 1]] - origin
		var b := pts[segs[k + 1] + 1] - origin
		_mark_capsule(road, cells, a, b, reach)
	# Pads (shelters, ramps, depots).
	for pi: int in plan.chunk_pads.get(key, []):
		var pad: Dictionary = plan.pads[pi]
		var p: Vector2 = pad.pos - origin
		_mark_capsule(hard, cells, p, p, pad.radius + t.yard_clearance_m + 10.0 + slack)
	# Abandoned convoy trucks (TowerClues): no rails or stacks through them.
	var area := Rect2(origin, Vector2(yard.size, yard.size)).grow(20.0)
	for cv in plan.convoys:
		if area.has_point(cv.pos):
			var p: Vector2 = cv.pos - origin
			var d: Vector2 = cv.dir
			_mark_capsule(hard, cells, p - d * 6.5, p + d * 6.5, 4.0 + slack)
	# Towers.
	var keep := TowerModel.dome_radius(t.tower_radius_m) + 150.0
	for tw in plan.towers:
		var p: Vector2 = tw.pos - origin
		if p.distance_to(Vector2(yard.size, yard.size) * 0.5) < keep + yard.size:
			_mark_capsule(hard, cells, p, p, keep + slack)
	# Halls (walls plus a margin).
	if plan.chunk_halls.has(key):
		for j in cells:
			for i in cells:
				var p := origin + (Vector2(i, j) + Vector2(0.5, 0.5)) * GRID
				if plan.hall_in_chunk(key, p, 40.0 + slack) >= 0:
					hard[j * cells + i] = 1
	yard.cells = cells
	yard.hard = hard
	yard.road = road


static func _mark_capsule(grid: PackedByteArray, cells: int, a: Vector2, b: Vector2, r: float) -> void:
	var lo := (Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(r, r)) / GRID
	var hi := (Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(r, r)) / GRID
	var ab := b - a
	var len2 := maxf(ab.length_squared(), 1e-6)
	for j in range(maxi(0, floori(lo.y)), mini(cells - 1, floori(hi.y)) + 1):
		for i in range(maxi(0, floori(lo.x)), mini(cells - 1, floori(hi.x)) + 1):
			var p := (Vector2(i, j) + Vector2(0.5, 0.5)) * GRID
			var tt := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
			if p.distance_to(a + ab * tt) < r:
				grid[j * cells + i] = 1


## Is a chunk-local point on blocked ground? Off the chunk counts as blocked.
static func _blocked(yard: Dictionary, p: Vector2, include_roads: bool) -> bool:
	var i := floori(p.x / GRID)
	var j := floori(p.y / GRID)
	var cells: int = yard.cells
	if i < 0 or j < 0 or i >= cells or j >= cells:
		return true
	var idx := j * cells + i
	return yard.hard[idx] != 0 or (include_roads and yard.road[idx] != 0)


## Is a yard rectangle (centre u,v; size along u and v) clear?
static func _clear(yard: Dictionary, u: float, v: float, su: float, sv: float) -> bool:
	var nu := ceili(su / GRID)
	var nv := ceili(sv / GRID)
	for b in nv + 1:
		for a in nu + 1:
			var p := _xz(yard, u - su * 0.5 + su * a / nu, v - sv * 0.5 + sv * b / nv)
			if _blocked(yard, p, true):
				return false
	return true


# Frames and heights ------------------------------------------------------------------

## Yard (u along the rails, v across) to chunk-local x,z.
static func _xz(yard: Dictionary, u: float, v: float) -> Vector2:
	return Vector2(u, v) if yard.along_x else Vector2(v, u)


## Ground height at a chunk-local x,z, from the chunk's own height grid.
static func _height(yard: Dictionary, p: Vector2) -> float:
	var cell: float = yard.cell
	var n: int = yard.n
	var hs: PackedFloat32Array = yard.heights
	var fx := clampf(p.x / cell, 0.0, n - 0.001)
	var fz := clampf(p.y / cell, 0.0, n - 0.001)
	var i := floori(fx)
	var j := floori(fz)
	var tx := fx - i
	var tz := fz - j
	var w := n + 1
	var h0 := lerpf(hs[j * w + i], hs[j * w + i + 1], tx)
	var h1 := lerpf(hs[(j + 1) * w + i], hs[(j + 1) * w + i + 1], tx)
	return lerpf(h0, h1, tz)


## The yard's u axis as a chunk-local direction.
static func _u_dir(yard: Dictionary) -> Vector3:
	return Vector3.RIGHT if yard.along_x else Vector3.BACK


## Append to a buffer kept in a Dictionary. Passed as an argument it is the stored array
## itself; `(dict[k] as PackedFloat32Array).append_array()` would grow a copy instead.
static func _append(buf: PackedFloat32Array, more: PackedFloat32Array) -> void:
	buf.append_array(more)


static func _push(buf: PackedFloat32Array, xf: Transform3D, col: Color) -> void:
	var b := xf.basis
	buf.append_array([b.x.x, b.y.x, b.z.x, xf.origin.x, b.x.y, b.y.y, b.z.y, xf.origin.y,
		b.x.z, b.y.z, b.z.z, xf.origin.z, col.r, col.g, col.b, col.a])


## A mesh's local x along u, y up, z along v, scaled by `size`, centred at `centre`.
## `flip` turns it end for end (half a turn about y).
static func _box(yard: Dictionary, centre: Vector3, size: Vector3, flip := false) -> Transform3D:
	var f := -1.0 if flip else 1.0
	var bu := _u_dir(yard) * size.x * f
	# Keep the basis right-handed: x along u, z = x cross y.
	var bv := bu.normalized().cross(Vector3.UP) * size.z
	return Transform3D(Basis(bu, Vector3.UP * size.y, bv), centre)


# Containers --------------------------------------------------------------------------

static func _containers(yard: Dictionary, rng: RandomNumberGenerator, near: bool, out: Dictionary) -> void:
	var plan: RegionPlan = yard.plan
	var t := plan.tuning
	var box := container_size(t)
	var bay_w := ROWS * box.z + (ROWS - 1) * ROW_GAP
	var gauge := bay_w + RAIL_MARGIN * 2.0
	var pitch := gauge + LANE
	var span: float = yard.size - EDGE * 2.0
	var bays := int(floor((span + LANE) / pitch))
	var v0: float = EDGE + (span - (bays * pitch - LANE)) * 0.5
	var u_lo := EDGE
	var u_hi: float = yard.size - EDGE
	for bay in bays:
		var rail_a := v0 + bay * pitch
		var centre_v := rail_a + gauge * 0.5
		# Boxes: runs of RUN slots, then a cross aisle.
		var u := u_lo
		var slot := 0
		while u + box.x <= u_hi:
			for row in ROWS:
				var v := rail_a + RAIL_MARGIN + box.z * 0.5 + row * (box.z + ROW_GAP)
				var cu := u + box.x * 0.5
				var roll := rng.randf()
				var stack := 0 if roll < 0.1 else (1 if roll < 0.25 else (2 if roll < 0.5 else (3 if roll < 0.8 else 4)))
				# Draw every box's colour whether or not it's used, so near and far builds of
				# a chunk lay out the same stacks.
				var tints: Array[Color] = []
				for k in 4:
					var c: Color = TINTS[rng.randi() % TINTS.size()]
					c.a = rng.randf()
					tints.append(c)
				var tint := tints[0]
				if stack == 0 or not _clear(yard, cu, v, box.x, box.z):
					continue
				var p := _xz(yard, cu, v)
				var ends := [_xz(yard, u, v), _xz(yard, u + box.x, v), p]
				var base := INF
				for e: Vector2 in ends:
					base = minf(base, _height(yard, e))
				base -= 0.3
				if near:
					for k in stack:
						var col := tints[k]
						var centre := Vector3(p.x, base + box.y * (k + 0.5) + k * 0.1, p.y)
						# Every other box turned end for end, so the doors face both ways.
						var flip := (slot + row + k) % 3 == 0
						_push(out.boxes, _box(yard, centre, (box - Vector3(0.0, 0.05, 0.0)) / MODEL, flip), col)
				else:
					var centre := Vector3(p.x, base + box.y * stack * 0.5, p.y)
					_push(out.boxes, _box(yard, centre, Vector3(box.x, box.y * stack, box.z) / MODEL), tint)
				var sz := Vector3(box.x, box.y * stack + stack * 0.1, box.z)
				out.colliders.append([_box_xf(yard, Vector3(p.x, base + sz.y * 0.5, p.y)), sz, false])
			slot += 1
			u += box.x + BOX_GAP
			if slot % RUN == 0:
				u += CROSS_AISLE - BOX_GAP
		# Rails: both sides of the bay, in pieces that follow the ground, stopping only at
		# pads, halls and towers. The longest clear run is where a robot can work.
		var best := Vector2.ZERO
		var signals: Array = []
		for rail_v: float in [rail_a, rail_a + gauge]:
			var run_from := -1.0
			var ru := u_lo - EDGE * 0.5
			var line := {v = rail_v, outward = -1.0 if rail_v == rail_a else 1.0, deck = false}
			while ru + RAIL_PIECE <= u_hi + EDGE * 0.5:
				var pa := _xz(yard, ru, rail_v)
				var pb := _xz(yard, ru + RAIL_PIECE, rail_v)
				var ok := not _blocked(yard, pa, false) and not _blocked(yard, pb, false)
				if ok:
					_rail_run(yard, ru, line, out, signals)
					if run_from < 0.0:
						run_from = ru
					if ru + RAIL_PIECE - run_from > best.y - best.x and rail_v == rail_a:
						best = Vector2(run_from, ru + RAIL_PIECE)
				else:
					run_from = -1.0
				ru += RAIL_PIECE
		# A robot on this bay?
		var robot := -1
		if rng.randf() < t.robot_chance and best.y - best.x > 200.0:
			robot = out.robots.size()
			_robot(yard, rng, best, centre_v, gauge, out)
		for sig: Dictionary in signals:
			sig.robot = robot
			out.signals.append(sig)


## Box collider transforms carry no scale: the size goes in the shape.
static func _box_xf(yard: Dictionary, centre: Vector3) -> Transform3D:
	var basis := Basis.IDENTITY if yard.along_x else Basis(Vector3.UP, PI * 0.5)
	return Transform3D(basis, centre)


## One RAIL_PIECE of rail starting at yard u. Away from roads it's a single solid piece;
## near one it's cut short to climb the embankment, with a crossing panel and no
## collision where it's up on the road, and signals at each end of the crossing.
static func _rail_run(yard: Dictionary, u: float, line: Dictionary, out: Dictionary, signals: Array) -> void:
	var v: float = line.v
	var a := _xz(yard, u, v)
	var b := _xz(yard, u + RAIL_PIECE, v)
	if not (_near_road(yard, a) or _near_road(yard, b) or _near_road(yard, (a + b) * 0.5)):
		_rail_piece(yard, a, b, out)
		_rail_collider(yard, a, b, _height(yard, a), _height(yard, b), out)
		return
	var steps := int(RAIL_PIECE / CROSSING_PIECE)
	for k in steps:
		var su := u + k * CROSSING_PIECE
		var sa := _xz(yard, su, v)
		var sb := _xz(yard, su + CROSSING_PIECE, v)
		var ta := _track(yard, sa)
		var tb := _track(yard, sb)
		var on_deck := ta.y == 1.0 and tb.y == 1.0
		_rail_piece(yard, sa, sb, out, ta.x, tb.x)
		if on_deck:
			_panel(yard, sa, sb, ta.x, tb.x, out)
		elif ta.y == 0.0 and tb.y == 0.0:
			_rail_collider(yard, sa, sb, ta.x, tb.x, out)
		# Signals where a run of deck starts and ends (one each side of the road).
		if ta.y == 1.0 and tb.y == 1.0 and not line.deck:
			line.deck = true
			_signal(yard, su - 6.0, line, 1.0, signals)
		elif ta.y == 0.0 and tb.y == 0.0 and line.deck:
			line.deck = false
			_signal(yard, su + 2.0, line, -1.0, signals)


## Is a chunk-local point near a road (within the stacks' road clearance)?
static func _near_road(yard: Dictionary, p: Vector2) -> bool:
	var i := floori(p.x / GRID)
	var j := floori(p.y / GRID)
	var cells: int = yard.cells
	if i < 0 or j < 0 or i >= cells or j >= cells:
		return false
	return yard.road[j * cells + i] != 0


## Where the rail's bed sits at a chunk-local point: Vector2(height, 1 if lifted onto a
## road's embankment so its head is flush with the surface, else 0).
static func _track(yard: Dictionary, p: Vector2) -> Vector2:
	var plan: RegionPlan = yard.plan
	var ground := _height(yard, p)
	var top := plan.road_top_at(Vector2(yard.key) * plan.tuning.chunk_size_m + p)
	if is_nan(top):
		return Vector2(ground, 0.0)
	var lifted := top - RAIL_TOP + 0.05
	if lifted > ground:
		return Vector2(lifted, 1.0)
	# On the embankment's lower slope: the rail runs into it at ground level.
	return Vector2(ground, 0.5)


## A piece's frame: x along it, y its up, z across; and its midpoint.
static func _piece_frame(a: Vector2, b: Vector2, ha: float, hb: float) -> Array:
	var pa := Vector3(a.x, ha, a.y)
	var pb := Vector3(b.x, hb, b.y)
	var along := pb - pa
	var x := along.normalized()
	var z := x.cross(Vector3.UP).normalized()
	var y := z.cross(x)
	return [x, y, z, (pa + pb) * 0.5, along.length()]


static func _rail_collider(_yard: Dictionary, a: Vector2, b: Vector2, ha: float, hb: float, out: Dictionary) -> void:
	var f := _piece_frame(a, b, ha, hb)
	var y: Vector3 = f[1]
	out.colliders.append([Transform3D(Basis(f[0], y, f[2]), f[3] + y * (RAIL_BLOCK * 0.5)),
		Vector3(f[4], RAIL_BLOCK, RAIL_WIDTH), false])


## A concrete crossing panel over a lifted rail piece: its top 3 cm above the road, 2 cm
## under the rail head.
static func _panel(_yard: Dictionary, a: Vector2, b: Vector2, ha: float, hb: float, out: Dictionary) -> void:
	var f := _piece_frame(a, b, ha, hb)
	var y: Vector3 = f[1]
	_push(out.panels, Transform3D(Basis(f[0] * (f[4] + 0.05), y * 0.12, f[2] * PANEL_WIDTH),
		f[3] + y * (RAIL_TOP - 0.08)), Color.WHITE)


## A signal beside the rail at yard u, facing the road (`toward` is +1 when the road lies
## ahead in u). Moved back along the rail until it's clear of every road's embankment
## (rails can meet a road at a shallow angle); dropped if it can't be.
static func _signal(yard: Dictionary, u: float, line: Dictionary, toward: float, signals: Array) -> void:
	var plan: RegionPlan = yard.plan
	var corner := Vector2(yard.key) * plan.tuning.chunk_size_m
	var clear := plan.embankment_reach() + 2.0
	for k in 12:
		var p := _xz(yard, u, line.v + line.outward * SIGNAL_OUT)
		if _blocked(yard, p, false):
			return
		if plan.road_distance(corner + p) > clear:
			signals.append({pos = Vector3(p.x, _height(yard, p), p.y), face = _u_dir(yard) * toward, u = u, robot = -1})
			return
		u -= toward * 4.0


static func _rail_piece(yard: Dictionary, a: Vector2, b: Vector2, out: Dictionary, ha := NAN, hb := NAN) -> void:
	if is_nan(ha):
		ha = _height(yard, a)
	if is_nan(hb):
		hb = _height(yard, b)
	var pa := Vector3(a.x, ha, a.y)
	var pb := Vector3(b.x, hb, b.y)
	var along := pb - pa
	var x := along.normalized()
	var z := x.cross(Vector3.UP).normalized()
	var y := z.cross(x)
	var mid := (pa + pb) * 0.5
	# A concrete bed, flush with the ground, and the steel rail on it.
	_push(out.beds, Transform3D(Basis(x * along.length(), y * 0.5, z * 7.0), mid + y * 0.05), Color.WHITE)
	_push(out.rails, Transform3D(Basis(x * along.length(), y * 0.7, z * 1.6), mid + y * 0.55), Color.WHITE)


static func _robot(yard: Dictionary, rng: RandomNumberGenerator, run: Vector2, centre_v: float, gauge: float, out: Dictionary) -> void:
	var plan: RegionPlan = yard.plan
	var from := run.x + 30.0
	var to := run.y - 30.0
	var profile := PackedFloat32Array()
	var u := from
	while u <= to + 0.01:
		# Over a crossing the rails rise onto the road's deck, and the robot with them.
		var ha := _track(yard, _xz(yard, u, centre_v - gauge * 0.5)).x
		var hb := _track(yard, _xz(yard, u, centre_v + gauge * 0.5)).x
		profile.append((ha + hb) * 0.5)
		u += ROBOT_STEP
	out.robots.append({along_x = yard.along_x, u_from = from, u_to = from + (profile.size() - 1) * ROBOT_STEP,
		v = centre_v, gauge = gauge, profile = profile, step = ROBOT_STEP,
		phase = rng.randf() * 1000.0, speed = plan.tuning.robot_speed_mps * rng.randf_range(0.8, 1.2),
		carrying = rng.randf() < 0.6, box = container_size(plan.tuning)})


# Warehouses and tanks ----------------------------------------------------------------

static func _warehouses(yard: Dictionary, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var size := Vector3(rng.randf_range(180.0, 260.0), rng.randf_range(26.0, 40.0), rng.randf_range(70.0, 95.0))
	var lane := 34.0
	var u := EDGE
	while u + size.x <= yard.size - EDGE:
		var v := EDGE
		while v + size.z <= yard.size - EDGE:
			var cu := u + size.x * 0.5
			var cv := v + size.z * 0.5
			if rng.randf() > 0.12 and _clear(yard, cu, cv, size.x, size.z):
				var p := _xz(yard, cu, cv)
				var base := minf(minf(_height(yard, _xz(yard, u, v)), _height(yard, _xz(yard, u + size.x, v + size.z))), _height(yard, p)) - 0.5
				var parts := shed_parts(Vector3(p.x, base, p.y), size, yard.along_x, rng.randf())
				for k: String in parts:
					if not out.parts.has(k):
						out.parts[k] = PackedFloat32Array()
					_append(out.parts[k], parts[k])
				out.colliders.append([_box_xf(yard, Vector3(p.x, base + size.y * 0.5, p.y)), size, false])
			v += size.z + lane
		u += size.x + lane


## One shed's pieces as MultiMesh buffers by part name: clad walls on a concrete plinth,
## a gabled roof with vents along the ridge, loading docks down both long sides, eaves
## and downpipes. `foot` is the centre of its footprint at ground level; `size` is along
## its length (u), up, and across (v). Static so tools can draw one on its own.
static func shed_parts(foot: Vector3, size: Vector3, along_x: bool, roll: float) -> Dictionary:
	var out := {}
	var ux := Vector3.RIGHT if along_x else Vector3.BACK
	var vz := ux.cross(Vector3.UP)  # across the shed, right-handed with ux and up
	var tint: Color = PropLibrary.PALE_TINTS[int(roll * 97.0) % PropLibrary.PALE_TINTS.size()]
	tint.a = roll
	var plain := Color(1, 1, 1, roll)
	var at := func(u: float, y: float, v: float) -> Vector3:
		return foot + ux * u + Vector3.UP * y + vz * v
	var put := func(part: String, centre: Vector3, scale: Vector3, x_dir: Vector3, col: Color) -> void:
		if not out.has(part):
			out[part] = PackedFloat32Array()
		var z_dir := x_dir.cross(Vector3.UP)
		_push(out[part], Transform3D(Basis(x_dir * scale.x, Vector3.UP * scale.y, z_dir * scale.z), centre), col)
	# Walls, plinth, eaves band.
	put.call("shed_wall", at.call(0.0, size.y * 0.5, 0.0), size, ux, tint)
	put.call("plinth", at.call(0.0, 1.6, 0.0), Vector3(size.x + 0.8, 3.2, size.z + 0.8), ux, plain)
	put.call("steel", at.call(0.0, size.y - 0.6, 0.0), Vector3(size.x + 1.2, 1.4, size.z + 1.2), ux, plain)
	# Roof: a low gable along the length, overhanging the eaves.
	var rise := size.z * 0.12
	put.call("shed_roof", at.call(0.0, size.y + 0.1, 0.0), Vector3(size.x + 3.0, rise, size.z + 3.0), ux, plain)
	var vents := int(size.x / 32.0)
	for k in vents:
		var u := -size.x * 0.5 + (k + 0.5) * size.x / vents
		put.call("vent", at.call(u, size.y + rise - 0.6, 0.0), Vector3(1.6, 1.6, 1.6), ux, plain)
	# Docks down both long sides, a gap at each end; every few one is left out.
	var docks := int((size.x - 30.0) / 18.0)
	for side: float in [-1.0, 1.0]:
		var face := vz * side
		for k in docks:
			if (k * 7 + int(roll * 13.0) + int(side)) % 5 == 0:
				continue
			var u := -size.x * 0.5 + 15.0 + (k + 0.5) * (size.x - 30.0) / docks
			# The Dock model faces +Z; turn it so +Z points out of this wall.
			put.call("dock", at.call(u, 0.0, side * size.z * 0.5), Vector3.ONE, face.cross(Vector3.UP) * -1.0, plain)
		# Downpipes at the corners and between the docks.
		for f: float in [-0.5, -0.17, 0.17, 0.5]:
			var u := size.x * f - signf(f) * 0.8
			put.call("downpipe", at.call(u, 0.0, side * (size.z * 0.5 + 0.1)), Vector3(1.0, size.y, 1.0), face.cross(Vector3.UP) * -1.0, plain)
	return out


static var _meshes := {}


## The mesh a yard part is drawn with (shared).
static func part_mesh(part: String) -> Mesh:
	match part:
		"container":
			return PropLibrary.mesh("Container")
		"container_far":
			# Light model: its corrugation is drawn into the normals; stacks get seams.
			return PropLibrary.mesh("ContainerFar", {corrugate = 1.39, seam_up = 12.95})
		"container_box":
			# Lightest: a plain box the container's size, for the far yards.
			var key := "container_box"
			if not _meshes.has(key):
				var b := BoxMesh.new()
				b.size = MODEL - Vector3(0.6, 0.1, 0.5)
				b.material = PropLibrary.material("w_paint", {corrugate = 1.39, seam_up = 12.95,
					obj_top = b.size.y * 0.5, obj_bottom = -b.size.y * 0.5})
				_meshes[key] = b
			return _meshes[key]
		"tank":
			return PropLibrary.mesh("Tank", {seam_up = 2.4})
		"tank_far":
			return PropLibrary.mesh("TankFar", {seam_up = 2.4})
		"shed_wall":
			return PropLibrary.box("w_cladding", {instance_tint = true, seam_across = 12.0, seam_up = 0.0,
				obj_top = 0.5, obj_bottom = -0.5})
		"plinth":
			return PropLibrary.box("w_concrete", {seam_across = 6.0})
		"steel":
			return PropLibrary.box("w_steel", {streak_amount = 0.0})
		"shed_roof":
			return PropLibrary.mesh("ShedRoof")
		"vent":
			return PropLibrary.mesh("Vent")
		"dock":
			return PropLibrary.mesh("Dock")
		"downpipe":
			return PropLibrary.mesh("Downpipe")
	push_error("ContainerYard: no mesh for part %s" % part)
	return BoxMesh.new()


static func _tanks(yard: Dictionary, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var r := rng.randf_range(20.0, 30.0)
	var pitch := r * 2.0 + rng.randf_range(16.0, 26.0)
	var u := EDGE + r
	while u + r <= yard.size - EDGE:
		var v := EDGE + r
		while v + r <= yard.size - EDGE:
			if rng.randf() > 0.18 and _clear(yard, u, v, r * 2.0 + 8.0, r * 2.0 + 8.0):
				var h := rng.randf_range(24.0, 44.0)
				var p := _xz(yard, u, v)
				var base := _height(yard, p) - 0.8
				var tint: Color = PropLibrary.PALE_TINTS[rng.randi() % PropLibrary.PALE_TINTS.size()]
				tint.a = rng.randf()
				# Turned at random, so the stairs and pipes don't all line up.
				var turn := Basis(Vector3.UP, rng.randf() * TAU)
				_push(out.tanks, Transform3D(turn * Basis.from_scale(Vector3(r / 25.0, h / 34.0, r / 25.0)), Vector3(p.x, base + h * 0.5, p.y)), tint)
				out.colliders.append([Transform3D(Basis.IDENTITY, Vector3(p.x, base + h * 0.5, p.y)), Vector3(r, h, r), true])
			v += pitch
		u += pitch
