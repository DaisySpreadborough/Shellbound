extends Node3D
## Vehicle dynamics test ground next to the flat track: a rocky hill road, grade ramps,
## moguls, a side slope, a tip ramp, a boulder field and log steps. Built in code from a seed, so it is
## the same every run. Place this node at the area's south-west corner.

@export var size := Vector2i(300, 400)  ## metres; one height sample per metre
@export var rng_seed := 11

const ROCK := Color("5a4a63")
const ROCK_LIGHT := Color("7a6680")
const LOG := Color("6b4a3a")
const SIGN := Color("b98cff")
## Tip ramp: a long wedge under the left wheels only, heading north (+Z). The left side
## climbs while the right stays on the ground, so the rover rolls further the higher it goes.
const TIP_RAMP_X := 90.0
const TIP_RAMP_START_Z := 40.0
const TIP_RAMP_LENGTH := 36.0
const TIP_RAMP_RISE := 2.8

var _heights := PackedFloat32Array()
var _rng := RandomNumberGenerator.new()
var _rock_mat := StandardMaterial3D.new()
var _rock_light_mat := StandardMaterial3D.new()
var _log_mat := StandardMaterial3D.new()


func _ready() -> void:
	_rng.seed = rng_seed
	_rock_mat.albedo_color = ROCK
	_rock_mat.roughness = 0.95
	_rock_light_mat.albedo_color = ROCK_LIGHT
	_rock_light_mat.roughness = 0.95
	_log_mat.albedo_color = LOG
	_build_heights()
	_build_ground()
	_build_hill_road_rocks()
	_build_grade_ramps()
	_build_tip_ramp()
	_build_boulders()
	_build_logs()
	_sign("Rocky hill road", Vector3(105, 3, 250))
	_sign("Moguls", Vector3(60, 3, 112))
	_sign("Side slope 15° / 25°", Vector3(255, 6, 12))
	_sign("Boulders", Vector3(160, 3, 22))
	_sign("Logs 0.3 / 0.45 / 0.6 m", Vector3(40, 3, 300))
	_sign("Grades 15° / 22° / 30°", Vector3(30, 3, 22))
	_sign("Tip ramp: left wheels up", Vector3(TIP_RAMP_X, 3, 26))


## Height at a local (x, z) in metres, bilinear between samples.
func height_at(x: float, z: float) -> float:
	var w := size.x + 1
	var fx := clampf(x, 0.0, size.x - 0.001)
	var fz := clampf(z, 0.0, size.y - 0.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var a := _heights[iz * w + ix]
	var b := _heights[iz * w + ix + 1]
	var c := _heights[(iz + 1) * w + ix]
	var d := _heights[(iz + 1) * w + ix + 1]
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)


func _build_heights() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = rng_seed
	noise.frequency = 0.35
	var w := size.x + 1
	var d := size.y + 1
	_heights.resize(w * d)
	for z in d:
		for x in w:
			_heights[z * w + x] = _height(float(x), float(z), noise)


func _height(x: float, z: float, noise: FastNoiseLite) -> float:
	var h := 0.0
	# Hill: 22 m high, cosine profile, steepest flanks about 23°.
	var hill := Vector2(200, 250)
	var r := Vector2(x, z).distance_to(hill)
	if r < 80.0:
		h += 22.0 * (0.5 + 0.5 * cos(PI * r / 80.0))
		# The rocky road climbs the west flank along z = 250: broken rock underfoot.
		if absf(z - 250.0) < 4.0 and x < 200.0 and x > 115.0:
			h += 0.25 * absf(noise.get_noise_2d(x, z)) + 0.1 * noise.get_noise_2d(x * 3.0, z * 3.0)
	# Moguls: alternating bumps that twist the chassis and lift wheels.
	if x > 20.0 and x < 100.0 and z > 120.0 and z < 200.0:
		var fade := _edge_fade(x, 20.0, 100.0, 6.0) * _edge_fade(z, 120.0, 200.0, 6.0)
		h += fade * 0.5 * (1.0 + sin(x * TAU / 7.0) * sin(z * TAU / 7.0))
	# Side slope: a long bank, 15° on the west face and 25° on the east, 6 m high.
	if z > 20.0 and z < 150.0:
		var fade := _edge_fade(z, 20.0, 150.0, 8.0)
		var west := (x - 230.0) * tan(deg_to_rad(15.0))
		var east := (290.0 - x) * tan(deg_to_rad(25.0))
		h += fade * clampf(minf(west, east), 0.0, 6.0)
	return h


func _edge_fade(v: float, lo: float, hi: float, ramp: float) -> float:
	return clampf(minf(v - lo, hi - v) / ramp, 0.0, 1.0)


func _build_ground() -> void:
	var w := size.x + 1
	var d := size.y + 1
	var shape := HeightMapShape3D.new()
	shape.map_width = w
	shape.map_depth = d
	shape.map_data = _heights
	var body := StaticBody3D.new()
	body.name = "Terrain"
	body.set_meta(&"surface", load("res://data/surfaces/rough.tres"))
	body.position.y = 0.02  # just above the flat ground, so the two never z-fight
	var col := CollisionShape3D.new()
	col.shape = shape
	# HeightMapShape3D is centred on its node.
	col.position = Vector3(size.x / 2.0, 0.0, size.y / 2.0)
	body.add_child(col)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in d:
		for x in w:
			st.set_uv(Vector2(x, z))
			st.add_vertex(Vector3(x, _heights[z * w + x], z))
	for z in size.y:
		for x in size.x:
			var i := z * w + x
			st.add_index(i)
			st.add_index(i + 1)
			st.add_index(i + w)
			st.add_index(i + 1)
			st.add_index(i + w + 1)
			st.add_index(i + w)
	st.generate_normals()
	var mesh := st.commit()
	var view := MeshInstance3D.new()
	view.mesh = mesh
	var mat := ShaderMaterial.new()
	mat.shader = load("res://levels/test_track/terrain.gdshader")
	view.material_override = mat
	body.add_child(view)
	add_child(body)


