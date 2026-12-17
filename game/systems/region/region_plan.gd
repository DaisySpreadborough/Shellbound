class_name RegionPlan
extends RefCounted
## One generated region, as data: towers, shelters, roads, depots, and the ground's height
## anywhere in it. RegionGenerator fills it in from a seed; RegionWorld streams the parts
## near the rover into the scene. Positions are map metres on the ground plane: x is east,
## y is the world's z. Once generated the plan is read-only, so chunk builder threads can
## read it freely (except depot stock, which only the main thread touches).

enum Zone { OPEN, BROKEN, APPROACH, BASE }
enum HallKind { FREEZER, OVEN }
const HALL_NAMES := ["freezer", "oven"]
## Hall floors are flat out to this far past the walls, then blend back to the hills.
const HALL_FLAT_M := 30.0
const HALL_BLEND_M := 150.0
const ZONE_NAMES := ["open land", "broken country", "tower approach", "tower base"]
## Road meshes sit this far above their nominal height (so the tarmac never z-fights
## the flattened ground under it).
const ROAD_LIFT := 0.05

var tuning: RegionTuning
var seed_text := ""
var seed_int := 0
## Times the generator had to reseed before the map passed validation.
var attempts := 0
var bounds := Rect2()

## {name, pos: Vector2, height, base_shelter: int, ramp: Vector2, ramp_height, is_true: bool,
##  mark: int (its TowerMarks symbol), ramp_state: "open" | "sealed" | "collapsed"}
var towers: Array[Dictionary] = []
var true_tower := -1
## {label, pos: Vector2, height, zone: Zone, tower: int (base shelters only, else -1),
##  links: Array[int] (road indices), manifest: Array[int] (towers whose marks the crate
##  stack outside shows; empty for none)}
var shelters: Array[Dictionary] = []
var start_shelter := -1
## {a, b (shelter indices; b is -1 for a tower ramp road), points: PackedVector2Array,
##  heights: PackedFloat32Array (the ground beside the road), lift: PackedFloat32Array (how
##  far the embankment raises the road above that ground), length, zone, ice_from, ice_to, heat_from, heat_to (point
##  indices of the stretch inside a freezer or an oven, -1 none), worn: bool (on a route
##  to the true tower: deep tyre ruts), cable: bool (cable trays along its verge)}
var roads: Array[Dictionary] = []
## The giant halls roads drive through: drive-in freezers (icy floor) and industrial ovens
## (hot floor). {kind: HallKind, centre: Vector2, axis: Vector2 (unit, along the hall),
##  half: Vector2 (half length along, half width across), floor, height, link (road),
##  doors: Array of {side (0 -along end, 1 +along end, 2 -across side, 3 +across side),
##  at (metres along that wall from its middle), width}}
var halls: Array[Dictionary] = []
## Chunk key -> Array of hall indices whose footprint (plus blend) touches the chunk.
var chunk_halls := {}
## {pos: Vector2, height, road (-1 for a remote depot), capacity, stock, dry: bool,
##  required: bool, remote: bool}. Remote depots stand out in the open between the roads
##  and are on the shelter map from the start.
var depots: Array[Dictionary] = []
## Abandoned convoy trucks, each pointed the way its road leads to the true tower:
## {pos: Vector2, dir: Vector2 (unit, the way it faces), road, burnt: bool, height, tint}.
var convoys: Array[Dictionary] = []
## Road distance from each shelter to the true tower's base shelter.
var clue_distance := PackedFloat32Array()
## Salvage caches: {pos: Vector2, height, remote: bool, tower: int (-1 unless it's a
##  tower's base cache), crates: Array of {kind: SalvageCrate.Kind, amount}}. Crates are
##  emptied in place (amount 0), so they stay emptied when they stream back in.
var caches: Array[Dictionary] = []

## Chunk key -> Array of [road, first point, last point] pieces that lie in the chunk (all
## but their last point, which starts the next piece).
var chunk_pieces := {}
## Chunk key -> PackedInt32Array of (road, segment) pairs that shape ground in the chunk.
var chunk_segments := {}
## Chunk key -> Array of pad indices that touch the chunk. Pads: {pos, height, radius}.
var pads: Array[Dictionary] = []
var chunk_pads := {}

