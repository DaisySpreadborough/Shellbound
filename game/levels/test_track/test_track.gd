extends Node3D
## Flat test track for tuning handling and fuel (Phase 1).
## Builds its markers in code so layout tweaks stay a one-line change.

## Distance posts every this many metres along the straight.
@export var post_spacing_m := 100.0
@export var straight_length_m := 1500.0
## Radius of the cone ring used for steady-state cornering.
@export var ring_radius_m := 150.0
@export var ring_cone_count := 48

var _post_mat := StandardMaterial3D.new()
var _cone_mat := StandardMaterial3D.new()
var _bump_mat := StandardMaterial3D.new()


func _ready() -> void:
	_post_mat.albedo_color = Color("b98cff")
	_post_mat.emission_enabled = true
	_post_mat.emission = Color("b98cff") * 0.4
	_cone_mat.albedo_color = Color("f4a259")
	_bump_mat.albedo_color = Color("5a4a63")
	var markers := Node3D.new()
	markers.name = "Markers"
	add_child(markers)
	_build_straight(markers)
	_build_ring(markers)
	_build_rough_patch(markers)
	_build_ramp(markers)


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
		parent.add_child(_static_box(size, pos, rng.randf_range(0.0, PI), _bump_mat))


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
