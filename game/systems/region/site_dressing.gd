class_name SiteDressing
extends RefCounted
## Roadside work sites: equipment set down beside the roads (and beside shelter and depot
## pads) with bipedal work robots milling about it, plus lone robots pacing the verges.
## Each site has a theme that picks its equipment:
## - POWER: a genset, a transformer, cable drums, a light mast, barriers.
## - STORES: wrapped pallets, drums, a forklift, a skip, a gas cage, a site office.
## - PIPEWORK: stacked pipes, scaffold towers, a cable drum, a skip, a light mast.
## - DEPOT: a row of the robots' charging stalls, a site office, drums, a light mast.
## sites() only reads the plan (no heights), so ContainerYard can keep its stacks off the
## same ground on any thread; layout() adds the equipment and robots for a near chunk.
## Positions are relative to the chunk's south-west corner, like the chunk's ground.
## The models are PropLibrary's "Site" pieces (art/blender/site_props.py); the robots are
## Walker nodes.

enum Kind { POWER, STORES, PIPEWORK, DEPOT }
const THEME_NAMES := ["power", "stores", "pipework", "depot"]

## Each piece's size (x, y, z) standing on y 0, centred on x/z, front at +Z: used for its
## collider and to keep pieces apart. tests/dressing_test.gd checks these against the
## models.
const SIZES := {
	"SiteForklift": Vector3(1.4, 2.35, 3.6),
	"SiteReel": Vector3(1.5, 2.4, 2.4),
	"SiteDrums": Vector3(1.2, 1.1, 1.2),
	"SiteGenerator": Vector3(2.4, 2.4, 5.4),
	"SiteLightMast": Vector3(1.9, 2.0, 3.0),
	"SitePipes": Vector3(12.0, 2.1, 3.6),
	"SiteCabin": Vector3(9.1, 3.3, 3.1),
	"SiteBarrier": Vector3(4.0, 0.82, 0.6),
	"SiteScaffold": Vector3(2.6, 8.1, 2.8),
	"SiteCrates": Vector3(2.5, 2.3, 1.2),
	"SiteTransformer": Vector3(3.4, 3.2, 2.8),
	"SiteSkip": Vector3(4.3, 1.7, 2.0),
	"SiteGasCage": Vector3(2.0, 2.0, 1.0),
	"SiteCharger": Vector3(3.9, 6.3, 3.0),
}
## Pieces shown farther out than the rest (tall, or lit).
const TALL := ["SiteLightMast", "SiteScaffold", "SiteCharger", "SiteCabin"]
## What each theme is made of: [piece, min, max].
const THEMES := {
	Kind.POWER: [["SiteGenerator", 1, 2], ["SiteTransformer", 1, 2], ["SiteReel", 2, 4], ["SiteLightMast", 1, 1],
		["SiteGasCage", 0, 1], ["SiteCharger", 0, 1]],
	Kind.STORES: [["SiteCrates", 3, 6], ["SiteDrums", 2, 5], ["SiteForklift", 1, 2], ["SiteSkip", 0, 1],
		["SiteGasCage", 0, 1], ["SiteCabin", 0, 1], ["SiteLightMast", 0, 1]],
	Kind.PIPEWORK: [["SitePipes", 1, 3], ["SiteScaffold", 1, 2], ["SiteReel", 0, 2], ["SiteSkip", 1, 1],
		["SiteLightMast", 1, 1], ["SiteGenerator", 0, 1]],
	Kind.DEPOT: [["SiteCharger", 2, 4], ["SiteCabin", 1, 1], ["SiteDrums", 1, 3], ["SiteLightMast", 1, 1],
		["SiteForklift", 0, 1]],
}
## Paint per piece (w_paint is tinted per instance): one is picked for each.
const PAINTS := {
	"SiteForklift": [Color(0.78, 0.55, 0.12), Color(0.7, 0.3, 0.12), Color(0.35, 0.38, 0.42)],
	"SiteDrums": [Color(0.17, 0.27, 0.48), Color(0.55, 0.16, 0.12), Color(0.2, 0.36, 0.25), Color(0.7, 0.45, 0.1)],
	"SiteGenerator": [Color(0.7, 0.68, 0.6), Color(0.78, 0.55, 0.12), Color(0.25, 0.35, 0.3)],
	"SiteLightMast": [Color(0.78, 0.55, 0.12), Color(0.72, 0.71, 0.68)],
	"SitePipes": [Color(0.12, 0.12, 0.13), Color(0.6, 0.4, 0.12), Color(0.45, 0.2, 0.12)],
	"SiteTransformer": [Color(0.45, 0.5, 0.48), Color(0.62, 0.63, 0.65)],
	"SiteSkip": [Color(0.75, 0.5, 0.1), Color(0.2, 0.32, 0.45), Color(0.35, 0.4, 0.25)],
	"SiteGasCage": [Color(0.18, 0.3, 0.5), Color(0.55, 0.2, 0.15), Color(0.6, 0.6, 0.6)],
	"SiteCharger": [Color(0.78, 0.55, 0.12), Color(0.62, 0.63, 0.65)],
}
## Room kept round each piece (robots walk the aisles), and round the site's edge.
const AISLE := 2.6
const EDGE := 10.0