var _hills := FastNoiseLite.new()
var _lumps := FastNoiseLite.new()
var _tower_points := PackedVector2Array()


func _init(t: RegionTuning, text: String, number: int) -> void:
	tuning = t
	seed_text = text
	seed_int = number
	_hills.seed = number & 0x7fffffff
	_hills.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	# Not scaled: the small test map keeps the same gentle hills, only closer together.
	_hills.frequency = 1.0 / tuning.hill_wavelength_m
	_hills.fractal_octaves = 3
	_lumps.seed = (number >> 7) & 0x7fffffff
	_lumps.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_lumps.frequency = 1.0 / 90.0
	_lumps.fractal_octaves = 2


func set_tower_points(points: PackedVector2Array) -> void:
	_tower_points = points


## Distance to the nearest tower centre.
func tower_distance(p: Vector2) -> float:
	var best := INF
	for t in _tower_points:
		best = minf(best, p.distance_to(t))
	return best


func nearest_tower(p: Vector2) -> int:
	var best := -1
	var best_d := INF
	for i in _tower_points.size():
		var d := p.distance_to(_tower_points[i])
		if d < best_d:
			best_d = d
			best = i
	return best


func zone_at(p: Vector2) -> Zone:
	var d := tower_distance(p)
	if d < tuning.s(tuning.base_zone_m):
		return Zone.BASE
	if d < tuning.s(tuning.approach_from_m):
		return Zone.APPROACH
	if d < tuning.s(tuning.broken_from_m):
		return Zone.BROKEN
	return Zone.OPEN


## Shelter spacing wanted at a point (INF inside a tower's base zone: no shelters there).
func spacing_at(p: Vector2) -> float:
	match zone_at(p):
		Zone.OPEN: return tuning.s(tuning.open_spacing_m)
		Zone.BROKEN: return tuning.s(tuning.broken_spacing_m)
		Zone.APPROACH: return tuning.s(tuning.approach_spacing_m)
	return INF


## Hill height, smoothly harsher nearer a tower, and flat inside and around the halls.
## Roads follow a smoothed version of this.
func hills_at(p: Vector2) -> float:
	var h := raw_hills_at(p)
	if not chunk_halls.has(chunk_key_of(p)):
		return h
	var flat := hall_flatten(p)
	return lerpf(h, flat.y, flat.x)


## How much a point is flattened to a hall floor: Vector2(weight 0..1, floor height).
func hall_flatten(p: Vector2) -> Vector2:
	var best := Vector2.ZERO
	for hi: int in chunk_halls.get(chunk_key_of(p), []):
		var h: Dictionary = halls[hi]
		var q := hall_local(h, p)
		var half: Vector2 = h.half
		var out := Vector2(maxf(absf(q.x) - half.x, 0.0), maxf(absf(q.y) - half.y, 0.0)).length()
		var w := 1.0 - smoothstep(HALL_FLAT_M, HALL_FLAT_M + HALL_BLEND_M, out)
		if w > best.x:
			best = Vector2(w, h.floor)
	return best


## Lists each hall under the chunks its footprint and blend reach (call once the halls
## are placed; the ground reads it).
func index_halls() -> void:
	chunk_halls.clear()
	for hi in halls.size():
		var h: Dictionary = halls[hi]
		var reach: float = (h.half as Vector2).length() + HALL_FLAT_M + HALL_BLEND_M
		var lo := chunk_key_of(h.centre - Vector2(reach, reach))
		var top := chunk_key_of(h.centre + Vector2(reach, reach))
		for j in range(lo.y, top.y + 1):
			for i in range(lo.x, top.x + 1):
				var key := Vector2i(i, j)
				if not chunk_halls.has(key):
					chunk_halls[key] = []
				chunk_halls[key].append(hi)


## A map point in a hall's own frame: x along the hall, y across it.
static func hall_local(h: Dictionary, p: Vector2) -> Vector2:
	var axis: Vector2 = h.axis
	var d: Vector2 = p - h.centre
	return Vector2(d.dot(axis), d.dot(axis.orthogonal()))


