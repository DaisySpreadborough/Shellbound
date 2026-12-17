class_name TowerClues
extends RefCounted
## The clue pass: lays the environmental clues that point to the true tower, from the
## seed, once the map is built. Each clue only narrows the choice; two or three together
## settle it. Nothing here is text: the player reads the world.
##
##   marks      every tower gets a stencilled symbol (TowerMarks), on its ramp gate and
##              by its name on the shelter chart
##   manifests  stacks of crates outside some shelters, stencilled with two marks: the
##              true tower's and one other's. Two stacks with different partners settle
##              it. The start shelter always has one, and another is within two links.
##   traffic    the roads on the shortest routes from the start and from every false
##              tower's base to the true tower's are worn with deep tyre ruts
##   cables     on those worn roads near the true tower, cable trays run along the
##              verge into its ramp gate
##   convoys    abandoned convoys on the verges, every truck pointed along its road the
##              way that leads to the true tower
##   lamps      (drawn by the sky) roof lamps mostly dead, but a lit line runs along the
##              roof beam from every tower's hub toward the true one, and the true
##              tower's hub and the beams joined to it are fully lit
##   ramps      false towers' ramps are sealed or collapsed under fallen roof, their
##              gate lamps dead; the true tower's gate is lit and the cables end there
##
## Uses its own random stream, so adding clues leaves the rest of a seed's map unchanged.

const SALT := 0x7c1e5


static func place(plan: RegionPlan) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = plan.seed_int ^ SALT
	var t := plan.tuning
	_marks(plan, rng)
	var route := _routes(plan)
	plan.clue_distance = route.distance
	_traffic(plan, route)
	_cables(plan)
	_manifests(plan, rng)
	_convoys(plan, rng)
	for ti in plan.towers.size():
		var tw: Dictionary = plan.towers[ti]
		tw.ramp_state = "open" if tw.is_true else ("collapsed" if rng.randf() < t.collapsed_ramp_chance else "sealed")


# Marks --------------------------------------------------------------------------------

