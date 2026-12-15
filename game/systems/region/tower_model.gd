class_name TowerModel
extends RefCounted
## The base of a tower that holds up the roof: a domed foundation, the start of its trunk
## with lit seams and window rings, and a crown of thinner spires. Visual only. The sky
## shader carries the trunk on up to the roof. Used by the test track's scenery and by
## each tower in a generated region.

const METAL := Color("3a3046")
const LIGHT := Color("bfe8ff")


## The foundation's radius for a trunk of radius r (the dome's footprint).
static func dome_radius(r: float) -> float:
	return r * 3.2


## A new "Tower" node, its base at the origin. `crown_seed` varies the spires.
static func build(r: float, h: float, crown_seed := 3) -> Node3D:
	var tower := Node3D.new()
	tower.name = "Tower"
	var metal := StandardMaterial3D.new()
	metal.albedo_color = METAL
	metal.metallic = 0.6
	metal.roughness = 0.45
	var lights := StandardMaterial3D.new()
	lights.albedo_color = LIGHT
	lights.emission_enabled = true
	lights.emission = LIGHT
	lights.emission_energy_multiplier = 3.0

	# Domed foundation and its ring platform.
	var dome := SphereMesh.new()
	dome.radius = dome_radius(r)
	dome.height = r * 1.6
	_part(tower, dome, Vector3.ZERO, metal)
	var ring := CylinderMesh.new()
	ring.top_radius = r * 2.6
	ring.bottom_radius = r * 2.7
	ring.height = 20.0
	_part(tower, ring, Vector3(0, r * 0.55, 0), metal)
	var ring_lights := CylinderMesh.new()
	ring_lights.top_radius = r * 2.71
	ring_lights.bottom_radius = r * 2.71
	ring_lights.height = 3.0
	_part(tower, ring_lights, Vector3(0, r * 0.55, 0), lights)

	# The trunk, open at the top where the sky takes over.
	var trunk := CylinderMesh.new()
	trunk.top_radius = r
	trunk.bottom_radius = r * 1.25
	trunk.height = h
	trunk.radial_segments = 24
	trunk.cap_top = false
	_part(tower, trunk, Vector3(0, h / 2.0, 0), metal)
	# Lit seams up the trunk and rings of windows.
	var seam := BoxMesh.new()
	seam.size = Vector3(4.0, h, 4.0)
	for i in 12:
		var a := TAU * i / 12.0
		_part(tower, seam, Vector3(sin(a) * r * 1.12, h / 2.0, cos(a) * r * 1.12), lights)
	var y := 180.0
	while y < h:
		var band := CylinderMesh.new()
		var br := lerpf(r * 1.25, r, y / h) + 1.5
		band.top_radius = br
		band.bottom_radius = br
		band.height = 3.0
		band.cap_top = false
		band.cap_bottom = false
		_part(tower, band, Vector3(0, y, 0), lights)
		y *= 1.45

	# A crown of thinner spires around the foundation.
	var rng := RandomNumberGenerator.new()
	rng.seed = crown_seed
	for i in 11:
		var a := TAU * i / 11.0 + rng.randf_range(-0.2, 0.2)
		var d := rng.randf_range(1.8, 3.0) * r
		var sh := rng.randf_range(0.25, 0.6) * h
		var s := CylinderMesh.new()
		s.bottom_radius = rng.randf_range(14.0, 26.0)
		s.top_radius = 1.0
		s.height = sh
		s.radial_segments = 6
		_part(tower, s, Vector3(sin(a) * d, r * 0.4 + sh / 2.0, cos(a) * d), metal)
	return tower


static func _part(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material) -> void:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position = pos
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
