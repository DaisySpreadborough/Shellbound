class_name RegionGenerator
extends RefCounted
## Builds a RegionPlan from a seed, in passes (see the gameplay structure doc):
##   1. towers   at least four, about 31 km apart; one is secretly the true tower
##   2. shelters scattered, sparser nearer the towers; a base shelter at every tower foot
##   3. roads    a Delaunay graph thinned to 2-4 links a shelter, meandering, with heights
##   3b. halls   giant drive-in freezers and industrial ovens over some links (placed
##               before the roads take their heights, so their floors are flat)
##   4. links    ice inside the freezers, heat inside the ovens, doorways in hall walls
##   4b. lift    roads run on a low embankment, ramping down to ground level at pads and
##               hall doors
##   5. depots   off the road along every link longer than one stock tank, and remote
##               depots out in the open between the roads
##   6. validate every shelter reachable, every tower by two routes; else reseed
##   7. salvage  caches of scrap (with now and then a flare or some fuel) beside the roads,
##               out in the open, and a richer one at every tower's base. Drawn from a
##               random stream of their own, so they never move the passes above.
##   8. clues    the environmental clues that point to the true tower (TowerClues)
## The same seed text gives the same plan on every machine.

const MAX_ATTEMPTS := 24
const TOWER_LETTERS := "ABCDEFGH"
## Rough economy used to size required depots and their stock. Kept at the old 100 m/L
## after the 1.5x range bump, so seeds keep their maps and the longer range is a real gain.
const METRES_PER_LITRE := 100.0
const STOCK_TANK_L := 45.0

var _t: RegionTuning
var _rng := RandomNumberGenerator.new()


static func generate(seed_text: String, tuning: RegionTuning) -> RegionPlan:
	var gen := RegionGenerator.new()
	gen._t = tuning
	var base := RegionSeed.to_int(seed_text)
	for attempt in MAX_ATTEMPTS:
		var plan := RegionPlan.new(tuning, RegionSeed.format(seed_text), base + attempt * 7919)
		plan.attempts = attempt
		var why := gen._build(plan)
		if why.is_empty():
			TowerClues.place(plan)
			return plan
		print_verbose("Region seed %s attempt %d rejected: %s" % [seed_text, attempt, why])
	push_error("RegionGenerator: no valid map for seed %s" % seed_text)
	return null


## Runs every pass. Returns "" when the plan is valid, else why it was rejected.
func _build(plan: RegionPlan) -> String:
	_rng.seed = plan.seed_int
	_place_towers(plan)
	_place_shelters(plan)
	if plan.start_shelter < 0:
		return "no open land for a start shelter"
	var why := _link_shelters(plan)
	if not why.is_empty():
		return why
	_place_halls(plan)
	_shape_roads(plan)
	_add_ramps(plan)
	_mark_hall_stretches(plan)
	_cut_doors(plan)
	_lift_roads(plan)
	_place_depots(plan)
	_index(plan)
	_place_remote_depots(plan)
	_settle_depots(plan)
	var why_not := _validate(plan)
	if why_not.is_empty():
		_place_caches(plan)
	return why_not


# 1. Towers ---------------------------------------------------------------------------

func _place_towers(plan: RegionPlan) -> void:
	var n := _t.tower_count
	var s := _t.s(_t.tower_spacing_m)
	var cols := ceili(sqrt(float(n)))
	# A staggered grid: every tower is one spacing from its neighbours.
	var spots := PackedVector2Array()
	var row := 0
	while spots.size() < n:
		for c in cols:
			if spots.size() >= n:
				break
			spots.append(Vector2(c * s + (s * 0.5 if row % 2 == 1 else 0.0), row * s * 0.866))
		row += 1
	var centre := Vector2.ZERO
	for p in spots:
		centre += p
	centre /= spots.size()
	var turn := _rng.randf() * TAU
	var points := PackedVector2Array()
	for p in spots:
		var j := Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0)) * _t.tower_jitter * s
		points.append(((p - centre) + j).rotated(turn))
	plan.set_tower_points(points)
	plan.true_tower = _rng.randi_range(0, n - 1)
	var r := Rect2(points[0], Vector2.ZERO)
	for p in points:
		r = r.expand(p)
	plan.bounds = r.grow(_t.s(_t.region_margin_m))
	for i in n:
		plan.towers.append({name = "Tower %s" % TOWER_LETTERS[i], pos = points[i],
			height = plan.hills_at(points[i]), base_shelter = -1, ramp = Vector2.ZERO,
			ramp_height = 0.0, is_true = i == plan.true_tower})


# 2. Shelters -------------------------------------------------------------------------