## A point in a hall's frame back on the map.
static func hall_to_map(h: Dictionary, q: Vector2) -> Vector2:
	var axis: Vector2 = h.axis
	return h.centre + axis * q.x + axis.orthogonal() * q.y


## The hall a point is inside (grown by `grow` metres all round), or -1.
func hall_at(p: Vector2, grow := 0.0) -> int:
	for i in halls.size():
		var q := hall_local(halls[i], p)
		var half: Vector2 = halls[i].half
		if absf(q.x) <= half.x + grow and absf(q.y) <= half.y + grow:
			return i
	return -1


## Like hall_at, but only the halls listed for a chunk (cheaper inside chunk builders).
func hall_in_chunk(key: Vector2i, p: Vector2, grow := 0.0) -> int:
	for i: int in chunk_halls.get(key, []):
		var q := hall_local(halls[i], p)
		var half: Vector2 = halls[i].half
		if absf(q.x) <= half.x + grow and absf(q.y) <= half.y + grow:
			return i
	return -1


## Hill height before the halls flatten it.
func raw_hills_at(p: Vector2) -> float:
	var d := tower_distance(p)
	var t := tuning
	var amp: float
	if d > t.s(t.broken_from_m):
		amp = lerpf(t.hill_broken_m, t.hill_open_m, clampf((d - t.s(t.broken_from_m)) / t.s(2500.0), 0.0, 1.0))
	elif d > t.s(t.approach_from_m):
		amp = lerpf(t.hill_approach_m, t.hill_broken_m, (d - t.s(t.approach_from_m)) / (t.s(t.broken_from_m) - t.s(t.approach_from_m)))
	else:
		amp = lerpf(t.hill_base_m, t.hill_approach_m, clampf((d - t.s(t.base_zone_m) * 0.5) / (t.s(t.approach_from_m) - t.s(t.base_zone_m) * 0.5), 0.0, 1.0))
	return _hills.get_noise_2d(p.x, p.y) * amp


## Small lumps off the road, bigger in rough country near the towers.
func lumps_at(p: Vector2) -> float:
	var rough := zone_at(p) >= Zone.APPROACH
	var lump := _lumps.get_noise_2d(p.x, p.y) * (tuning.rough_lump_m if rough else tuning.lump_m)
	if chunk_halls.has(chunk_key_of(p)):
		lump *= 1.0 - hall_flatten(p).x
	return lump


## The ground's height at a map point: hills and lumps, flattened under roads and pads.
func height_at(p: Vector2) -> float:
	var key := chunk_key_of(p)
	var h := hills_at(p) + lumps_at(p)
	var best_w := 0.0
	var road_h := 0.0
	var segs: PackedInt32Array = chunk_segments.get(key, PackedInt32Array())
	for k in range(0, segs.size(), 2):
		var r: Dictionary = roads[segs[k]]
		var i := segs[k + 1]
		var pts: PackedVector2Array = r.points
		var a := pts[i]
		var b := pts[i + 1]
		var ab := b - a
		var tt := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		var w := _road_weight(p.distance_to(a + ab * tt))
		if w > best_w:
			best_w = w
			var hs: PackedFloat32Array = r.heights
			road_h = lerpf(hs[i], hs[i + 1], tt)
	h = lerpf(h, road_h, best_w)
	for pi: int in chunk_pads.get(key, []):
		var pad: Dictionary = pads[pi]
		h = lerpf(h, pad.height, _pad_weight(p.distance_to(pad.pos), pad.radius))
	return h


## Height of the road's embankment surface (tarmac, shoulder or side slope, as drawn)
## at a map point, or NAN where no embankment reaches. Thread-safe.
func road_top_at(p: Vector2) -> float:
	var best := NAN
	var segs: PackedInt32Array = chunk_segments.get(chunk_key_of(p), PackedInt32Array())
	for k in range(0, segs.size(), 2):
		var r: Dictionary = roads[segs[k]]
		var i := segs[k + 1]
		var pts: PackedVector2Array = r.points
		var a := pts[i]
		var ab := pts[i + 1] - a
		var tt := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		var d := p.distance_to(a + ab * tt)
		var hs: PackedFloat32Array = r.heights
		var ls: PackedFloat32Array = r.lift
		var lift := lerpf(ls[i], ls[i + 1], tt)
		var above := embankment(d, lift)
		if is_nan(above):
			continue
		var h := lerpf(hs[i], hs[i + 1], tt) + above + ROAD_LIFT
		if is_nan(best) or h > best:
			best = h
	return best


