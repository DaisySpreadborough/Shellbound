class_name IndustrialHall
extends Node3D
## One of a region's giant halls, grey-boxed, built over a stretch of road:
## - FREEZER: a drive-in cold store. Insulated white walls, strip curtains in the
##   doorways, cold strip lights under the trusses, stacks of frozen stock and columns.
##   Its floor (and the road through it) is ice.
## - OVEN: an impossibly large industrial oven. Dark steel walls lined with glowing
##   heating elements, coils under the roof, giant baking racks. Its floor is hot plate,
##   which wears tyres and burns fuel faster.
## A doorway is cut wherever a road meets a wall (RegionGenerator._cut_doors). The floor
## itself is the region's ground, flattened and given the hall's surface by RegionWorld.
## Built in the hall's own frame: u along the hall, v across it, y up from the floor.

const AMBER := Color("f4a259")
const ICE_BLUE := Color("bfe8ff")
const WALL := 3.0
const RIB_EVERY := 40.0
const TRUSS_EVERY := 60.0
const LIGHT_EVERY := 130.0
const MAX_LIGHTS := 14
const ATMOSPHERE := preload("res://data/atmosphere.tres")
const HALL_AIR := preload("res://systems/atmosphere/hall_air.gdshader")

var plan: RegionPlan
var index := 0
var hall: Dictionary

var _freezer := true
var _half := Vector2.ZERO
var _height := 90.0
var _road_points := PackedVector2Array()
var _wall_body: StaticBody3D
var _multi := {}  # look -> Array of Transform3D


func _ready() -> void:
	add_to_group(&"hall")
	_freezer = hall.kind == RegionPlan.HallKind.FREEZER
	_half = hall.half
	_height = hall.height
	name = ("ColdStore_%d" if _freezer else "Oven_%d") % index
	# Every road point inside (or just outside) the hall, in its frame, to keep clear.
	for r in plan.roads:
		for p: Vector2 in r.points:
			var q := RegionPlan.hall_local(hall, p)
			if absf(q.x) < _half.x + 40.0 and absf(q.y) < _half.y + 40.0:
				_road_points.append(q)
	_wall_body = StaticBody3D.new()
	_wall_body.name = "Walls"
	add_child(_wall_body)
	_build_walls()
	_build_roof()
	if _freezer:
		_build_freezer()
	else:
		_build_oven()
	_build_lights()
	_build_air()
	for look: String in _multi:
		_flush(look)


## Which kind, for logs and tests.
func kind_name() -> String:
	return RegionPlan.HALL_NAMES[hall.kind]


## Hall frame (u along, y up, v across) to this node's local space.
static func lv(u: float, y: float, v: float) -> Vector3:
	return Vector3(u, y, -v)


# Walls, doors and roof ---------------------------------------------------------------

