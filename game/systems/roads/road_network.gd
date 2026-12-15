class_name RoadNetwork
extends Node3D
## Builds a hand-placed road graph (a RouteLayout) into the world: tarmac and ice strips
## tagged with their surfaces, a collapsed stretch with rubble and rough ground around it,
## reflector posts, signs, a Shelter at each shelter stop and SalvageCrates at each site.
## The shelter map (RouteMap) and the HUD read the same layout.

const ROAD := preload("res://data/surfaces/road.tres")
const ICE := preload("res://data/surfaces/ice.tres")
const ROUGH := preload("res://data/surfaces/rough.tres")
const ROAD_TOP := 0.04

@export var layout: RouteLayout
## Reflector posts line the road every this many metres.
@export var post_spacing_m := 40.0
## Rubble blocks the collapsed stretch this far either side of the road's centre...
@export var collapse_half_width_m := 26.0
## ...and rough, bumpy ground reaches this far around it.
@export var collapse_rough_m := 75.0
@export var rng_seed := 5

var _road_mat: ShaderMaterial
var _ice_mat := StandardMaterial3D.new()
var _rubble_mat := StandardMaterial3D.new()
var _bump_mat := StandardMaterial3D.new()
var _rough_mat := StandardMaterial3D.new()
var _post_spots: Array[Transform3D] = []
var _shelters := {}  # StringName -> Shelter
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	assert(layout != null, "RoadNetwork needs a RouteLayout")
	_rng.seed = rng_seed
	_road_mat = ShaderMaterial.new()
	_road_mat.shader = preload("res://art/environment/road_wet.gdshader")
	_ice_mat.albedo_color = Color("cfe9f5")
	_ice_mat.roughness = 0.08
	_ice_mat.metallic_specular = 1.0
	_rubble_mat.albedo_color = Color("2f2833")
	_rubble_mat.roughness = 0.9
	_bump_mat.albedo_color = Color("5a4a63")
	_rough_mat.albedo_color = Color("3b3340")
	_rough_mat.roughness = 1.0
	for span in layout.spans:
		_build_span(span)
	for stop in layout.stops:
		_build_stop(stop)
	_build_posts()


func shelter(id: StringName) -> Shelter:
	return _shelters.get(id)


func shelters() -> Array[Shelter]:
	var out: Array[Shelter] = []
	for s: Shelter in _shelters.values():
		out.append(s)
	return out


func stop_position(id: StringName) -> Vector3:
	return layout.stop(id).world_position()


## World points of a stop's road to a neighbour, at a fraction along the span (0 at `from`).
func point_on(span: RoadSpan, t: float) -> Vector3:
	return stop_position(span.from).lerp(stop_position(span.to), t)


func _build_span(span: RoadSpan) -> void:
	var a := stop_position(span.from)
	var b := stop_position(span.to)
	var length := a.distance_to(b)
	var dir := (b - a) / length
	var yaw := atan2(dir.x, dir.z)
	# Cut the span into pieces: road, ice, or collapsed.
	var cuts: Array[float] = [0.0, 1.0]
	if span.has_ice():
		cuts.append_array([span.ice_from, span.ice_to])
	if span.is_broken():
		cuts.append_array([span.broken_from, span.broken_to])
	cuts.sort()
	for i in cuts.size() - 1:
		var t0 := cuts[i]
		var t1 := cuts[i + 1]
		if t1 - t0 < 0.0001:
			continue
		var mid := (t0 + t1) / 2.0
		if span.is_broken() and mid > span.broken_from and mid < span.broken_to:
			_build_collapse(a.lerp(b, t0), a.lerp(b, t1), yaw)
			continue
		var icy := span.has_ice() and mid > span.ice_from and mid < span.ice_to
		var p0 := a.lerp(b, t0)
		var p1 := a.lerp(b, t1)
		_strip(p0, p1, yaw, ICE if icy else ROAD, _ice_mat if icy else _road_mat, 0.01 if icy else 0.0)
		# Reflector posts both sides, none on ice (it's a frozen-over stretch).
		if not icy:
			var d := ceilf(t0 * length / post_spacing_m) * post_spacing_m
			while d < t1 * length:
				for side: float in [-1.0, 1.0]:
					var p: Vector3 = a + dir * d + Vector3(dir.z, 0.0, -dir.x) * side * (layout.road_width_m / 2.0 + 1.7)
					_post_spots.append(Transform3D(Basis(Vector3.UP, yaw), p))
				d += post_spacing_m