func _place_shelters(plan: RegionPlan) -> void:
	var centre := plan.bounds.get_center()
	var points := PackedVector2Array()
	# A base shelter at each tower's foot, on the side facing the middle of the region.
	for ti in plan.towers.size():
		var tower: Dictionary = plan.towers[ti]
		var out: Vector2 = (centre - tower.pos).normalized()
		if out.is_zero_approx():
			out = Vector2.RIGHT
		out = out.rotated(_rng.randf_range(-0.6, 0.6))
		# Not scaled: the tower's foundation is the same size at every scale.
		var p: Vector2 = tower.pos + out * _t.base_shelter_distance_m
		tower.base_shelter = plan.shelters.size()
		tower.ramp = tower.pos + out * (_dome_radius() + 70.0)
		plan.shelters.append({label = "%s base" % tower.name, pos = p, height = 0.0,
			zone = RegionPlan.Zone.BASE, tower = ti, links = []})
		points.append(p)
	# Dart throwing with a spacing that grows toward the towers.
	var cell := _t.s(_t.open_spacing_m) * 0.5
	var grid := {}
	var max_space := _t.s(_t.approach_spacing_m)
	var reach := ceili(max_space / cell)
	var candidates := maxi(int(_t.shelter_candidates * clampf(_t.scale * 4.0, 0.25, 1.0)), 2000)
	for k in candidates:
		var p := Vector2(_rng.randf_range(plan.bounds.position.x, plan.bounds.end.x),
			_rng.randf_range(plan.bounds.position.y, plan.bounds.end.y))
		var space := plan.spacing_at(p)
		if space == INF:
			continue
		space *= 0.78
		var g := Vector2i(floori(p.x / cell), floori(p.y / cell))
		var ok := true
		for dj in range(-reach, reach + 1):
			for di in range(-reach, reach + 1):
				for q: Vector2 in grid.get(g + Vector2i(di, dj), []):
					if q.distance_to(p) < space:
						ok = false
						break
				if not ok:
					break
			if not ok:
				break
		# Keep clear of the base shelters too.
		if ok:
			for i in plan.towers.size():
				if points[i].distance_to(p) < space:
					ok = false
		if not ok:
			continue
		if not grid.has(g):
			grid[g] = []
		grid[g].append(p)
		points.append(p)
		plan.shelters.append({label = "", pos = p, height = 0.0, zone = plan.zone_at(p), tower = -1, links = []})
	# Number the ordinary shelters in a shuffled order, so numbers say nothing about place.
	var numbers: Array[int] = []
	for i in range(plan.towers.size(), plan.shelters.size()):
		numbers.append(i - plan.towers.size() + 1)
	_shuffle(numbers)
	for i in range(plan.towers.size(), plan.shelters.size()):
		plan.shelters[i].label = "Shelter %d" % numbers[i - plan.towers.size()]
	for s in plan.shelters:
		s.height = plan.hills_at(s.pos)
	# Start: an open-land shelter in the middle of the towers, so every tower is a fair
	# first guess and none is obviously nearest.
	var middle := Vector2.ZERO
	for t in plan.towers:
		middle += t.pos
	middle /= plan.towers.size()
	var picks: Array[int] = []
	var nearest := -1
	for i in range(plan.towers.size(), plan.shelters.size()):
		var s: Dictionary = plan.shelters[i]
		if s.zone != RegionPlan.Zone.OPEN:
			continue
		if s.pos.distance_to(middle) < _t.s(_t.tower_spacing_m) * 0.3:
			picks.append(i)
		if nearest < 0 or s.pos.distance_to(middle) < plan.shelters[nearest].pos.distance_to(middle):
			nearest = i
	plan.start_shelter = picks[_rng.randi_range(0, picks.size() - 1)] if not picks.is_empty() else nearest


# 3. Road graph -----------------------------------------------------------------------

func _dome_radius() -> float:
	return _t.tower_radius_m * 3.2