## Distance from a map point to the nearest road centre line in its chunk (INF if none
## comes near). Thread-safe.
func road_distance(p: Vector2) -> float:
	var best := INF
	var segs: PackedInt32Array = chunk_segments.get(chunk_key_of(p), PackedInt32Array())
	for k in range(0, segs.size(), 2):
		var pts: PackedVector2Array = roads[segs[k]].points
		var a := pts[segs[k + 1]]
		var ab := pts[segs[k + 1] + 1] - a
		var tt := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * tt))
	return best


## How far an embankment reaches from a road's centre line at full height.
func embankment_reach() -> float:
	var t := tuning
	return t.road_width_m * 0.5 + t.road_shoulder_m + t.road_raise_m * t.road_batter


## Embankment height above the ground beside it, `d` metres from a road's centre line
## where the road is lifted by `lift`: flat across the tarmac and shoulder, then down the
## side slope. NAN past the slope's foot.
func embankment(d: float, lift: float) -> float:
	var t := tuning
	var top := t.road_width_m * 0.5 + shoulder_width(lift)
	if d <= top:
		return lift
	var h := lift - (d - top) / t.road_batter
	return h if h >= 0.0 else NAN


## The shoulder narrows to nothing where the road ramps down to ground level.
func shoulder_width(lift: float) -> float:
	if tuning.road_raise_m <= 0.0:
		return 0.0
	return tuning.road_shoulder_m * clampf(lift / tuning.road_raise_m, 0.0, 1.0)


func _road_weight(d: float) -> float:
	var flat := tuning.road_width_m / 2.0 + tuning.road_flat_m
	return 1.0 - smoothstep(flat, flat + tuning.road_blend_m, d)


func _pad_weight(d: float, radius: float) -> float:
	return 1.0 - smoothstep(radius, radius + tuning.road_blend_m, d)


func chunk_key_of(p: Vector2) -> Vector2i:
	var c := tuning.chunk_size_m
	return Vector2i(floori(p.x / c), floori(p.y / c))


## Heights over a chunk's grid, (n + 1) x (n + 1) samples from its south-west corner,
## row by row along x. Thread-safe.
func chunk_heights(key: Vector2i, cell: float) -> PackedFloat32Array:
	var c := tuning.chunk_size_m
	var n := int(round(c / cell))
	var origin := Vector2(key) * c
	var out := PackedFloat32Array()
	out.resize((n + 1) * (n + 1))
	var weight := PackedFloat32Array()
	weight.resize(out.size())
	var road_h := PackedFloat32Array()
	road_h.resize(out.size())
	for j in n + 1:
		for i in n + 1:
			var p := origin + Vector2(i, j) * cell
			out[j * (n + 1) + i] = hills_at(p) + lumps_at(p)
	# Roads: rasterise each nearby segment over the samples its blend reaches.
	var reach := tuning.road_width_m / 2.0 + tuning.road_flat_m + tuning.road_blend_m
	var segs: PackedInt32Array = chunk_segments.get(key, PackedInt32Array())
	for k in range(0, segs.size(), 2):
		var r: Dictionary = roads[segs[k]]
		var si := segs[k + 1]
		var pts: PackedVector2Array = r.points
		var hs: PackedFloat32Array = r.heights
		var a := pts[si]
		var b := pts[si + 1]
		var ab := b - a
		var len2 := maxf(ab.length_squared(), 1e-6)
		var lo := (Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(reach, reach) - origin) / cell
		var hi := (Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(reach, reach) - origin) / cell
		for j in range(maxi(0, ceili(lo.y)), mini(n, floori(hi.y)) + 1):
			for i in range(maxi(0, ceili(lo.x)), mini(n, floori(hi.x)) + 1):
				var p := origin + Vector2(i, j) * cell
				var tt := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
				var w := _road_weight(p.distance_to(a + ab * tt))
				var idx := j * (n + 1) + i
				if w > weight[idx]:
					weight[idx] = w
					road_h[idx] = lerpf(hs[si], hs[si + 1], tt)
	for idx in out.size():
		if weight[idx] > 0.0:
			out[idx] = lerpf(out[idx], road_h[idx], weight[idx])
	for pi: int in chunk_pads.get(key, []):
		var pad: Dictionary = pads[pi]
		var pr: float = pad.radius + tuning.road_blend_m
		var centre: Vector2 = pad.pos
		var lo := (centre - Vector2(pr, pr) - origin) / cell
		var hi := (centre + Vector2(pr, pr) - origin) / cell
		for j in range(maxi(0, ceili(lo.y)), mini(n, floori(hi.y)) + 1):
			for i in range(maxi(0, ceili(lo.x)), mini(n, floori(hi.x)) + 1):
				var p := origin + Vector2(i, j) * cell
				var idx := j * (n + 1) + i
				out[idx] = lerpf(out[idx], pad.height, _pad_weight(p.distance_to(pad.pos), pad.radius))
	return out


