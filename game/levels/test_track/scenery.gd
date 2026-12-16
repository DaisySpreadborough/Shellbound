extends Node3D
## Visual-only dressing for the test track (V0 mood pass): distant hills, the tower on
## the horizon, glowing roadside bollards and patches of ground mist. Nothing here
## has collision or affects driving. Built in code so it stays easy to tweak.

## The tower's base, far beyond the playable ground. The 3D model stops at
## tower_model_height_m; the sky shader draws the rest of the trunk up to the roof.
@export var tower_position := Vector3(-1500.0, 0.0, 4300.0)
@export var tower_radius_m := 220.0
@export var tower_model_height_m := 1500.0
## How high the shell's roof is, where the tower joins it.
@export var roof_height_m := 6000.0
## Hills ring the playable area between these radii.
@export var hills_inner_m := 1900.0
@export var hills_outer_m := 3300.0
@export var hills_peak_m := 560.0
## Bollards line both sides of the road every this many metres.
@export var bollard_spacing_m := 25.0
@export var bollard_offset_m := 5.2
@export var road_end_m := 1600.0
@export var bollard_light_color := Color("ffa64d")
## The test track's straight has bollards; routes light their own roads (RoadNetwork).
@export var build_bollards := true

const DARK_METAL := Color("2b2330")

var _bollard_lights: Array[OmniLight3D] = []


func _ready() -> void:
	_build_hills()
	_build_tower()
	_sync_sky()
	if build_bollards:
		_build_bollards()
	_build_mist()
	VisualQuality.changed.connect(_on_quality_changed)
	_on_quality_changed(VisualQuality.current())


## Tell the sky shader where the tower and roof are, so the trunk it draws above
## the model lines up with it.
func _sync_sky() -> void:
	var env_node := get_parent().get_node_or_null("WorldEnvironment") as WorldEnvironment
	if env_node == null or env_node.environment.sky == null:
		return
	var mat := env_node.environment.sky.sky_material as ShaderMaterial
	if mat == null:
		return
	mat.set_shader_parameter(&"tower_position", tower_position)
	mat.set_shader_parameter(&"tower_radius", tower_radius_m)
	mat.set_shader_parameter(&"roof_height", roof_height_m)


func _on_quality_changed(preset: QualityPreset) -> void:
	for l in _bollard_lights:
		l.visible = preset.marker_lights


## A ring of low hills so the horizon has a silhouette and the ground's edge is hidden.
## Lower toward the tower, so it rises out of a valley.
func _build_hills() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 11
	noise.frequency = 1.6
	noise.fractal_octaves = 4
	var tower_angle := atan2(tower_position.x, tower_position.z)
	var segments := 240
	var rings := 6
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var verts: Array[PackedVector3Array] = []
	for r in rings + 1:
		var f := float(r) / rings
		var radius := lerpf(hills_inner_m, hills_outer_m, f)
		var row := PackedVector3Array()
		for s in segments + 1:
			var a := TAU * s / segments
			var dir := Vector2(sin(a), cos(a))
			var n := noise.get_noise_2d(dir.x * 1.5, dir.y * 1.5) * 0.5 + 0.5
			var valley := 1.0 - 0.75 * exp(-pow(angle_difference(a, tower_angle) / 0.35, 2.0))
			var ridge := hills_peak_m * (0.35 + 0.9 * n) * valley
			var y := ridge * smoothstep(0.0, 0.85, f) - 6.0
			y += noise.get_noise_2d(dir.x * 5.0 + f * 2.0, dir.y * 5.0) * 60.0 * f
			row.append(Vector3(dir.x * radius, y, dir.y * radius))
		verts.append(row)
	for r in rings:
		for s in segments:
			var a := verts[r][s]
			var b := verts[r][s + 1]
			var c := verts[r + 1][s]
			var d := verts[r + 1][s + 1]
			for v in [a, c, b, b, c, d]:
				st.add_vertex(v)
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("4a3550")
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 1.0
	var mesh := MeshInstance3D.new()
	mesh.name = "Hills"
	mesh.mesh = st.commit()
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)


## The base of the tower (TowerModel). The trunk carries on in the sky shader up to the
## roof, so the model is only the part close enough to need real geometry.
func _build_tower() -> void:
	var tower := TowerModel.build(tower_radius_m, tower_model_height_m, 3, 6000.0, get_viewport().find_world_3d().environment)
	tower.position = tower_position
	add_child(tower)


## Amber bollards down both sides of the road, each with a small light.
func _build_bollards() -> void:
	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = DARK_METAL
	post_mat.metallic = 0.4
	post_mat.roughness = 0.5
	var cap_mat := StandardMaterial3D.new()
	cap_mat.albedo_color = bollard_light_color
	cap_mat.emission_enabled = true
	cap_mat.emission = bollard_light_color
	cap_mat.emission_energy_multiplier = 5.0
	var post := BoxMesh.new()
	post.size = Vector3(0.22, 1.1, 0.22)
	post.material = post_mat
	var cap := BoxMesh.new()
	cap.size = Vector3(0.24, 0.3, 0.24)
	cap.material = cap_mat
	var spots: Array[Vector3] = []
	var z := bollard_spacing_m
	while z < road_end_m:
		for side in [-1.0, 1.0]:
			spots.append(Vector3(side * bollard_offset_m, 0.0, z))
		z += bollard_spacing_m
	var bollards := Node3D.new()
	bollards.name = "Bollards"
	add_child(bollards)
	bollards.add_child(_multimesh(post, spots, Vector3(0, 0.55, 0)))
	bollards.add_child(_multimesh(cap, spots, Vector3(0, 1.25, 0)))
	for p in spots:
		var l := OmniLight3D.new()
		l.position = p + Vector3(0, 1.3, 0)
		l.light_color = bollard_light_color
		l.light_energy = 1.6
		l.omni_range = 7.0
		l.distance_fade_enabled = true
		l.distance_fade_begin = 140.0
		l.distance_fade_length = 40.0
		bollards.add_child(l)
		_bollard_lights.append(l)


func _multimesh(mesh: Mesh, spots: Array[Vector3], offset: Vector3) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = spots.size()
	for i in spots.size():
		mm.set_instance_transform(i, Transform3D(Basis(), spots[i] + offset))
	var inst := MultiMeshInstance3D.new()
	inst.multimesh = mm
	return inst


## Low banks of mist that drift over the ground. Only seen with volumetric fog on.
func _build_mist() -> void:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.08
	var tex := NoiseTexture3D.new()
	tex.width = 64
	tex.height = 16
	tex.depth = 64
	tex.seamless = true
	tex.noise = noise
	var mat := FogMaterial.new()
	mat.density = 0.12
	mat.albedo = Color("f0d4e0")
	mat.height_falloff = 0.6
	mat.edge_fade = 0.4
	mat.density_texture = tex
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var mist := Node3D.new()
	mist.name = "Mist"
	add_child(mist)
	for i in 14:
		var v := FogVolume.new()
		v.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
		v.size = Vector3(rng.randf_range(40.0, 90.0), 6.0, rng.randf_range(60.0, 140.0))
		var side := -1.0 if i % 2 == 0 else 1.0
		v.position = Vector3(side * rng.randf_range(25.0, 90.0), 0.5, rng.randf_range(60.0, 1500.0))
		v.material = mat
		mist.add_child(v)