## A flat slab of road from p0 to p1, tagged with its surface.
func _strip(p0: Vector3, p1: Vector3, yaw: float, surface: SurfaceType, mat: Material, lift: float) -> void:
	var length := p0.distance_to(p1)
	var body := StaticBody3D.new()
	body.name = "%s%d" % [surface.display_name, get_child_count()]
	body.position = (p0 + p1) / 2.0 + Vector3.UP * (ROAD_TOP + lift - 0.1)
	body.rotation.y = yaw
	body.set_meta(&"surface", surface)
	_add_box(body, Vector3(layout.road_width_m, 0.2, length), Vector3.ZERO, mat)
	add_child(body)


## A collapsed stretch: rubble walls and slabs block the road and the ground beside it,
## with rough, bumpy ground around that for the detour.
func _build_collapse(p0: Vector3, p1: Vector3, yaw: float) -> void:
	var root := Node3D.new()
	root.name = "Collapse"
	root.position = (p0 + p1) / 2.0
	root.rotation.y = yaw
	add_child(root)
	var length := p0.distance_to(p1)
	var half_w := collapse_half_width_m
	# Rough ground (tagged) under the whole detour area, leaving the road beyond the gap
	# uncovered so the two surfaces don't fight.
	var rough := StaticBody3D.new()
	rough.set_meta(&"surface", ROUGH)
	var reach := (length + collapse_rough_m) / 2.0
	var band_w := collapse_rough_m - layout.road_width_m / 2.0
	var band_z := reach - length / 2.0
	_add_box(rough, Vector3(collapse_rough_m * 2.0, 0.2, length), Vector3(0.0, -0.07, 0.0), _rough_mat)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_add_box(rough, Vector3(band_w, 0.2, band_z),
				Vector3(sx * (layout.road_width_m / 2.0 + band_w / 2.0), -0.07, sz * (length / 2.0 + band_z / 2.0)), _rough_mat)
	root.add_child(rough)
	# Rubble: tall broken blocks across the road, too big to drive over.
	var z := -length / 2.0
	while z < length / 2.0:
		var x := -half_w
		while x < half_w:
			var size := Vector3(_rng.randf_range(3.0, 6.0), _rng.randf_range(1.6, 3.2), _rng.randf_range(3.0, 6.0))
			var block := StaticBody3D.new()
			block.position = Vector3(x + size.x / 2.0, size.y / 2.0 - 0.3, z + size.z / 2.0)
			block.rotation = Vector3(_rng.randf_range(-0.25, 0.25), _rng.randf_range(0.0, PI), _rng.randf_range(-0.25, 0.25))
			_add_box(block, size, Vector3.ZERO, _rubble_mat)
			root.add_child(block)
			x += size.x * 0.8
		z += 4.5
	# Tilted slabs of road at each end, so it reads as road that fell in.
	for end: float in [-1.0, 1.0]:
		var slab := StaticBody3D.new()
		slab.position = Vector3(0.0, 0.6, end * (length / 2.0 + 1.5))
		slab.rotation.x = end * deg_to_rad(14.0)
		_add_box(slab, Vector3(layout.road_width_m, 0.3, 6.0), Vector3.ZERO, _road_mat)
		root.add_child(slab)
	# Bumps over the rough ground, thinner near the rubble's edge.
	for i in 700:
		var pos := Vector3(_rng.randf_range(-collapse_rough_m, collapse_rough_m), 0.0,
			_rng.randf_range(-(length + collapse_rough_m) / 2.0, (length + collapse_rough_m) / 2.0))
		if absf(pos.x) < half_w + 2.0 and absf(pos.z) < length / 2.0 + 2.0:
			continue
		if absf(pos.x) < layout.road_width_m and absf(pos.z) > length / 2.0 + 4.0:
			continue  # keep the road itself clear
		var size := Vector3(_rng.randf_range(0.6, 2.0), _rng.randf_range(0.08, 0.25), _rng.randf_range(0.6, 2.0))
		var bump := StaticBody3D.new()
		bump.position = pos + Vector3.UP * size.y / 2.0
		bump.rotation.y = _rng.randf_range(0.0, PI)
		bump.set_meta(&"surface", ROUGH)
		_add_box(bump, size, Vector3.ZERO, _bump_mat)
		root.add_child(bump)
	# Warning barriers across the road before each end.
	var stripe := StandardMaterial3D.new()
	stripe.albedo_color = Color("f4a259")
	stripe.emission_enabled = true
	stripe.emission = Color("f4a259")
	stripe.emission_energy_multiplier = 1.5
	for end: float in [-1.0, 1.0]:
		var bar := StaticBody3D.new()
		bar.position = Vector3(0.0, 0.6, end * (length / 2.0 + 30.0))
		_add_box(bar, Vector3(layout.road_width_m - 1.0, 0.5, 0.4), Vector3.ZERO, stripe)
		root.add_child(bar)
		var sign := Label3D.new()
		sign.text = "ROAD OUT\nGO AROUND"
		sign.font_size = 120
		sign.pixel_size = 0.012
		sign.modulate = Color("f4a259")
		sign.position = Vector3(0.0, 2.2, end * (length / 2.0 + 30.0))
		sign.rotation.y = PI if end < 0.0 else 0.0  # readable from the approaching side
		root.add_child(sign)