func _build_walls() -> void:
	var door_h: float = plan.tuning.hall_door_height_m
	var wall_look := "freezer_wall" if _freezer else "oven_wall"
	var rib_look := "freezer_rib" if _freezer else "oven_rib"
	for side in 4:
		var along_u := side >= 2
		var length: float = _half.x * 2.0 if along_u else _half.y * 2.0
		var fixed: float = (_half.y if side == 3 else -_half.y) if along_u else (_half.x if side == 1 else -_half.x)
		# Door gaps along this wall, as [from, to] in its own coordinate.
		var gaps: Array = []
		for d: Dictionary in hall.doors:
			if d.side == side:
				gaps.append([d.at - d.width * 0.5, d.at + d.width * 0.5])
		gaps.sort_custom(func(a, b): return a[0] < b[0])
		var cursor := -length * 0.5
		var spans: Array = []
		for g: Array in gaps:
			if g[0] > cursor:
				spans.append([cursor, g[0]])
			cursor = maxf(cursor, g[1])
		if cursor < length * 0.5:
			spans.append([cursor, length * 0.5])
		for s: Array in spans:
			_wall_box(along_u, fixed, s[0], s[1], -8.0, _height, wall_look)
			if not _freezer:
				# Heating elements along the inside of the wall, in every span.
				var inward := -signf(fixed)
				for y: float in [12.0, 30.0, 52.0, 78.0, 104.0]:
					if y < _height - 8.0:
						_wall_strip(along_u, fixed + inward * (WALL * 0.5 + 1.2), s[0] + 2.0, s[1] - 2.0, y, "oven_element")
		for g: Array in gaps:
			var mid: float = (g[0] + g[1]) * 0.5
			_wall_box(along_u, fixed, g[0], g[1], door_h, _height, wall_look)
			_door_dressing(along_u, fixed, mid, g[1] - g[0], door_h)
		# Ribs up the outside, every 40 m, skipping doorways.
		var x := -length * 0.5 + RIB_EVERY * 0.5
		var out := signf(fixed)
		while x < length * 0.5:
			var in_gap := false
			for g: Array in gaps:
				in_gap = in_gap or (x > g[0] - 3.0 and x < g[1] + 3.0)
			if not in_gap:
				var c := lv(x, _height * 0.5 - 4.0, fixed + out * (WALL * 0.5 + 1.0)) if along_u \
					else lv(fixed + out * (WALL * 0.5 + 1.0), _height * 0.5 - 4.0, x)
				_add(rib_look, Transform3D(Basis.from_scale(Vector3(2.0, _height + 8.0, 2.0)), c))
			x += RIB_EVERY


func _wall_box(along_u: bool, fixed: float, from: float, to: float, y0: float, y1: float, look: String) -> void:
	if to - from < 0.5 or y1 - y0 < 0.5:
		return
	var mid := (from + to) * 0.5
	var c := lv(mid, (y0 + y1) * 0.5, fixed) if along_u else lv(fixed, (y0 + y1) * 0.5, mid)
	var size := Vector3(to - from, y1 - y0, WALL) if along_u else Vector3(WALL, y1 - y0, to - from)
	_add(look, Transform3D(Basis.from_scale(size), c))
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = c
	_wall_body.add_child(col)


func _wall_strip(along_u: bool, fixed: float, from: float, to: float, y: float, look: String) -> void:
	if to - from < 1.0:
		return
	var mid := (from + to) * 0.5
	var c := lv(mid, y, fixed) if along_u else lv(fixed, y, mid)
	var size := Vector3(to - from, 1.2, 1.2) if along_u else Vector3(1.2, 1.2, to - from)
	_add(look, Transform3D(Basis.from_scale(size), c))