## The work sites whose ground lies in a chunk: [{pos (chunk-local), radius, yaw (along
## the road), theme, toward_road (unit, chunk-local; zero beside a pad)}]. Same answer on
## any thread, for any level of detail.
static func sites(plan: RegionPlan, key: Vector2i) -> Array:
	var t := plan.tuning
	var c := t.chunk_size_m
	var origin := Vector2(key) * c
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_int, key.x, key.y, "sites"])
	var out: Array = []
	var reach := plan.embankment_reach()
	var segs: PackedInt32Array = plan.chunk_segments.get(key, PackedInt32Array())
	for k in range(0, segs.size(), 2):
		var pts: PackedVector2Array = plan.roads[segs[k]].points
		var a := pts[segs[k + 1]]
		var b := pts[segs[k + 1] + 1]
		var length := a.distance_to(b)
		var tries := floori(length / t.site_spacing_m + rng.randf())
		for n in tries:
			if rng.randf() >= t.site_chance:
				continue
			var along := (b - a) / maxf(length, 0.01)
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			var normal := Vector2(-along.y, along.x) * side
			var radius := rng.randf_range(16.0, 28.0)
			var p := a.lerp(b, rng.randf()) + normal * (reach + 5.0 + radius)
			var site := {pos = p - origin, radius = radius, yaw = atan2(along.x, along.y),
				theme = rng.randi() % Kind.size(), toward_road = -normal}
			if _fits(plan, key, site, out):
				out.append(site)
	for pi: int in plan.chunk_pads.get(key, []):
		var pad: Dictionary = plan.pads[pi]
		if pad.radius < 14.0 or rng.randf() >= t.pad_site_chance:
			continue
		for attempt in 4:
			var ang := rng.randf() * TAU
			var radius := rng.randf_range(14.0, 22.0)
			var dir := Vector2(cos(ang), sin(ang))
			var p: Vector2 = pad.pos + dir * (pad.radius + radius + 14.0)
			var site := {pos = p - origin, radius = radius, yaw = ang, theme = Kind.DEPOT if rng.randf() < 0.5 else rng.randi() % Kind.size(),
				toward_road = Vector2.ZERO}
			if _fits(plan, key, site, out):
				out.append(site)
				break
	return out