## The zone a chunk mostly lies in (its centre's).
func chunk_zone(key: Vector2i) -> Zone:
	return zone_at((Vector2(key) + Vector2(0.5, 0.5)) * tuning.chunk_size_m)


## Every chunk key whose square comes within `radius` of a map point.
func chunks_near(p: Vector2, radius: float) -> Array[Vector2i]:
	var c := tuning.chunk_size_m
	var out: Array[Vector2i] = []
	var lo := chunk_key_of(p - Vector2(radius, radius))
	var hi := chunk_key_of(p + Vector2(radius, radius))
	for j in range(lo.y, hi.y + 1):
		for i in range(lo.x, hi.x + 1):
			var rect := Rect2(Vector2(i, j) * c, Vector2(c, c))
			var nearest := p.clamp(rect.position, rect.end)
			if nearest.distance_to(p) <= radius:
				out.append(Vector2i(i, j))
	return out


## Length of road between two shelters along their link, or INF if not linked.
func link_length(a: int, b: int) -> float:
	for ri: int in shelters[a].links:
		var r: Dictionary = roads[ri]
		if (r.a == a and r.b == b) or (r.a == b and r.b == a):
			return r.length
	return INF


## Shelters joined to this one by a road.
func neighbours(si: int) -> Array[int]:
	var out: Array[int] = []
	for ri: int in shelters[si].links:
		var r: Dictionary = roads[ri]
		out.append(r.b if r.a == si else r.a)
	return out


func depot_litres_left() -> float:
	var total := 0.0
	for d in depots:
		total += d.stock
	return total


## One line for logs and the seed panel.
## Salvage still lying in the region's caches.
func salvage_left() -> int:
	var n := 0
	for c in caches:
		for crate: Dictionary in c.crates:
			if crate.kind == SalvageCrate.Kind.SALVAGE:
				n += int(crate.amount)
	return n


## Flares still lying in the region's caches.
func flares_left() -> int:
	var n := 0
	for c in caches:
		for crate: Dictionary in c.crates:
			if crate.kind == SalvageCrate.Kind.FLARE and crate.amount > 0.0:
				n += 1
	return n


func summary() -> String:
	var length := 0.0
	for r in roads:
		length += r.length
	var freezers := halls.filter(func(h): return h.kind == HallKind.FREEZER).size()
	var remote := depots.filter(func(d): return d.remote).size()
	return "Seed %s: %d towers, %d shelters, %d roads (%.0f km), %d freezers, %d ovens, %d depots (%d remote, %.0f L), %d salvage caches (%d salvage, %d flares), region %.0f x %.0f km%s" % [
		seed_text, towers.size(), shelters.size(), roads.size(), length / 1000.0, freezers,
		halls.size() - freezers, depots.size(), remote,
		depot_litres_left(), caches.size(), salvage_left(), flares_left(), bounds.size.x / 1000.0, bounds.size.y / 1000.0,
		"" if attempts == 0 else ", %d reseeds" % attempts]