## A frame round each doorway, a sign over it and, in a freezer, strip curtains.
func _door_dressing(along_u: bool, fixed: float, mid: float, width: float, door_h: float) -> void:
	var out := signf(fixed)
	var frame_look := "freezer_rib" if _freezer else "oven_element"
	for s: float in [-1.0, 1.0]:
		var p := mid + s * (width * 0.5 + 1.0)
		var c := lv(p, door_h * 0.5, fixed + out * 1.5) if along_u else lv(fixed + out * 1.5, door_h * 0.5, p)
		_add("door_frame", Transform3D(Basis.from_scale(Vector3(2.4, door_h + 2.0, 2.4)), c))
		# A band of glow (frost-blue or furnace-orange) up the inside of each jamb.
		_add(frame_look if not _freezer else "freezer_light", Transform3D(Basis.from_scale(Vector3(0.6, door_h - 2.0, 0.6)),
			c + (lv(0.0, 0.0, -out * 1.3) if along_u else lv(-out * 1.3, 0.0, 0.0))))
	var top := lv(mid, door_h + 1.0, fixed + out * 1.5) if along_u else lv(fixed + out * 1.5, door_h + 1.0, mid)
	var top_size := Vector3(width + 4.0, 2.0, 2.0) if along_u else Vector3(2.0, 2.0, width + 4.0)
	_add("door_frame", Transform3D(Basis.from_scale(top_size + Vector3(0.4, 0.4, 0.4)), top))
	var sign := Label3D.new()
	sign.text = ("COLD STORE %d" if _freezer else "OVEN %d") % (index + 1)
	sign.font_size = 200
	sign.pixel_size = 0.04
	sign.modulate = ICE_BLUE if _freezer else AMBER
	sign.outline_size = 0
	var face := lv(0, 0, 0)
	if along_u:
		face = lv(0.0, 0.0, out)
		sign.position = lv(mid, door_h + 8.0, fixed + out * (WALL * 0.5 + 0.3))
	else:
		face = lv(out, 0.0, 0.0)
		sign.position = lv(fixed + out * (WALL * 0.5 + 0.3), door_h + 8.0, mid)
	sign.basis = Basis.looking_at(-face, Vector3.UP)
	add_child(sign)
	if _freezer:
		# Strip curtains: soft, see-through, no collision.
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.8, 0.92, 1.0, 0.35)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.roughness = 0.2
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		var strip := BoxMesh.new()
		strip.size = Vector3(1.0, 1.0, 1.0)
		strip.material = mat
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = strip
		var count := int(width / 1.4)
		mm.instance_count = count
		for k in count:
			var p := mid - width * 0.5 + 0.7 + k * 1.4
			var c := lv(p, door_h * 0.5, fixed) if along_u else lv(fixed, door_h * 0.5, p)
			var size := Vector3(1.2, door_h, 0.08) if along_u else Vector3(0.08, door_h, 1.2)
			mm.set_instance_transform(k, Transform3D(Basis.from_scale(size), c))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Curtain"
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 900.0
		add_child(mmi)


func _build_roof() -> void:
	var size := Vector3(_half.x * 2.0 + 8.0, 4.0, _half.y * 2.0 + 8.0)
	_add("hall_roof", Transform3D(Basis.from_scale(size), lv(0.0, _height + 2.0, 0.0)))
	# Lattice trusses across the hall under the roof, in 10 m bays.
	var across := Basis(Vector3(0, 0, -1), Vector3.UP, Vector3(1, 0, 0))
	var u := -_half.x + TRUSS_EVERY
	while u < _half.x - 1.0:
		var bays := ceili(_half.y * 2.0 / 10.0)
		var bay := _half.y * 2.0 / bays
		for k in bays:
			var v := -_half.y + (k + 0.5) * bay
			_add("truss", Transform3D(across * Basis.from_scale(Vector3(bay / 10.0, 1.0, 1.0)), lv(u, _height - 4.0, v)))
		u += TRUSS_EVERY


# Interiors ---------------------------------------------------------------------------

func _build_freezer() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_int, index, "freezer"])
	# Cold strip lights under the trusses, in three rows.
	var u := -_half.x + TRUSS_EVERY
	while u < _half.x - 1.0:
		for f: float in [-0.5, 0.0, 0.5]:
			_add("freezer_light", Transform3D(Basis.from_scale(Vector3(2.0, 0.8, 36.0)), lv(u + 4.0, _height - 8.6, f * _half.y)))
		u += TRUSS_EVERY
	# Columns on a grid, then stacks of frozen stock between them, clear of the roads.
	_columns(120.0, 90.0, "freezer_rib")
	var body := _solid_body("Stock")
	var su := -_half.x + 40.0
	while su < _half.x - 40.0:
		var sv := -_half.y + 30.0
		while sv < _half.y - 30.0:
			var size := Vector3(rng.randf_range(30.0, 55.0), rng.randf_range(12.0, 46.0), rng.randf_range(14.0, 24.0))
			if rng.randf() < 0.75 and _clear(su, sv, maxf(size.x, size.z) * 0.6 + 18.0):
				var c := lv(su, size.y * 0.5, sv)
				_add("freezer_stock", Transform3D(Basis.from_scale(size), c))
				_box_shape(body, size, c)
			sv += 34.0
		su += 70.0


