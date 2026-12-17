extends Node3D
## Flat test track for tuning handling and fuel (Phase 1).
## Builds its markers in code so layout tweaks stay a one-line change.
## A road runs up the straight to the beacon, with an ice sheet partway along it and a
## frozen lake beside the sheet.

## Distance posts every this many metres along the straight.
@export var post_spacing_m := 100.0
@export var straight_length_m := 1500.0
## Radius of the cone ring used for steady-state cornering.
@export var ring_radius_m := 150.0
@export var ring_cone_count := 48

## Where the ice sheet on the road starts and how long it is.
@export var ice_start_m := 700.0
@export var ice_length_m := 90.0
@export var road_width_m := 7.0
## A wide frozen lake west of the road beside the ice sheet, for spins and slides.
@export var lake_size_m := Vector2(100.0, 220.0)
@export var lake_center := Vector3(-58.0, 0.0, 740.0)
## The road runs from just behind the spawn to here.
@export var road_end_m := 1600.0

const ROAD := preload("res://data/surfaces/road.tres")
const ICE := preload("res://data/surfaces/ice.tres")
const ROUGH := preload("res://data/surfaces/rough.tres")

var _post_mat := StandardMaterial3D.new()
var _cone_mat := StandardMaterial3D.new()
var _bump_mat := StandardMaterial3D.new()


func _ready() -> void:
	VisualQuality.changed.connect(_on_quality_changed)
	_apply_quality()
	# The test track is for tuning handling: no wear or damage, and an empty cargo hold,
	# so the rover drives exactly as tuned. The route level has the full survival loop.
	var rover := get_node_or_null(^"Rover") as Rover
	if rover:
		var condition := rover.get_node_or_null(^"RoverCondition") as RoverCondition
		if condition:
			condition.enabled = false
		var cargo := rover.get_node_or_null(^"Cargo") as Cargo
		if cargo:
			cargo.clear()
	_post_mat.albedo_color = Color("b98cff")
	_post_mat.emission_enabled = true
	_post_mat.emission = Color("b98cff") * 0.4
	_cone_mat.albedo_color = Color("f4a259")
	_bump_mat.albedo_color = Color("5a4a63")
	var markers := Node3D.new()
	markers.name = "Markers"
	add_child(markers)
	_build_road(markers)
	_build_frozen_lake(markers)
	_build_straight(markers)
	_build_ring(markers)
	_build_rough_patch(markers)
	_build_ramp(markers)


## Tarmac up the straight, split by a sheet of ice. Each piece is tagged with its surface.
func _build_road(parent: Node3D) -> void:
	var road_mat := ShaderMaterial.new()
	road_mat.shader = preload("res://art/environment/road_wet.gdshader")
	var ice_mat := StandardMaterial3D.new()
	ice_mat.albedo_color = Color("cfe9f5")
	ice_mat.roughness = 0.08
	ice_mat.metallic_specular = 1.0
	var line_mat := StandardMaterial3D.new()
	line_mat.albedo_color = Color("f4a259")
	line_mat.roughness = 0.4
	line_mat.emission_enabled = true
	line_mat.emission = Color("f4a259")
	line_mat.emission_energy_multiplier = 0.25
	var start := -30.0
	var ice_end := ice_start_m + ice_length_m
	parent.add_child(_surface_strip(start, ice_start_m, 0.04, road_mat, ROAD))
	parent.add_child(_surface_strip(ice_start_m, ice_end, 0.05, ice_mat, ICE))
	parent.add_child(_surface_strip(ice_end, road_end_m, 0.04, road_mat, ROAD))
	# Centre dashes, visual only.
	var dash := BoxMesh.new()
	dash.size = Vector3(0.15, 0.01, 3.0)
	dash.material = line_mat
	var z := start + 5.0
	while z < road_end_m:
		if z < ice_start_m - 2.0 or z > ice_end + 2.0:
			var m := MeshInstance3D.new()
			m.mesh = dash
			m.position = Vector3(0.0, 0.045, z)
			parent.add_child(m)
		z += 10.0