static func _fits(plan: RegionPlan, key: Vector2i, site: Dictionary, others: Array) -> bool:
	var t := plan.tuning
	var c := t.chunk_size_m
	var p: Vector2 = site.pos
	var r: float = site.radius
	if p.x < r + EDGE or p.y < r + EDGE or p.x > c - r - EDGE or p.y > c - r - EDGE:
		return false
	var m := p + Vector2(key) * c
	if plan.road_distance(m) < plan.embankment_reach() + 4.0 + r:
		return false
	for o: Dictionary in others:
		if p.distance_to(o.pos) < r + o.radius + 12.0:
			return false
	for pi: int in plan.chunk_pads.get(key, []):
		var pad: Dictionary = plan.pads[pi]
		if m.distance_to(pad.pos) < pad.radius + r + 10.0:
			return false
	if plan.hall_at(m, r + 50.0) >= 0:
		return false
	var keep := TowerModel.dome_radius(t.tower_radius_m) + 150.0 + r
	for tw in plan.towers:
		if m.distance_to(tw.pos) < keep:
			return false
	for cv in plan.convoys:
		if m.distance_to(cv.pos) < r + 16.0:
			return false
	var lo := plan.height_at(m)
	var hi := lo
	for k in 6:
		var h := plan.height_at(m + Vector2.from_angle(k * TAU / 6.0) * r)
		lo = minf(lo, h)
		hi = maxf(hi, h)
	return hi - lo <= t.site_max_relief_m


## A near chunk's equipment and robots.
## - pieces: piece name -> MultiMesh buffer (TRANSFORM_3D + custom data, 16 floats each;
##   custom rgb is the w_paint tint, a the wear).
## - colliders: [Transform3D, Vector3 size] boxes.
## - lamps: Transform3D of each light mast's lamp bar (-Z of the basis is where it shines).
## - walkers: dictionaries for Walker (see Walker.data).
## - sites: the sites, as sites() gives them.
static func layout(plan: RegionPlan, key: Vector2i, heights: PackedFloat32Array, cell: float) -> Dictionary:
	var t := plan.tuning
	var out := {pieces = {}, colliders = [], lamps = [], walkers = [], sites = sites(plan, key)}
	var ground := {heights = heights, cell = cell, n = int(round(t.chunk_size_m / cell))}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_int, key.x, key.y, "site pieces"])
	for site: Dictionary in out.sites:
		_site(site, ground, rng, t, out)
	_verge_walkers(plan, key, ground, rng, out)
	return out