func _link_shelters(plan: RegionPlan) -> String:
	var pts := PackedVector2Array()
	for s in plan.shelters:
		pts.append(s.pos)
	var tris := Geometry2D.triangulate_delaunay(pts)
	if tris.is_empty():
		return "triangulation failed"
	var seen := {}
	var edges: Array = []  # [length, a, b]
	for k in range(0, tris.size(), 3):
		for e in 3:
			var a := tris[k + e]
			var b := tris[k + (e + 1) % 3]
			var key := Vector2i(mini(a, b), maxi(a, b))
			if seen.has(key):
				continue
			seen[key] = true
			if _crosses_tower(plan, pts[a], pts[b]):
				continue
			edges.append([pts[a].distance_to(pts[b]), key.x, key.y])
	edges.sort_custom(func(x, y): return x[0] < y[0] or (x[0] == y[0] and x[1] < y[1]))
	# Minimum spanning tree first, so the map is joined up.
	var parent: Array[int] = []
	for i in pts.size():
		parent.append(i)
	var degree: Array[int] = []
	degree.resize(pts.size())
	var chosen := {}
	for e in edges:
		var ra := _find(parent, e[1])
		var rb := _find(parent, e[2])
		if ra != rb:
			parent[ra] = rb
			chosen[Vector2i(e[1], e[2])] = true
			degree[e[1]] += 1
			degree[e[2]] += 1
	# Then the shortest other links while both ends have room, up to the local length cap.
	for e in edges:
		var key := Vector2i(e[1], e[2])
		if chosen.has(key):
			continue
		var cap := maxf(_local_spacing(plan, e[1]), _local_spacing(plan, e[2])) * _t.max_link_factor
		if e[0] > cap or degree[e[1]] >= _t.max_links or degree[e[2]] >= _t.max_links:
			continue
		chosen[key] = true
		degree[e[1]] += 1
		degree[e[2]] += 1
	# Any shelter still on one link gets its shortest spare one, so there are two ways out.
	for e in edges:
		var key := Vector2i(e[1], e[2])
		if chosen.has(key):
			continue
		if degree[e[1]] < 2 or degree[e[2]] < 2:
			if degree[e[1]] > _t.max_links or degree[e[2]] > _t.max_links:
				continue
			chosen[key] = true
			degree[e[1]] += 1
			degree[e[2]] += 1
	var keys := chosen.keys()
	keys.sort()
	for key: Vector2i in keys:
		var ri := plan.roads.size()
		plan.roads.append({a = key.x, b = key.y, points = PackedVector2Array(), heights = PackedFloat32Array(),
			lift = PackedFloat32Array(), length = 0.0, zone = maxi(plan.shelters[key.x].zone, plan.shelters[key.y].zone),
			ice_from = -1, ice_to = -1, heat_from = -1, heat_to = -1})
		plan.shelters[key.x].links.append(ri)
		plan.shelters[key.y].links.append(ri)
	return ""


func _local_spacing(plan: RegionPlan, si: int) -> float:
	var s: Dictionary = plan.shelters[si]
	if s.tower >= 0:
		return _t.s(_t.approach_spacing_m)
	return plan.spacing_at(s.pos)