## Open ice to practise on: wheelspin, locked-wheel slides and spins.
func _build_frozen_lake(parent: Node3D) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("bcdcea")
	mat.roughness = 0.12
	mat.metallic_specular = 1.0
	var size := Vector3(lake_size_m.x, 0.2, lake_size_m.y)
	var lake := _static_box(size, lake_center + Vector3(0.0, 0.05 - 0.1, 0.0), 0.0, mat)
	lake.name = "FrozenLake"
	lake.set_meta(&"surface", ICE)
	parent.add_child(lake)
	# Cones down the middle of the lake to slalom and spin around.
	var cone := CylinderMesh.new()
	cone.top_radius = 0.05
	cone.bottom_radius = 0.35
	cone.height = 0.8
	cone.material = _cone_mat
	for i in 6:
		var m := MeshInstance3D.new()
		m.mesh = cone
		m.position = lake_center + Vector3(0.0, 0.45, -75.0 + i * 30.0)
		parent.add_child(m)


## A thin slab along the straight from z0 to z1 whose top sits at top_y, tagged with a surface.
func _surface_strip(z0: float, z1: float, top_y: float, mat: Material, surface: SurfaceType) -> StaticBody3D:
	var size := Vector3(road_width_m, 0.2, z1 - z0)
	var body := _static_box(size, Vector3(0.0, top_y - 0.1, (z0 + z1) / 2.0), 0.0, mat)
	body.name = surface.display_name
	body.set_meta(&"surface", surface)
	return body


## Posts on both sides of a straight running +Z from the spawn, for top speed and range checks.
func _build_straight(parent: Node3D) -> void:
	var post := BoxMesh.new()
	post.size = Vector3(0.3, 2.5, 0.3)
	post.material = _post_mat
	var d := post_spacing_m
	while d <= straight_length_m:
		for side in [-8.0, 8.0]:
			var m := MeshInstance3D.new()
			m.mesh = post
			m.position = Vector3(side, 1.25, d)
			parent.add_child(m)
		d += post_spacing_m


## A ring of cones off to the side, for holding a steady corner.
func _build_ring(parent: Node3D) -> void:
	var cone := CylinderMesh.new()
	cone.top_radius = 0.05
	cone.bottom_radius = 0.35
	cone.height = 0.8
	cone.material = _cone_mat
	var center := Vector3(-ring_radius_m - 40.0, 0.0, 200.0)
	for i in ring_cone_count:
		var a := TAU * i / ring_cone_count
		var m := MeshInstance3D.new()
		m.mesh = cone
		m.position = center + Vector3(cos(a), 0.0, sin(a)) * ring_radius_m + Vector3.UP * 0.4
		parent.add_child(m)


## A field of low solid bumps, to feel the suspension and later tire wear.
func _build_rough_patch(parent: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var origin := Vector3(60.0, 0.0, 150.0)
	for i in 140:
		var size := Vector3(rng.randf_range(0.6, 2.0), rng.randf_range(0.08, 0.25), rng.randf_range(0.6, 2.0))
		var pos := origin + Vector3(rng.randf_range(-25.0, 25.0), size.y / 2.0, rng.randf_range(-40.0, 40.0))
		var bump := _static_box(size, pos, rng.randf_range(0.0, PI), _bump_mat)
		bump.set_meta(&"surface", ROUGH)
		parent.add_child(bump)


## A shallow ramp, for checking landings and weight.
func _build_ramp(parent: Node3D) -> void:
	var body := _static_box(Vector3(8.0, 0.5, 20.0), Vector3(60.0, 1.2, 320.0), 0.0, _bump_mat)
	body.rotation.x = deg_to_rad(-8.0)
	parent.add_child(body)


func _static_box(size: Vector3, pos: Vector3, yaw: float, mat: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation.y = yaw
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	var view := MeshInstance3D.new()
	view.mesh = mesh
	body.add_child(view)
	return body


## Switch graphics quality by name ("low", "medium", "high"), as F3 does.
func apply_quality(preset_name: String) -> void:
	VisualQuality.set_quality(preset_name)


func _apply_quality() -> void:
	VisualQuality.apply($WorldEnvironment.environment, $RoofLight, get_viewport())


func _on_quality_changed(preset: QualityPreset) -> void:
	_apply_quality()
	$Hud.show_prompt("DISPLAY\nGraphics quality: %s. F3 to change." % preset.display_name, 2.0)