static func _site(site: Dictionary, ground: Dictionary, rng: RandomNumberGenerator, t: RegionTuning, out: Dictionary) -> void:
	var centre: Vector2 = site.pos
	var radius: float = site.radius
	var yaw: float = site.yaw
	var placed: Array = []  # [pos, footprint radius]
	var spots: Array = []  # where robots stand to work: {p, face, rest}
	var obstacles := PackedVector3Array()
	var along := Vector2(sin(yaw), cos(yaw))
	# Barriers along the side facing the road.
	var tw: Vector2 = site.toward_road
	if tw != Vector2.ZERO and rng.randf() < 0.75:
		var n := rng.randi_range(3, 6)
		var edge := centre + tw * (radius - 1.0)
		var across := Vector2(-tw.y, tw.x)
		var face := atan2(across.x, across.y)
		for k in n:
			var p := edge + across * (k - (n - 1) * 0.5) * 4.15
			_put("SiteBarrier", p, face - PI * 0.5 + rng.randf_range(-0.04, 0.04), ground, rng, out)
			obstacles.append(Vector3(p.x, p.y, 2.0))
			placed.append([p, 2.0])
	# The theme's pieces, squared to the road, kept apart for aisles.
	var wanted: Array[String] = []
	for entry: Array in THEMES[site.theme]:
		for k in rng.randi_range(entry[1], entry[2]):
			wanted.append(entry[0])
	if site.theme == Kind.DEPOT:
		# Charging stalls in a row facing the middle of the site.
		var chargers := wanted.count("SiteCharger")
		wanted = wanted.filter(func(w: String) -> bool: return w != "SiteCharger")
		var back := centre - along.rotated(PI * 0.5) * (radius - 4.0)
		var face_in := atan2(along.rotated(PI * 0.5).x, along.rotated(PI * 0.5).y)
		for k in chargers:
			var p := back + along * (k - (chargers - 1) * 0.5) * 4.6
			_put("SiteCharger", p, face_in, ground, rng, out)
			obstacles.append(Vector3(p.x, p.y, 1.6))
			placed.append([p, 2.4])
			spots.append({p = p, face = face_in, rest = true})
	for piece: String in wanted:
		var size: Vector3 = SIZES[piece]
		var foot := Vector2(size.x, size.z).length() * 0.5
		for attempt in 24:
			var r := sqrt(rng.randf()) * maxf(radius - foot - 1.0, 1.0)
			var p := centre + Vector2.from_angle(rng.randf() * TAU) * r
			var ok := p.distance_to(centre) > 4.0  # keep the middle clear to walk through
			for q: Array in placed:
				if p.distance_to(q[0]) < foot + q[1] + AISLE:
					ok = false
					break
			if not ok:
				continue
			var face := yaw + PI * 0.5 * rng.randi_range(0, 3) + rng.randf_range(-0.08, 0.08)
			if piece == "SiteForklift":
				face = rng.randf() * TAU
			elif piece == "SiteLightMast":
				# Lamps face the middle of the site.
				var to_mid := centre - p
				face = atan2(to_mid.x, to_mid.y)
			_put(piece, p, face, ground, rng, out)
			placed.append([p, foot])
			obstacles.append(Vector3(p.x, p.y, foot))
			# A robot works at the side facing the middle.
			var to_c := (centre - p).normalized()
			var stand := p + to_c * (foot + 1.6)
			spots.append({p = stand, face = atan2(-to_c.x, -to_c.y), rest = false})
			break
	spots.append({p = centre, face = yaw, rest = false})
	# The robots.
	var kind := "Box" if rng.randf() < 0.5 else "Round"
	var paint := rng.randi()
	for k in rng.randi_range(t.site_walkers_min, t.site_walkers_max):
		if rng.randf() < 0.25:
			kind = "Round" if kind == "Box" else "Box"
		var start: Dictionary = spots[rng.randi() % spots.size()]
		out.walkers.append(_walker(kind, start.p + Vector2.from_angle(rng.randf() * TAU) * 1.5, rng.randf() * TAU,
			spots, obstacles, ground, rng, paint + (k if rng.randf() < 0.3 else 0)))