func _build_stop(stop: RouteStop) -> void:
	var pos := stop.world_position()
	match stop.kind:
		RouteStop.Kind.SHELTER:
			var s := Shelter.new()
			s.name = "Shelter_%s" % stop.id
			s.label = stop.label
			s.stock_parts = stop.stock_parts.duplicate()
			s.pantry_rations = stop.pantry_rations
			s.pantry_repair_kits = stop.pantry_repair_kits
			var next := layout.neighbours(stop.id)
			var facing := Vector3.FORWARD
			if not next.is_empty():
				facing = (next[0].world_position() - pos).normalized()
			s.transform = Transform3D(Basis.looking_at(-facing, Vector3.UP), pos)
			add_child(s)
			_shelters[stop.id] = s
		RouteStop.Kind.SITE:
			_build_site(stop)
		_:
			_joint(pos)
	if not stop.sign_text.is_empty():
		_signpost(pos, stop.sign_text)


## A round patch where spans meet, so corners have no gaps.
func _joint(pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = pos + Vector3.UP * (ROAD_TOP - 0.1)
	body.set_meta(&"surface", ROAD)
	var shape := CylinderShape3D.new()
	shape.radius = layout.road_width_m / 2.0 + 0.5
	shape.height = 0.2
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	var mesh := CylinderMesh.new()
	mesh.top_radius = shape.radius
	mesh.bottom_radius = shape.radius
	mesh.height = 0.2
	mesh.material = _road_mat
	var view := MeshInstance3D.new()
	view.mesh = mesh
	body.add_child(view)
	add_child(body)


## A salvage yard: crates in a loose ring on rough ground.
func _build_site(stop: RouteStop) -> void:
	var root := Node3D.new()
	root.name = "Site_%s" % stop.id
	root.position = stop.world_position()
	add_child(root)
	if stop.rough_radius_m > 0.0:
		var rough := StaticBody3D.new()
		rough.set_meta(&"surface", ROUGH)
		var shape := CylinderShape3D.new()
		shape.radius = stop.rough_radius_m
		shape.height = 0.2
		var col := CollisionShape3D.new()
		col.shape = shape
		col.position.y = -0.07
		rough.add_child(col)
		var mesh := CylinderMesh.new()
		mesh.top_radius = shape.radius
		mesh.bottom_radius = shape.radius
		mesh.height = 0.2
		mesh.material = _rough_mat
		var view := MeshInstance3D.new()
		view.mesh = mesh
		view.position.y = -0.07
		rough.add_child(view)
		root.add_child(rough)
		for i in int(stop.rough_radius_m * 2.0):
			var a := _rng.randf() * TAU
			var r := sqrt(_rng.randf()) * stop.rough_radius_m
			if r < 16.0:
				continue  # leave the yard itself clear to park in
			var size := Vector3(_rng.randf_range(0.6, 2.0), _rng.randf_range(0.08, 0.22), _rng.randf_range(0.6, 2.0))
			var bump := StaticBody3D.new()
			bump.position = Vector3(cos(a) * r, size.y / 2.0, sin(a) * r)
			bump.rotation.y = _rng.randf_range(0.0, PI)
			bump.set_meta(&"surface", ROUGH)
			_add_box(bump, size, Vector3.ZERO, _bump_mat)
			root.add_child(bump)
	var crates: Array[SalvageCrate] = []
	if stop.fuel_l > 0.0:
		crates.append(_crate(SalvageCrate.Kind.FUEL, stop.fuel_l, null))
	if stop.rations > 0:
		crates.append(_crate(SalvageCrate.Kind.RATIONS, stop.rations, null))
	if stop.repair_kits > 0:
		crates.append(_crate(SalvageCrate.Kind.REPAIR_KITS, stop.repair_kits, null))
	for p in stop.parts:
		crates.append(_crate(SalvageCrate.Kind.PART, 1, p))
	for i in crates.size():
		var a := TAU * i / crates.size() + 0.4
		crates[i].position = Vector3(cos(a), 0.0, sin(a)) * 9.0
		crates[i].rotation.y = -a
		root.add_child(crates[i])
	# A tall lamp over the yard, to spot it from the road.
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color("7fd8f0")
	glow.emission_enabled = true
	glow.emission = Color("7fd8f0")
	glow.emission_energy_multiplier = 4.0
	var pole := CylinderMesh.new()
	pole.top_radius = 0.2
	pole.bottom_radius = 0.2
	pole.height = 18.0
	pole.material = _rubble_mat
	# At the yard's edge, between crates, so the middle stays clear to park in.
	var lamp_at := Vector3(cos(0.4 + PI / maxf(crates.size(), 1.0)), 0.0, sin(0.4 + PI / maxf(crates.size(), 1.0))) * 14.0
	var pv := MeshInstance3D.new()
	pv.mesh = pole
	pv.position = lamp_at + Vector3.UP * 9.0
	root.add_child(pv)
	var bulb := SphereMesh.new()
	bulb.radius = 0.6
	bulb.height = 1.2
	bulb.material = glow
	var bv := MeshInstance3D.new()
	bv.mesh = bulb
	bv.position = lamp_at + Vector3.UP * 18.5
	root.add_child(bv)
	var light := OmniLight3D.new()
	light.light_color = Color("7fd8f0")
	light.light_energy = 2.5
	light.omni_range = 35.0
	light.position = lamp_at + Vector3.UP * 18.0
	root.add_child(light)


func _crate(kind: SalvageCrate.Kind, amount: float, part: PartDef) -> SalvageCrate:
	var c := SalvageCrate.new()
	c.kind = kind
	c.amount = amount
	c.part = part
	return c


func _signpost(pos: Vector3, text: String) -> void:
	var post := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = Vector3(0.2, 3.0, 0.2)
	m.material = _rubble_mat
	post.mesh = m
	post.position = pos + Vector3(layout.road_width_m / 2.0 + 3.0, 1.5, 0.0)
	add_child(post)
	var sign := Label3D.new()
	sign.text = text
	sign.font_size = 96
	sign.pixel_size = 0.012
	sign.modulate = Color("b98cff")
	sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sign.position = post.position + Vector3.UP * 2.4
	add_child(sign)


## Reflector posts as two multimeshes (posts and glowing caps).
func _build_posts() -> void:
	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color("2b2330")
	var cap_mat := StandardMaterial3D.new()
	cap_mat.albedo_color = Color("ffa64d")
	cap_mat.emission_enabled = true
	cap_mat.emission = Color("ffa64d")
	cap_mat.emission_energy_multiplier = 5.0
	var post := BoxMesh.new()
	post.size = Vector3(0.18, 1.0, 0.18)
	post.material = post_mat
	var cap := BoxMesh.new()
	cap.size = Vector3(0.2, 0.22, 0.2)
	cap.material = cap_mat
	var posts := Node3D.new()
	posts.name = "Posts"
	add_child(posts)
	for pair in [[post, 0.5], [cap, 1.1]]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = pair[0]
		mm.instance_count = _post_spots.size()
		for i in _post_spots.size():
			var t := _post_spots[i]
			mm.set_instance_transform(i, t.translated(Vector3.UP * pair[1]))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		posts.add_child(mmi)


func _add_box(body: StaticBody3D, size: Vector3, offset: Vector3, mat: Material) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = offset
	body.add_child(col)
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	var view := MeshInstance3D.new()
	view.mesh = mesh
	view.position = offset
	body.add_child(view)