func _build_oven() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_int, index, "oven"])
	# Coils under the roof: glowing bars along the hall, rows across it.
	var rows := int(_half.y * 2.0 / 24.0)
	for k in rows:
		var v := -_half.y + 12.0 + k * 24.0
		_add("oven_element", Transform3D(Basis.from_scale(Vector3(_half.x * 2.0 - 8.0, 1.4, 1.4)), lv(0.0, _height - 12.0, v)))
	_columns(140.0, 100.0, "oven_rib")
	# Giant baking racks: four posts and three trays, clear of the roads.
	var body := _solid_body("Racks")
	var su := -_half.x + 70.0
	while su < _half.x - 70.0:
		var sv := -_half.y + 55.0
		while sv < _half.y - 55.0:
			if rng.randf() < 0.7 and _clear(su, sv, 70.0):
				_rack(body, su, sv, Vector2(rng.randf_range(70.0, 100.0), rng.randf_range(40.0, 60.0)))
			sv += 100.0
		su += 140.0


func _rack(body: StaticBody3D, u: float, v: float, size: Vector2) -> void:
	var top := minf(_height - 25.0, 70.0)
	for a: float in [-0.5, 0.5]:
		for b: float in [-0.5, 0.5]:
			var c := lv(u + a * size.x, top * 0.5, v + b * size.y)
			_add("oven_rack", Transform3D(Basis.from_scale(Vector3(3.0, top, 3.0)), c))
			_box_shape(body, Vector3(3.0, top, 3.0), c)
	for y: float in [top * 0.3, top * 0.62, top]:
		_add("oven_tray", Transform3D(Basis.from_scale(Vector3(size.x + 4.0, 1.5, size.y + 4.0)), lv(u, y, v)))
		# Something baking on each tray.
		_add("oven_floor", Transform3D(Basis.from_scale(Vector3(size.x * 0.7, 5.0, size.y * 0.6)), lv(u, y + 3.2, v)))


func _columns(step_u: float, step_v: float, look: String) -> void:
	var body := _solid_body("Columns")
	var u := -_half.x + step_u
	while u < _half.x - 20.0:
		var v := -_half.y + step_v * 0.5
		while v < _half.y - 20.0:
			if _clear(u, v, 14.0):
				var c := lv(u, _height * 0.5, v)
				_add(look, Transform3D(Basis.from_scale(Vector3(5.0, _height, 5.0)), c))
				_box_shape(body, Vector3(5.0, _height, 5.0), c)
			v += step_v
		u += step_u


## Omni lights along the roads through the hall (the roof shades the region's light).
func _build_lights() -> void:
	var col := Color(0.75, 0.9, 1.0) if _freezer else Color(1.0, 0.5, 0.2)
	var placed := PackedVector2Array()
	for q in _road_points:
		if placed.size() >= MAX_LIGHTS:
			break
		if absf(q.x) > _half.x - 10.0 or absf(q.y) > _half.y - 10.0:
			continue
		var far_enough := true
		for p in placed:
			far_enough = far_enough and p.distance_to(q) > LIGHT_EVERY
		if not far_enough:
			continue
		placed.append(q)
		var light := OmniLight3D.new()
		light.light_color = col
		light.light_energy = 3.0 if _freezer else 4.0
		light.omni_range = 140.0
		light.omni_attenuation = 0.8
		light.shadow_enabled = false
		# The lamps glow through the hall's mist or haze.
		light.light_volumetric_fog_energy = 2.5 if _freezer else 1.5
		light.position = lv(q.x, 36.0, q.y)
		add_child(light)