static func _marks(plan: RegionPlan, rng: RandomNumberGenerator) -> void:
	var marks: Array[int] = []
	for i in TowerMarks.COUNT:
		marks.append(i)
	for i in range(marks.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := marks[i]
		marks[i] = marks[j]
		marks[j] = tmp
	for ti in plan.towers.size():
		plan.towers[ti].mark = marks[ti % marks.size()]


# Routes -------------------------------------------------------------------------------

## Road distance from every shelter to the true tower's base shelter (Dijkstra), and the
## road each shelter leaves by to get there.
static func _routes(plan: RegionPlan) -> Dictionary:
	var n := plan.shelters.size()
	var dist := PackedFloat32Array()
	dist.resize(n)
	dist.fill(INF)
	var via := PackedInt32Array()
	via.resize(n)
	via.fill(-1)
	var goal: int = plan.towers[plan.true_tower].base_shelter
	dist[goal] = 0.0
	var open: Array[int] = [goal]
	var done := {}
	while not open.is_empty():
		var best := 0
		for k in open.size():
			if dist[open[k]] < dist[open[best]]:
				best = k
		var si: int = open[best]
		open.remove_at(best)
		if done.has(si):
			continue
		done[si] = true
		for ri: int in plan.shelters[si].links:
			var r: Dictionary = plan.roads[ri]
			if r.b < 0:
				continue
			var other: int = r.b if r.a == si else r.a
			var d: float = dist[si] + r.length
			if d < dist[other]:
				dist[other] = d
				via[other] = ri
				open.append(other)
	return {distance = dist, via = via}


static func _traffic(plan: RegionPlan, route: Dictionary) -> void:
	for r in plan.roads:
		r.worn = false
		r.cable = false
	var from: Array[int] = [plan.start_shelter]
	for tw in plan.towers:
		if not tw.is_true:
			from.append(tw.base_shelter)
	var via: PackedInt32Array = route.via
	for si0 in from:
		var si := si0
		var guard := 0
		while via[si] >= 0 and guard < plan.shelters.size():
			var r: Dictionary = plan.roads[via[si]]
			r.worn = true
			si = r.b if r.a == si else r.a
			guard += 1
	# The true tower's own ramp road is the most worn of all.
	for r in plan.roads:
		if r.b < 0 and r.get("tower", -1) == plan.true_tower:
			r.worn = true


static func _cables(plan: RegionPlan) -> void:
	var t := plan.tuning
	var tower: Vector2 = plan.towers[plan.true_tower].pos
	var reach := t.s(t.cable_reach_m)
	for r in plan.roads:
		if not r.worn:
			continue
		var pts: PackedVector2Array = r.points
		var near := minf(pts[0].distance_to(tower), pts[pts.size() - 1].distance_to(tower))
		r.cable = near < reach


# Manifests ------------------------------------------------------------------------

static func _manifests(plan: RegionPlan, rng: RandomNumberGenerator) -> void:
	var t := plan.tuning
	var falses: Array[int] = []
	for ti in plan.towers.size():
		if ti != plan.true_tower:
			falses.append(ti)
	var order := falses.duplicate()
	_shuffle(order, rng)
	var next := [0]
	var pick := func(not_this: int) -> int:
		for k in order.size():
			var ti: int = order[(next[0] + k) % order.size()]
			if ti != not_this:
				next[0] = (next[0] + k + 1) % order.size()
				return ti
		return order[0]
	for s in plan.shelters:
		s.manifest = []
	# The start shows the idea at once; a different partner waits within two links.
	_stack(plan, plan.start_shelter, pick.call(-1), rng)
	var start_partner: int = plan.shelters[plan.start_shelter].manifest_partner
	var ring: Array[int] = []
	for n in plan.neighbours(plan.start_shelter):
		if plan.shelters[n].tower < 0:
			ring.append(n)
	var second: Array[int] = []
	for n in ring:
		for m in plan.neighbours(n):
			if m != plan.start_shelter and plan.shelters[m].tower < 0 and not ring.has(m) and not second.has(m):
				second.append(m)
	var near := ring + second
	if not near.is_empty() and falses.size() > 1:
		var si: int = near[rng.randi_range(0, mini(near.size(), maxi(ring.size(), 1)) - 1)]
		_stack(plan, si, pick.call(start_partner), rng)
	# Every false tower's base: a stack naming the true tower and another false one, so
	# the drive there was not wasted.
	for ti in falses:
		_stack(plan, plan.towers[ti].base_shelter, pick.call(ti), rng)
	# A share of the other ordinary shelters.
	for si in plan.shelters.size():
		var s: Dictionary = plan.shelters[si]
		if s.tower >= 0 or not (s.manifest as Array).is_empty():
			continue
		if rng.randf() < t.manifest_share:
			_stack(plan, si, pick.call(-1), rng)


static func _stack(plan: RegionPlan, si: int, partner: int, rng: RandomNumberGenerator) -> void:
	var s: Dictionary = plan.shelters[si]
	var pair: Array[int] = [plan.true_tower, partner]
	if rng.randf() < 0.5:
		pair.reverse()
	s.manifest = pair
	s.manifest_partner = partner


# Convoys --------------------------------------------------------------------------

## Abandoned trucks on the verges: a few in a line, each pointed along its road toward
## the end nearer (by road) the true tower.
static func _convoys(plan: RegionPlan, rng: RandomNumberGenerator) -> void:
	var t := plan.tuning
	var dist: PackedFloat32Array = plan.clue_distance
	var links: Array[int] = []
	for ri in plan.roads.size():
		var r: Dictionary = plan.roads[ri]
		if r.b >= 0 and r.length > 600.0 and dist[r.a] != dist[r.b]:
			links.append(ri)
	_shuffle(links, rng)
	var want := maxi(1, roundi(links.size() * t.convoy_share))
	# Always one on a road out of the start shelter.
	for ri: int in plan.shelters[plan.start_shelter].links:
		if links.has(ri):
			links.erase(ri)
			links.push_front(ri)
			break
	var made := 0
	for ri in links:
		if made >= want:
			break
		if _convoy_on(plan, ri, rng):
			made += 1


static func _convoy_on(plan: RegionPlan, ri: int, rng: RandomNumberGenerator) -> bool:
	var t := plan.tuning
	var r: Dictionary = plan.roads[ri]
	var pts: PackedVector2Array = r.points
	var dist: PackedFloat32Array = plan.clue_distance
	# Heading toward b if b is nearer the true tower, else toward a.
	var forward := 1 if dist[r.b] < dist[r.a] else -1
	var count := rng.randi_range(t.convoy_min, t.convoy_max)
	var gap := maxi(1, roundi(t.convoy_gap_m / t.road_step_m))
	var span := gap * (count - 1)
	if pts.size() < span + 12:
		return false
	var k0 := rng.randi_range(6, pts.size() - 7 - span)
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	var off := plan.embankment_reach() + t.convoy_verge_m
	var trucks: Array[Dictionary] = []
	for n in count:
		# Trucks are listed from the back of the convoy to the front.
		var k := k0 + n * gap if forward > 0 else k0 + span - n * gap
		var dir := (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized() * forward
		var pos := pts[k] + dir.orthogonal() * side * off
		if plan.hall_at(pos, 40.0) >= 0 or plan.road_distance(pos) < off - 0.5:
			return false
		for d in plan.depots:
			if (d.pos as Vector2).distance_to(pos) < 40.0:
				return false
		for c in plan.caches:
			if (c.pos as Vector2).distance_to(pos) < 40.0:
				return false
		for s in plan.shelters:
			if (s.pos as Vector2).distance_to(pos) < t.pad_radius_m + 40.0:
				return false
		# A little skew, the odd one slewed off line where it died, some burnt out.
		var skew := rng.randf_range(-0.12, 0.12) + (rng.randf_range(0.25, 0.5) * side if rng.randf() < 0.2 else 0.0)
		trucks.append({pos = pos, dir = dir.rotated(skew), road = ri, burnt = rng.randf() < 0.3,
			height = 0.0, tint = rng.randi_range(0, 3)})
	for tr in trucks:
		tr.height = plan.height_at(tr.pos)
		plan.convoys.append(tr)
	return true


static func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