## A robot or two pacing up and down a stretch of verge, at the foot of the embankment.
static func _verge_walkers(plan: RegionPlan, key: Vector2i, ground: Dictionary, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var t := plan.tuning
	var c := t.chunk_size_m
	var origin := Vector2(key) * c
	var segs: PackedInt32Array = plan.chunk_segments.get(key, PackedInt32Array())
	if segs.is_empty():
		return
	var off := plan.embankment_reach() + 3.5
	for k in rng.randi_range(0, t.verge_walkers_max):
		var s := (rng.randi() % (segs.size() / 2)) * 2
		var pts: PackedVector2Array = plan.roads[segs[s]].points
		var a := pts[segs[s + 1]]
		var b := pts[segs[s + 1] + 1]
		var along := (b - a).normalized()
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var normal := Vector2(-along.y, along.x) * side
		var mid := a.lerp(b, rng.randf()) + normal * off
		var span := rng.randf_range(25.0, 60.0)
		var ends: Array = []
		var ok := true
		for e: float in [-1.0, 1.0]:
			var p := mid + along * span * 0.5 * e
			if plan.road_distance(p) < off - 0.5 or p.x - origin.x < 4.0 or p.y - origin.y < 4.0 \
					or p.x - origin.x > c - 4.0 or p.y - origin.y > c - 4.0:
				ok = false
			for pi: int in plan.chunk_pads.get(key, []):
				var pad: Dictionary = plan.pads[pi]
				if p.distance_to(pad.pos) < pad.radius + 10.0:
					ok = false
			if plan.hall_at(p, 20.0) >= 0:
				ok = false
			ends.append({p = p - origin, face = atan2(normal.x, normal.y) + PI, rest = false})
		if not ok:
			continue
		var kind := "Box" if rng.randf() < 0.5 else "Round"
		out.walkers.append(_walker(kind, ends[0].p, atan2(along.x, along.y), ends, PackedVector3Array(), ground, rng, rng.randi()))


static func _walker(kind: String, at: Vector2, yaw: float, spots: Array, obstacles: PackedVector3Array,
		ground: Dictionary, rng: RandomNumberGenerator, paint: int) -> Dictionary:
	return {kind = kind, pos = at, yaw = yaw, spots = spots, obstacles = obstacles,
		heights = ground.heights, cell = ground.cell, n = ground.n,
		size = rng.randf_range(0.8, 1.15), paint = paint, seed = rng.randi()}


## Put one piece down: its instance, its collider, and its lamp if it has one.
static func _put(piece: String, p: Vector2, face: float, ground: Dictionary, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var size: Vector3 = SIZES[piece]
	var basis := Basis(Vector3.UP, face)
	# Stand on the lowest corner, so nothing floats on a slope.
	var h := INF
	for corner: Vector2 in [Vector2(0.5, 0.5), Vector2(-0.5, 0.5), Vector2(0.5, -0.5), Vector2(-0.5, -0.5)]:
		var q := basis * Vector3(corner.x * size.x, 0.0, corner.y * size.z)
		h = minf(h, ground_height(ground, p + Vector2(q.x, q.z)))
	var xf := Transform3D(basis, Vector3(p.x, h - 0.04, p.y))
	var tints: Array = PAINTS.get(piece, [Color(0.6, 0.6, 0.6)])
	var tint: Color = tints[rng.randi() % tints.size()]
	if not out.pieces.has(piece):
		out.pieces[piece] = PackedFloat32Array()
	_push(out.pieces[piece], xf, Color(tint.r, tint.g, tint.b, rng.randf_range(0.1, 0.8)))
	var col_size := size
	var col_at := Vector3(0.0, size.y * 0.5, 0.0)
	if piece == "SiteCharger":
		col_size = Vector3(size.x, size.y, 0.4)  # the back plate; robots stand in the stall
		col_at = Vector3(0.0, size.y * 0.5, -1.2)
	(out.colliders as Array).append([xf * Transform3D(Basis.IDENTITY, col_at), col_size])
	if piece == "SiteLightMast":
		(out.lamps as Array).append(xf * Transform3D(Basis.looking_at(Vector3(0.0, -0.47, 0.88)), Vector3(0.0, 9.0, -0.5)))


static func _push(buf: PackedFloat32Array, xf: Transform3D, col: Color) -> void:
	var b := xf.basis
	buf.append_array([b.x.x, b.y.x, b.z.x, xf.origin.x, b.x.y, b.y.y, b.z.y, xf.origin.y,
		b.x.z, b.y.z, b.z.z, xf.origin.z, col.r, col.g, col.b, col.a])


## Ground height at a chunk-local x,z from a chunk's height grid ({heights, cell, n}).
static func ground_height(ground: Dictionary, p: Vector2) -> float:
	var cell: float = ground.cell
	var n: int = ground.n
	var hs: PackedFloat32Array = ground.heights
	var fx := clampf(p.x / cell, 0.0, n - 0.001)
	var fz := clampf(p.y / cell, 0.0, n - 0.001)
	var i := floori(fx)
	var j := floori(fz)
	var w := n + 1
	var h0 := lerpf(hs[j * w + i], hs[j * w + i + 1], fx - i)
	var h1 := lerpf(hs[(j + 1) * w + i], hs[(j + 1) * w + i + 1], fx - i)
	return lerpf(h0, h1, fz - j)
