class_name Shelter
extends Node3D
## An oxygen-safe garage the rover drives into. Its open door faces local +Z. Park inside
## (the bay) and the driver can step out: GameFlow opens the ShelterScreen to eat, repair,
## swap parts and read the map. Built in code; RoadNetwork places one at each shelter stop.

const ROAD := preload("res://data/surfaces/road.tres")
const WARM := Color("ffb46b")

@export var label := "Shelter"
## Parts on the workshop shelf. Parts taken off the rover are left here.
@export var stock_parts: Array[PartDef] = []
## Loaded into the rover on the first visit.
@export var pantry_rations := 0
@export var pantry_repair_kits := 0
## Fills the tank whenever the driver gets out here (generated regions: shelter pumps
## never run dry, so turning back is always possible).
@export var free_fuel := false

@export_group("Size")
@export var inner_size := Vector3(14.0, 6.0, 18.0)
@export var door_width_m := 9.0
@export var door_height_m := 4.5

var visited := false
var _bay: Area3D
var _rover_inside: Rover


func _ready() -> void:
	add_to_group(&"shelter")
	_build()


## Where a rover starts inside, facing out of the door.
func spawn_transform() -> Transform3D:
	return global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.6, -inner_size.z * 0.15))


## The rover inside the bay, or null.
func rover_inside() -> Rover:
	return _rover_inside


## True when a rover is in the bay and has stopped: the driver can get out.
func can_leave_rover() -> bool:
	return _rover_inside != null and _rover_inside.linear_velocity.length() < 1.0


## Load the pantry into the rover on the first visit. Returns a line for the shelter screen.
func unload_pantry(cargo: Cargo) -> String:
	if visited:
		return ""
	visited = true
	var got: PackedStringArray = []
	if pantry_rations > 0:
		cargo.add_rations(pantry_rations)
		got.append("%d ration%s" % [pantry_rations, "" if pantry_rations == 1 else "s"])
	if pantry_repair_kits > 0:
		cargo.add_repair_kits(pantry_repair_kits)
		got.append("%d repair kit%s" % [pantry_repair_kits, "" if pantry_repair_kits == 1 else "s"])
	pantry_rations = 0
	pantry_repair_kits = 0
	return "" if got.is_empty() else "Found in the pantry: %s." % ", ".join(got)


func _on_body_entered(body: Node3D) -> void:
	if body is Rover:
		_rover_inside = body


func _on_body_exited(body: Node3D) -> void:
	if body == _rover_inside:
		_rover_inside = null


func _build() -> void:
	var w := inner_size.x
	var h := inner_size.y
	var d := inner_size.z
	var t := 0.5  # wall thickness
	var wall := StandardMaterial3D.new()
	wall.albedo_color = Color("3a3046")
	wall.roughness = 0.8
	wall.metallic = 0.2
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color("26202c")
	floor_mat.roughness = 0.6
	# Floor, the same height as the road so the rover rolls straight in.
	var floor_body := _box(Vector3(w + 2.0 * t, 0.2, d + 2.0), Vector3(0.0, -0.06, 0.0), floor_mat)
	floor_body.set_meta(&"surface", ROAD)
	_box(Vector3(t, h, d), Vector3(-(w + t) / 2.0, h / 2.0, 0.0), wall)
	_box(Vector3(t, h, d), Vector3((w + t) / 2.0, h / 2.0, 0.0), wall)
	_box(Vector3(w + 2.0 * t, h, t), Vector3(0.0, h / 2.0, -(d + t) / 2.0), wall)
	_box(Vector3(w + 2.0 * t, t, d + t), Vector3(0.0, h + t / 2.0, 0.0), wall)
	# Front wall with the door in it.
	var side := (w - door_width_m) / 2.0
	_box(Vector3(side, h, t), Vector3(-(door_width_m + side) / 2.0, h / 2.0, d / 2.0), wall)
	_box(Vector3(side, h, t), Vector3((door_width_m + side) / 2.0, h / 2.0, d / 2.0), wall)
	_box(Vector3(door_width_m, h - door_height_m, t), Vector3(0.0, (h + door_height_m) / 2.0, d / 2.0), wall)

	# Lit sign over the door and a mast with a lamp, so it can be found in the haze.
	var glow := StandardMaterial3D.new()
	glow.albedo_color = WARM
	glow.emission_enabled = true
	glow.emission = WARM
	glow.emission_energy_multiplier = 4.0
	_mesh(BoxMesh.new(), Vector3(door_width_m, 0.3, 0.1), Vector3(0.0, door_height_m + 0.3, d / 2.0 + t / 2.0 + 0.06), glow)
	var mast_h := 24.0
	_mesh(CylinderMesh.new(), Vector3(0.25, mast_h, 0.25), Vector3(w / 2.0 + 1.5, mast_h / 2.0, d / 2.0), wall)
	_mesh(SphereMesh.new(), Vector3(1.2, 1.2, 1.2), Vector3(w / 2.0 + 1.5, mast_h + 0.6, d / 2.0), glow)
	var mast_light := OmniLight3D.new()
	mast_light.light_color = WARM
	mast_light.light_energy = 3.0
	mast_light.omni_range = 40.0
	mast_light.position = Vector3(w / 2.0 + 1.5, mast_h, d / 2.0)
	add_child(mast_light)
	var sign := Label3D.new()
	sign.text = label.to_upper()
	sign.font_size = 160
	sign.pixel_size = 0.01
	sign.modulate = WARM
	sign.outline_size = 0
	sign.position = Vector3(0.0, door_height_m + 1.1, d / 2.0 + t / 2.0 + 0.08)
	add_child(sign)
	for z in [-d * 0.25, d * 0.2]:
		var lamp := OmniLight3D.new()
		lamp.light_color = WARM
		lamp.light_energy = 2.0
		lamp.omni_range = 14.0
		lamp.position = Vector3(0.0, h - 0.8, z)
		add_child(lamp)

	# The bay: park in here to get out.
	_bay = Area3D.new()
	_bay.name = "Bay"
	_bay.monitorable = false
	var shape := BoxShape3D.new()
	shape.size = Vector3(w - 2.0, 4.0, d - 3.0)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0.0, 2.0, -1.0)
	_bay.add_child(col)
	add_child(_bay)
	_bay.body_entered.connect(_on_body_entered)
	_bay.body_exited.connect(_on_body_exited)


func _box(size: Vector3, pos: Vector3, mat: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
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
	add_child(body)
	return body


func _mesh(mesh: PrimitiveMesh, size: Vector3, pos: Vector3, mat: Material) -> void:
	if mesh is BoxMesh:
		mesh.size = size
	elif mesh is CylinderMesh:
		mesh.top_radius = size.x
		mesh.bottom_radius = size.x
		mesh.height = size.y
	elif mesh is SphereMesh:
		mesh.radius = size.x / 2.0
		mesh.height = size.y
	mesh.material = mat
	var view := MeshInstance3D.new()
	view.mesh = mesh
	view.position = pos
	add_child(view)