## The air that fills the hall (volumetric fog, so off on Low quality): cold mist rolling
## over a freezer's ice, hot glowing haze rising in an oven. See hall_air.gdshader.
func _build_air() -> void:
	var t: AtmosphereTuning = ATMOSPHERE
	var air := FogVolume.new()
	air.name = "Air"
	air.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	air.size = Vector3(_half.x * 2.0, _height, _half.y * 2.0)
	air.position = lv(0.0, _height * 0.5, 0.0)
	var m := ShaderMaterial.new()
	m.shader = HALL_AIR
	m.set_shader_parameter(&"oven", not _freezer)
	m.set_shader_parameter(&"density", t.freezer_density if _freezer else t.oven_density)
	m.set_shader_parameter(&"albedo", t.freezer_mist if _freezer else t.oven_haze)
	m.set_shader_parameter(&"glow", t.oven_glow)
	m.set_shader_parameter(&"glow_energy", 0.0 if _freezer else t.oven_glow_energy)
	air.material = m
	add_child(air)


# Helpers -----------------------------------------------------------------------------

## True when a hall-frame point is at least `r` from every road (plus the road's width).
func _clear(u: float, v: float, r: float) -> bool:
	var q := Vector2(u, v)
	var need := r + plan.tuning.road_width_m * 0.5
	for p in _road_points:
		if p.distance_squared_to(q) < need * need:
			return false
	return true


func _solid_body(n: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = n
	add_child(body)
	return body


func _box_shape(body: StaticBody3D, size: Vector3, at: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = at
	body.add_child(col)


func _add(look: String, xf: Transform3D) -> void:
	if not _multi.has(look):
		_multi[look] = []
	_multi[look].append(xf)


## The mesh each look is drawn with: PropLibrary's models and textured materials for
## the structure, glowing grey-box parts for lights and heating elements.
static func mesh_for(look: String) -> Mesh:
	match look:
		"freezer_wall":
			# Insulated sandwich panels: white, seamed, with cold blue-grey streaks.
			return PropLibrary.box("w_cladding", {tint = Color(0.86, 0.89, 0.92), tex_size = 9.0,
				seam_across = 6.0, seam_up = 12.0, normal_strength = 0.5, streak_color = Color(0.5, 0.55, 0.6),
				streak_amount = 0.35, streak_length = 30.0, dirt_height = 4.0, dirt_color = Color(0.55, 0.6, 0.66)})
		"oven_wall":
			# Riveted steel plate, scorched dark.
			return PropLibrary.box("w_concrete", {base = "plates", tint = Color(0.45, 0.38, 0.36), tex_size = 7.0,
				metallic = 0.6, seam_across = 0.0, seam_up = 14.0, streak_color = Color(0.08, 0.06, 0.05),
				streak_amount = 0.7, streak_length = 40.0, grime_amount = 0.5, dirt_height = 6.0})
		"freezer_rib", "oven_rib", "oven_rack":
			return PropLibrary.mesh("HallRib", {tint = Color(0.55, 0.6, 0.66) if look == "freezer_rib" else Color(0.14, 0.12, 0.12)})
		"door_frame":
			return PropLibrary.box("w_steel", {streak_amount = 0.3})
		"truss":
			return PropLibrary.mesh("HallTruss")
		"oven_element":
			# Heating elements: dark steel glowing in bands along their length.
			return PropLibrary.box("w_steel", {tint = Color(0.3, 0.12, 0.06), emission = Color(1.0, 0.38, 0.1),
				emission_energy = 6.0, emission_bands = 2.5, streak_amount = 0.0})
		"hall_roof":
			return PropLibrary.box("w_cladding", {tint = Color(0.32, 0.31, 0.34), tex_size = 8.0})
		"freezer_stock":
			return PropLibrary.mesh("FrozenStock")
		"oven_tray":
			return PropLibrary.mesh("OvenTray", {tint = Color(0.3, 0.26, 0.24)})
	return PropMaterials.unit_box(look)


func _flush(look: String) -> void:
	var xfs: Array = _multi[look]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh_for(look)
	mm.instance_count = xfs.size()
	for k in xfs.size():
		mm.set_instance_transform(k, xfs[k])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = look.capitalize().replace(" ", "")
	mmi.multimesh = mm
	# Curvature moves vertices in the shader; keep the whole hall from being culled early.
	mmi.extra_cull_margin = 60.0
	if look.ends_with("light") or look.ends_with("element"):
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