func _crosses_tower(plan: RegionPlan, a: Vector2, b: Vector2) -> bool:
	var keep_out := _dome_radius() + _t.s(150.0) + 60.0
	for t in plan.towers:
		var c: Vector2 = t.pos
		var ab := b - a
		var tt := clampf((c - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		if c.distance_to(a + ab * tt) < keep_out:
			return true
	return false


func _find(parent: Array[int], i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i


## Meandering centre lines with heights that follow the hills gently.
func _shape_roads(plan: RegionPlan) -> void:
	var through := {}
	for h in plan.halls:
		through[h.link] = true
	for ri in plan.roads.size():
		var r: Dictionary = plan.roads[ri]
		var a: Vector2 = plan.shelters[r.a].pos
		var b: Vector2 = plan.shelters[r.b].pos
		# A road through a hall runs nearly straight, in one end door and out the other.
		var meander := _t.road_meander * (0.12 if through.has(ri) else 1.0)
		_shape(plan, r, a, b, plan.shelters[r.a].height, plan.shelters[r.b].height, meander)


# 3b. Halls ---------------------------------------------------------------------------

## Freezers and ovens, each centred on a link between two shelters, lying along it.
func _place_halls(plan: RegionPlan) -> void:
	var links: Array[int] = []
	for ri in plan.roads.size():
		var r: Dictionary = plan.roads[ri]
		if r.b >= 0 and plan.shelters[r.a].pos.distance_to(plan.shelters[r.b].pos) >= _t.s(_t.hall_min_link_m):
			links.append(ri)
	_shuffle(links)
	var total := plan.roads.size()
	var want := [maxi(_t.hall_min_count, roundi(total * _t.freezer_share)),
		maxi(_t.hall_min_count, roundi(total * _t.oven_share))]
	var have := [0, 0]
	for ri in links:
		if have[0] >= want[0] and have[1] >= want[1]:
			break
		# Whichever kind is furthest behind its count goes next.
		var kind := RegionPlan.HallKind.FREEZER
		if have[0] >= want[0] or (have[1] < want[1] and float(have[1]) / maxi(want[1], 1) < float(have[0]) / maxi(want[0], 1)):
			kind = RegionPlan.HallKind.OVEN
		var h := _try_hall(plan, ri, kind)
		if not h.is_empty():
			plan.halls.append(h)
			have[kind] += 1
	plan.index_halls()


func _try_hall(plan: RegionPlan, ri: int, kind: int) -> Dictionary:
	var r: Dictionary = plan.roads[ri]
	var a: Vector2 = plan.shelters[r.a].pos
	var b: Vector2 = plan.shelters[r.b].pos
	var chord := b - a
	var freezer := kind == RegionPlan.HallKind.FREEZER
	var length := minf(_t.freezer_length_m if freezer else _t.oven_length_m, chord.length() * 0.5)
	var width := _t.freezer_width_m if freezer else _t.oven_width_m
	if length < width * 0.8:
		return {}
	var h := {kind = kind, centre = a.lerp(b, _rng.randf_range(0.44, 0.56)), axis = chord.normalized(),
		half = Vector2(length, width) * 0.5, floor = 0.0, link = ri, doors = [],
		height = _t.freezer_height_m if freezer else _t.oven_height_m}
	var reach: float = (h.half as Vector2).length()
	var clear := RegionPlan.HALL_FLAT_M + RegionPlan.HALL_BLEND_M
	for s in plan.shelters:
		if _outside_distance(h, s.pos) < _t.pad_radius_m + clear + 20.0:
			return {}
	for t in plan.towers:
		if _outside_distance(h, t.pos) < _dome_radius() + clear + 120.0:
			return {}
		if _outside_distance(h, t.ramp) < _t.pad_radius_m + clear + 20.0:
			return {}
	for o in plan.halls:
		if (o.centre as Vector2).distance_to(h.centre) < reach + (o.half as Vector2).length() + clear * 2.0:
			return {}
	h.floor = plan.raw_hills_at(h.centre)
	return h


## How far a point is outside a hall's walls (0 inside).
func _outside_distance(h: Dictionary, p: Vector2) -> float:
	var q := RegionPlan.hall_local(h, p)
	var half: Vector2 = h.half
	return Vector2(maxf(absf(q.x) - half.x, 0.0), maxf(absf(q.y) - half.y, 0.0)).length()


func _shape(plan: RegionPlan, r: Dictionary, a: Vector2, b: Vector2, ha: float, hb: float, meander: float) -> void:
	var length := a.distance_to(b)
	var side := (b - a).normalized().orthogonal()
	# Control points: the ends, plus a few pushed sideways (none near the ends, so roads
	# leave a shelter straight).
	var ctrl := PackedVector2Array([a])
	var count := clampi(int(length / _t.s(1200.0)) + 1, 1, 8)
	for k in count:
		var f := float(k + 1) / (count + 1)
		var push := _rng.randf_range(-1.0, 1.0) * meander * length * sin(f * PI)
		ctrl.append(a.lerp(b, f) + side * push)
	ctrl.append(b)
	# Catmull-Rom through the control points, then resample evenly.
	var dense := PackedVector2Array()
	for k in ctrl.size() - 1:
		var p0 := ctrl[maxi(k - 1, 0)]
		var p1 := ctrl[k]
		var p2 := ctrl[k + 1]
		var p3 := ctrl[mini(k + 2, ctrl.size() - 1)]
		var steps := maxi(int(p1.distance_to(p2) / (_t.road_step_m * 0.5)), 2)
		for s in steps:
			var t := float(s) / steps
			var t2 := t * t
			var t3 := t2 * t
			dense.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
	dense.append(b)
	var pts := PackedVector2Array([dense[0]])
	var since := 0.0
	for k in range(1, dense.size()):
		since += dense[k].distance_to(dense[k - 1])
		if since >= _t.road_step_m or k == dense.size() - 1:
			pts.append(dense[k])
			since = 0.0
	var total := 0.0
	for k in range(1, pts.size()):
		total += pts[k].distance_to(pts[k - 1])
	# Heights: the hills under the road, averaged over about 400 m, eased into each end's pad.
	var raw := PackedFloat32Array()
	for p in pts:
		raw.append(plan.hills_at(p))
	var win := maxi(int(400.0 / _t.road_step_m / 2.0), 1)
	var hs := PackedFloat32Array()
	hs.resize(pts.size())
	var ease := _t.pad_radius_m + _t.road_blend_m + 60.0
	var along := 0.0
	for k in pts.size():
		if k > 0:
			along += pts[k].distance_to(pts[k - 1])
		var sum := 0.0
		var n := 0
		for m in range(maxi(k - win, 0), mini(k + win, pts.size() - 1) + 1):
			sum += raw[m]
			n += 1
		var h := sum / n
		h = lerpf(ha, h, smoothstep(0.0, ease, along))
		h = lerpf(hb, h, smoothstep(0.0, ease, total - along))
		hs[k] = h
	r.points = pts
	r.heights = hs
	var lift := PackedFloat32Array()
	lift.resize(pts.size())
	r.lift = lift
	r.length = total


## A short road from each tower's base shelter to the ramp at its foundation.
func _add_ramps(plan: RegionPlan) -> void:
	for ti in plan.towers.size():
		var t: Dictionary = plan.towers[ti]
		var base: Dictionary = plan.shelters[t.base_shelter]
		t.ramp_height = base.height
		var r := {a = t.base_shelter, b = -1, points = PackedVector2Array(), heights = PackedFloat32Array(),
			lift = PackedFloat32Array(), length = 0.0, zone = RegionPlan.Zone.BASE, ice_from = -1, ice_to = -1, heat_from = -1,
			heat_to = -1, tower = ti}
		_shape(plan, r, base.pos, t.ramp, base.height, base.height, 0.0)
		plan.roads.append(r)


# 4. Link difficulty ------------------------------------------------------------------

## The stretch of every road inside a freezer is ice and inside an oven is hot floor (the
## first such stretch of each, which with straight hall links is the only one).
func _mark_hall_stretches(plan: RegionPlan) -> void:
	for r in plan.roads:
		var pts: PackedVector2Array = r.points
		for k in pts.size():
			var hi := plan.hall_in_chunk(plan.chunk_key_of(pts[k]), pts[k])
			if hi < 0:
				continue
			var prefix := "ice" if plan.halls[hi].kind == RegionPlan.HallKind.FREEZER else "heat"
			if r[prefix + "_from"] >= 0 and k > r[prefix + "_to"] + 1:
				continue  # already has a stretch of this kind
			if r[prefix + "_from"] < 0:
				r[prefix + "_from"] = k
			r[prefix + "_to"] = k
		for prefix in ["ice", "heat"]:
			# Keep the stretch off the road's very ends, and drop slivers.
			if r[prefix + "_from"] >= 0:
				r[prefix + "_from"] = maxi(r[prefix + "_from"], 1)
				r[prefix + "_to"] = mini(r[prefix + "_to"], pts.size() - 2)
				if r[prefix + "_to"] - r[prefix + "_from"] < 2:
					r[prefix + "_from"] = -1
					r[prefix + "_to"] = -1


## A doorway wherever a road passes through a hall wall.
func _cut_doors(plan: RegionPlan) -> void:
	var boxes: Array[Rect2] = []
	for r in plan.roads:
		var pts: PackedVector2Array = r.points
		var box := Rect2(pts[0], Vector2.ZERO)
		for p in pts:
			box = box.expand(p)
		boxes.append(box)
	for h in plan.halls:
		var half: Vector2 = h.half
		var reach := half.length()
		var hall_box := Rect2(h.centre - Vector2(reach, reach), Vector2(reach, reach) * 2.0)
		for ri in plan.roads.size():
			if not boxes[ri].intersects(hall_box, true):
				continue
			var r: Dictionary = plan.roads[ri]
			var pts: PackedVector2Array = r.points
			for k in pts.size() - 1:
				var qa := RegionPlan.hall_local(h, pts[k])
				var qb := RegionPlan.hall_local(h, pts[k + 1])
				var ina := absf(qa.x) <= half.x and absf(qa.y) <= half.y
				var inb := absf(qb.x) <= half.x and absf(qb.y) <= half.y
				if ina == inb:
					continue
				# Walk to the wall: halve the step between the inside and outside points.
				var inside := qa if ina else qb
				var outside := qb if ina else qa
				for n in 14:
					var m := (inside + outside) * 0.5
					if absf(m.x) <= half.x and absf(m.y) <= half.y:
						inside = m
					else:
						outside = m
				var q := (inside + outside) * 0.5
				var side: int
				var at: float
				if half.x - absf(q.x) < half.y - absf(q.y):
					side = 1 if q.x > 0.0 else 0
					at = q.y
				else:
					side = 3 if q.y > 0.0 else 2
					at = q.x
				var dup := false
				for d in h.doors:
					if d.side == side and absf(d.at - at) < _t.hall_door_width_m:
						dup = true
				if not dup:
					h.doors.append({side = side, at = at, width = _t.hall_door_width_m})


# 4b. Embankments --------------------------------------------------------------------

## Every road runs `road_raise_m` above the ground beside it, ramping down to ground level
## over `road_ramp_m` where it meets a shelter or tower ramp pad and where it runs into a
## hall (whose floor is the road there).
func _lift_roads(plan: RegionPlan) -> void:
	var raise := _t.road_raise_m
	var ramp := _t.road_ramp_m
	var pad := _t.pad_radius_m + 6.0
	for r in plan.roads:
		var pts: PackedVector2Array = r.points
		var lift := PackedFloat32Array()
		lift.resize(pts.size())
		var along := 0.0
		var total: float = r.length
		for k in pts.size():
			if k > 0:
				along += pts[k].distance_to(pts[k - 1])
			var f := smoothstep(pad, pad + ramp, along) * smoothstep(pad, pad + ramp, total - along)
			var key := plan.chunk_key_of(pts[k])
			for hi: int in plan.chunk_halls.get(key, []):
				var out := _outside_distance(plan.halls[hi], pts[k])
				f *= smoothstep(12.0, 12.0 + ramp, out)
			lift[k] = raise * f
		r.lift = lift


# 5. Depots ---------------------------------------------------------------------------

func _place_depots(plan: RegionPlan) -> void:
	var link := _t.s(_t.depot_link_m)
	for ri in plan.roads.size():
		var r: Dictionary = plan.roads[ri]
		if r.b < 0:
			continue
		var needed := ceili(r.length / link) - 1
		var fractions: Array[float] = []
		for k in needed:
			fractions.append(float(k + 1) / (needed + 1))
		var gap: float = r.length / (needed + 1)
		for f in fractions:
			_depot_on(plan, ri, f, true, gap)
		if needed == 0 and _rng.randf() < _t.spare_depot_chance:
			_depot_on(plan, ri, _rng.randf_range(0.3, 0.7), false, gap)


func _depot_on(plan: RegionPlan, ri: int, f: float, required: bool, gap: float) -> void:
	var r: Dictionary = plan.roads[ri]
	var pts: PackedVector2Array = r.points
	var k := clampi(int(f * (pts.size() - 1)), 1, pts.size() - 2)
	var dir := (pts[k + 1] - pts[k - 1]).normalized()
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	var off := _rng.randf_range(_t.depot_offset_min_m, _t.depot_offset_max_m)
	var cap := roundf(_rng.randf_range(_t.depot_stock_min_l, _t.depot_stock_max_l))
	# Depots a link depends on are never dry, and hold enough to carry an arriving rover
	# over the next gap with a little spare. Extra ones may be dry.
	var dry := not required and _rng.randf() < _t.dry_depot_chance
	if required:
		cap = maxf(cap, ceilf(minf(gap * 1.25 / METRES_PER_LITRE, STOCK_TANK_L)))
	var pos := pts[k] + dir.orthogonal() * side * off
	if _near_wall(plan, pos):
		pos = pts[k] - dir.orthogonal() * side * off
		if _near_wall(plan, pos):
			pos = pts[k] + dir.orthogonal() * side * _t.depot_offset_min_m
	plan.depots.append({pos = pos, height = 0.0, road = ri,
		capacity = cap, stock = 0.0 if dry else cap, dry = dry, required = required, remote = false})


## Remote depots: dart thrown over the open ground between the roads, well away from any
## road, hall or tower, so finding fuel means leaving the road. Never dry, and generous.
func _place_remote_depots(plan: RegionPlan) -> void:
	var space := _t.s(_t.remote_depot_spacing_m)
	var road_gap := _t.s(_t.remote_depot_road_m)
	var inner := plan.bounds.grow(-_t.s(1500.0))
	if inner.size.x <= 0.0 or inner.size.y <= 0.0:
		return
	var want := int(inner.get_area() / (space * space))
	var placed := PackedVector2Array()
	var tries := want * 40
	var keep_tower := _dome_radius() + _t.s(600.0)
	for k in tries:
		if placed.size() >= want:
			break
		var p := Vector2(_rng.randf_range(inner.position.x, inner.end.x), _rng.randf_range(inner.position.y, inner.end.y))
		var ok := true
		for q in placed:
			if q.distance_to(p) < space * 0.75:
				ok = false
				break
		if not ok or plan.tower_distance(p) < keep_tower:
			continue
		if plan.hall_at(p, RegionPlan.HALL_FLAT_M + RegionPlan.HALL_BLEND_M + 60.0) >= 0:
			continue
		if _near_road(plan, p, road_gap):
			continue
		placed.append(p)
		var cap := roundf(_rng.randf_range(_t.remote_stock_min_l, _t.remote_stock_max_l))
		plan.depots.append({pos = p, height = 0.0, road = -1, capacity = cap, stock = cap,
			dry = false, required = false, remote = true})


## True if any road's centre line comes within `gap` of a map point.
func _near_road(plan: RegionPlan, p: Vector2, gap: float) -> bool:
	for key in plan.chunks_near(p, gap):
		var segs: PackedInt32Array = plan.chunk_segments.get(key, PackedInt32Array())
		for k in range(0, segs.size(), 2):
			var pts: PackedVector2Array = plan.roads[segs[k]].points
			var a := pts[segs[k + 1]]
			var ab := pts[segs[k + 1] + 1] - a
			var tt := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			if p.distance_to(a + ab * tt) < gap:
				return true
	return false


## True within 30 m of a hall wall (a depot there would stand in it).
func _near_wall(plan: RegionPlan, p: Vector2) -> bool:
	for h in plan.halls:
		var q := RegionPlan.hall_local(h, p)
		var half: Vector2 = h.half
		var outside := Vector2(maxf(absf(q.x) - half.x, 0.0), maxf(absf(q.y) - half.y, 0.0)).length()
		var inside := minf(half.x - absf(q.x), half.y - absf(q.y))
		if outside < 30.0 and inside < 30.0:
			return true
	return false


## Pads (flat ground) and the spatial index the terrain reads.
func _index(plan: RegionPlan) -> void:
	for s in plan.shelters:
		plan.pads.append({pos = s.pos, height = s.height, radius = _t.pad_radius_m})
	for t in plan.towers:
		plan.pads.append({pos = t.ramp, height = t.ramp_height, radius = _t.pad_radius_m})
	var reach := _t.road_width_m / 2.0 + _t.road_flat_m + _t.road_blend_m
	var c := _t.chunk_size_m
	for ri in plan.roads.size():
		var r: Dictionary = plan.roads[ri]
		var pts: PackedVector2Array = r.points
		for si in pts.size() - 1:
			var lo := plan.chunk_key_of(Vector2(minf(pts[si].x, pts[si + 1].x), minf(pts[si].y, pts[si + 1].y)) - Vector2(reach, reach))
			var hi := plan.chunk_key_of(Vector2(maxf(pts[si].x, pts[si + 1].x), maxf(pts[si].y, pts[si + 1].y)) + Vector2(reach, reach))
			for j in range(lo.y, hi.y + 1):
				for i in range(lo.x, hi.x + 1):
					var key := Vector2i(i, j)
					if not plan.chunk_segments.has(key):
						plan.chunk_segments[key] = PackedInt32Array()
					var arr: PackedInt32Array = plan.chunk_segments[key]
					arr.append(ri)
					arr.append(si)
					plan.chunk_segments[key] = arr
		# Pieces of road mesh, cut where the road crosses into another chunk (so a chunk's
		# roads, and their collision, arrive with it), every 32 points, and where ice
		# starts and stops.
		var cuts: Array[int] = [0]
		var run := 0
		for k in range(1, pts.size() - 1):
			run += 1
			if plan.chunk_key_of(pts[k]) != plan.chunk_key_of(pts[k - 1]) or run >= 32 or k == r.ice_from or k == r.ice_to \
					or k == r.heat_from or k == r.heat_to:
				cuts.append(k)
				run = 0
		cuts.append(pts.size() - 1)
		for m in cuts.size() - 1:
			if cuts[m + 1] <= cuts[m]:
				continue
			var key := plan.chunk_key_of(pts[cuts[m]])
			if not plan.chunk_pieces.has(key):
				plan.chunk_pieces[key] = []
			plan.chunk_pieces[key].append([ri, cuts[m], cuts[m + 1]])
	_index_pads(plan, c)


func _index_pads(plan: RegionPlan, _c: float) -> void:
	plan.chunk_pads.clear()
	for pi in plan.pads.size():
		var pad: Dictionary = plan.pads[pi]
		var pr: float = pad.radius + _t.road_blend_m
		var lo := plan.chunk_key_of(pad.pos - Vector2(pr, pr))
		var hi := plan.chunk_key_of(pad.pos + Vector2(pr, pr))
		for j in range(lo.y, hi.y + 1):
			for i in range(lo.x, hi.x + 1):
				var key := Vector2i(i, j)
				if not plan.chunk_pads.has(key):
					plan.chunk_pads[key] = []
				plan.chunk_pads[key].append(pi)


## Depots sit on the ground as it is after the roads are cut in, on a pad of their own.
func _settle_depots(plan: RegionPlan) -> void:
	for d in plan.depots:
		d.height = plan.height_at(d.pos)
	for d in plan.depots:
		plan.pads.append({pos = d.pos, height = d.height, radius = _t.remote_pad_radius_m if d.remote else 16.0})
	_index_pads(plan, _t.chunk_size_m)


# 7. Salvage ---------------------------------------------------------------------------

func _place_caches(plan: RegionPlan) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_int, "salvage"])
	var placed: Array[Vector2] = []  # an Array, so the lambda below sees what's added
	var keep_tower := _dome_radius() + _t.s(300.0)
	var free := func(p: Vector2, gap: float) -> bool:
		if plan.tower_distance(p) < keep_tower or not plan.bounds.has_point(p):
			return false
		if plan.hall_at(p, RegionPlan.HALL_FLAT_M + RegionPlan.HALL_BLEND_M + 40.0) >= 0 or _near_wall(plan, p):
			return false
		for q in placed:
			if q.distance_to(p) < gap:
				return false
		for d in plan.depots:
			if d.pos.distance_to(p) < 90.0:
				return false
		for sh in plan.shelters:
			if sh.pos.distance_to(p) < _t.pad_radius_m + 60.0:
				return false
		return true
	# Beside the roads.
	var spacing := _t.s(_t.cache_road_spacing_m)
	for ri in plan.roads.size():
		var r: Dictionary = plan.roads[ri]
		var pts: PackedVector2Array = r.points
		var along := rng.randf_range(0.3, 1.0) * spacing
		while along < r.length - spacing * 0.3:
			var k := clampi(int(along / r.length * (pts.size() - 1)), 1, pts.size() - 2)
			var dir := (pts[k + 1] - pts[k - 1]).normalized()
			var side := 1.0 if rng.randf() < 0.5 else -1.0
			var p := pts[k] + dir.orthogonal() * side * rng.randf_range(_t.cache_offset_min_m, _t.cache_offset_max_m)
			if free.call(p, spacing * 0.4) and not _near_road(plan, p, _t.road_width_m + 20.0):
				placed.append(p)
				plan.caches.append(_cache(rng, p, false, -1, 0))
			along += spacing * rng.randf_range(0.6, 1.4)
	# Out in the open.
	var open := _t.s(_t.cache_remote_spacing_m)
	var inner := plan.bounds.grow(-_t.s(1000.0))
	if inner.size.x > 0.0 and inner.size.y > 0.0:
		var want := int(inner.get_area() / (open * open))
		var got := 0
		for k in want * 30:
			if got >= want:
				break
			var p := Vector2(rng.randf_range(inner.position.x, inner.end.x), rng.randf_range(inner.position.y, inner.end.y))
			if free.call(p, open * 0.6) and not _near_road(plan, p, _t.s(300.0)):
				placed.append(p)
				plan.caches.append(_cache(rng, p, true, -1, 0))
				got += 1
	# A stash at every tower's base shelter, true or false.
	for ti in plan.towers.size():
		var base: Dictionary = plan.shelters[plan.towers[ti].base_shelter]
		for k in 12:
			var p: Vector2 = base.pos + Vector2.RIGHT.rotated(rng.randf() * TAU) * rng.randf_range(110.0, 180.0)
			if free.call(p, 50.0) and not _near_road(plan, p, _t.road_width_m + 20.0):
				placed.append(p)
				plan.caches.append(_cache(rng, p, false, ti, _t.tower_cache_scrap))
				break
	for c in plan.caches:
		c.height = plan.height_at(c.pos)
	for c in plan.caches:
		plan.pads.append({pos = c.pos, height = c.height, radius = 9.0})
	_index_pads(plan, _t.chunk_size_m)


## One cache: a scrap crate or two, maybe a flare, maybe fuel. A tower's base cache always
## has a flare and `extra` more salvage.
func _cache(rng: RandomNumberGenerator, p: Vector2, remote: bool, tower: int, extra: int) -> Dictionary:
	var crates: Array[Dictionary] = []
	var scrap_crates := 2 if remote or tower >= 0 else 1
	for k in scrap_crates:
		crates.append({kind = SalvageCrate.Kind.SALVAGE, amount = float(rng.randi_range(_t.scrap_min, _t.scrap_max) + (extra if k == 0 else 0))})
	if tower >= 0 or rng.randf() < _t.cache_flare_chance:
		crates.append({kind = SalvageCrate.Kind.FLARE, amount = 1.0})
	if rng.randf() < _t.cache_fuel_chance:
		crates.append({kind = SalvageCrate.Kind.FUEL, amount = roundf(rng.randf_range(_t.cache_fuel_min_l, _t.cache_fuel_max_l))})
	return {pos = p, height = 0.0, remote = remote, tower = tower, crates = crates}


# 6. Validation -----------------------------------------------------------------------

func _validate(plan: RegionPlan) -> String:
	var n := plan.shelters.size()
	if n < plan.towers.size() + 4:
		return "too few shelters (%d)" % n
	var reach := _reachable(plan, plan.start_shelter, -1)
	if reach.size() != n:
		return "%d shelters cut off from the start" % (n - reach.size())
	for t in plan.towers:
		var base: int = t.base_shelter
		var links: Array = plan.shelters[base].links
		if links.size() < 2:
			return "%s has only one road in" % t.name
		# Two routes: dropping any one road at the base still leaves a way in.
		for ri: int in links:
			if not _reachable(plan, plan.start_shelter, ri).has(base):
				return "%s depends on a single road" % t.name
	# Every link's longest dry gap fits in a stock tank.
	var range_m := STOCK_TANK_L * METRES_PER_LITRE
	for ri in plan.roads.size():
		var r: Dictionary = plan.roads[ri]
		if r.b < 0:
			continue
		var stops: Array[float] = [0.0, r.length]
		for d in plan.depots:
			if d.road == ri and not d.dry:
				stops.append(_along(r, d.pos))
		stops.sort()
		for k in stops.size() - 1:
			var gap: float = stops[k + 1] - stops[k]
			if gap > range_m:
				return "a %.1f km gap without fuel" % (gap / 1000.0)
	return ""


## Shelters reachable from one, optionally pretending one road isn't there.
func _reachable(plan: RegionPlan, from: int, without_road: int) -> Dictionary:
	var seen := {from: true}
	var stack: Array[int] = [from]
	while not stack.is_empty():
		var si: int = stack.pop_back()
		for ri: int in plan.shelters[si].links:
			if ri == without_road:
				continue
			var r: Dictionary = plan.roads[ri]
			var other: int = r.b if r.a == si else r.a
			if other >= 0 and not seen.has(other):
				seen[other] = true
				stack.append(other)
	return seen


## Distance along a road to the point nearest p.
func _along(r: Dictionary, p: Vector2) -> float:
	var pts: PackedVector2Array = r.points
	var best := INF
	var best_along := 0.0
	var acc := 0.0
	for k in pts.size() - 1:
		var a := pts[k]
		var ab := pts[k + 1] - a
		var tt := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		var d := p.distance_to(a + ab * tt)
		if d < best:
			best = d
			best_along = acc + ab.length() * tt
		acc += ab.length()
	return best_along


func _shuffle(arr: Array[int]) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp := arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