func _build_hill_road_rocks() -> void:
	# Loose-looking (but fixed) rocks along the road edges and a few in the wheel tracks.
	for i in 70:
		var x := _rng.randf_range(118.0, 196.0)
		var on_road := _rng.randf() < 0.35
		var z := 250.0 + (_rng.randf_range(-3.0, 3.0) if on_road else _rng.randf_range(4.0, 9.0) * (1.0 if _rng.randf() < 0.5 else -1.0))
		var s := _rng.randf_range(0.25, 0.45) if on_road else _rng.randf_range(0.5, 1.4)
		_rock(Vector3(x, height_at(x, z), z), s)


func _build_grade_ramps() -> void:
	# Three ramps up to 4 m platforms, side by side, approached heading north (+Z).
	var grades := [15.0, 22.0, 30.0]
	for i in grades.size():
		var angle := deg_to_rad(grades[i])
		var rise := 4.0
		var run := rise / tan(angle)
		var length := rise / sin(angle)
		var x := 20.0 + i * 14.0
		var z0 := 30.0
		var ramp := _box(Vector3(8.0, 0.6, length), _rock_light_mat)
		ramp.position = Vector3(x, rise / 2.0 - 0.3 * cos(angle), z0 + run / 2.0)
		ramp.rotation.x = -angle
		add_child(ramp)
		var top := _box(Vector3(8.0, rise, 12.0), _rock_mat)
		top.position = Vector3(x, rise / 2.0, z0 + run + 6.0)
		add_child(top)
		_sign("%d°" % int(grades[i]), Vector3(x, 1.5, z0 - 3.0))


func _build_tip_ramp() -> void:
	# The wedge sits under the left wheels (+X) of a rover driving along x = TIP_RAMP_X.
	# 2.1 m between the wheels: about 1.5 m up the rover leans 45°, by 2.1 m it is on its side.
	var angle := atan(TIP_RAMP_RISE / TIP_RAMP_LENGTH)
	var length := TIP_RAMP_LENGTH / cos(angle)
	var wedge := _box(Vector3(1.6, 0.6, length), _rock_light_mat)
	wedge.position = Vector3(TIP_RAMP_X + 1.1, TIP_RAMP_RISE / 2.0 - 0.3 * cos(angle), TIP_RAMP_START_Z + TIP_RAMP_LENGTH / 2.0)
	wedge.rotation.x = -angle
	add_child(wedge)
	# Height marks along the wedge: how far up the left wheels are.
	for rise in [0.5, 1.0, 1.5, 2.0, 2.5]:
		var z: float = TIP_RAMP_START_Z + TIP_RAMP_LENGTH * rise / TIP_RAMP_RISE
		_sign("%.1f m" % rise, Vector3(TIP_RAMP_X + 2.6, rise + 0.6, z))


func _build_boulders() -> void:
	for i in 90:
		var x := _rng.randf_range(125.0, 200.0)
		var z := _rng.randf_range(30.0, 110.0)
		_rock(Vector3(x, 0.0, z), _rng.randf_range(0.4, 1.5))


func _build_logs() -> void:
	var diameters := [0.3, 0.45, 0.6]
	for i in diameters.size():
		var r: float = diameters[i] / 2.0
		var body := StaticBody3D.new()
		body.position = Vector3(40.0, r, 315.0 + i * 25.0)
		body.rotation.z = PI / 2.0
		var shape := CylinderShape3D.new()
		shape.radius = r
		shape.height = 10.0
		var col := CollisionShape3D.new()
		col.shape = shape
		body.add_child(col)
		var mesh := CylinderMesh.new()
		mesh.top_radius = r
		mesh.bottom_radius = r
		mesh.height = 10.0
		mesh.material = _log_mat
		var view := MeshInstance3D.new()
		view.mesh = mesh
		body.add_child(view)
		add_child(body)


## A half-buried angular rock: a rotated box, sunk by a third of its size.
func _rock(base: Vector3, s: float) -> void:
	var dims := Vector3(s * _rng.randf_range(0.8, 1.4), s * _rng.randf_range(0.6, 1.0), s * _rng.randf_range(0.8, 1.4))
	var body := _box(dims, _rock_mat if _rng.randf() < 0.6 else _rock_light_mat)
	body.position = base + Vector3.UP * (dims.y * 0.5 - s * 0.33)
	body.rotation = Vector3(_rng.randf_range(-0.4, 0.4), _rng.randf_range(0.0, TAU), _rng.randf_range(-0.4, 0.4))
	add_child(body)


func _box(dims: Vector3, mat: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = dims
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	var mesh := BoxMesh.new()
	mesh.size = dims
	mesh.material = mat
	var view := MeshInstance3D.new()
	view.mesh = mesh
	body.add_child(view)
	return body


func _sign(text: String, pos: Vector3) -> void:
	var label := Label3D.new()
	label.text = text
	label.position = pos
	label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	label.pixel_size = 0.02
	label.font_size = 64
	label.modulate = SIGN
	label.outline_size = 12
	add_child(label)
