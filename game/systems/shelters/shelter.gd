class_name Shelter
extends Node3D
## An oxygen-safe garage the rover drives into. Its door faces local +Z: a sectional
## garage door that rolls up onto the ceiling as the rover comes near and closes behind it
## when it has gone (door_started / door_stopped tell the sound). Park inside
## (the bay) and the driver can step out: GameFlow opens the ShelterScreen to eat, repair,
## swap parts and read the map. Built in code; RoadNetwork places one at each shelter stop.

signal door_started(opening: bool)
signal door_stopped

const ROAD := preload("res://data/surfaces/road.tres")
const WARM := Color("ffb46b")
## Door panel height, seconds for a full open or close, and how near the rover must be.
const PANEL_H := 0.6
const DOOR_SECONDS := 3.5
const DOOR_REACH := 60.0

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
var _rover: Rover
var _look_clock := 0.0
var _door: Node3D
var _door_z := 0.0
var _door_body: StaticBody3D
var _panels: Array[MeshInstance3D] = []
var _beacon: Node3D
var _beacon_light: SpotLight3D
var _open := 0.0
var _target := 0.0
var _moving := false
var _first := true
## Open and close by itself for a rover; off once set_door() is called.
var auto_door := true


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
	# The look is PropLibrary's Shelter model (built for the default size); the walls
	# below are its collision, unseen. Unbent: RegionWorld sinks the whole shelter.
	var model := MeshInstance3D.new()
	model.name = "Model"
	model.mesh = PropLibrary.mesh("Shelter", {bend = false})
	model.scale = Vector3(w / 14.0, h / 6.0, d / 18.0)
	add_child(model)
	# Floor, the same height as the road so the rover rolls straight in.
	var floor_body := _box(Vector3(w + 2.0 * t, 0.2, d + 2.0), Vector3(0.0, -0.06, 0.0),
		PropLibrary.box("w_concrete", {bend = false, seam_across = 3.0, streak_amount = 0.0, dirt_height = 0.0}))
	floor_body.set_meta(&"surface", ROAD)
	_box(Vector3(t, h, d), Vector3(-(w + t) / 2.0, h / 2.0, 0.0), null)
	_box(Vector3(t, h, d), Vector3((w + t) / 2.0, h / 2.0, 0.0), null)
	_box(Vector3(w + 2.0 * t, h, t), Vector3(0.0, h / 2.0, -(d + t) / 2.0), null)
	_box(Vector3(w + 2.0 * t, t, d + t), Vector3(0.0, h + t / 2.0, 0.0), null)
	# Front wall with the door in it.
	var side := (w - door_width_m) / 2.0
	_box(Vector3(side, h, t), Vector3(-(door_width_m + side) / 2.0, h / 2.0, d / 2.0), null)
	_box(Vector3(side, h, t), Vector3((door_width_m + side) / 2.0, h / 2.0, d / 2.0), null)
	_box(Vector3(door_width_m, h - door_height_m, t), Vector3(0.0, (h + door_height_m) / 2.0, d / 2.0), null)
	_build_door(d)

	# Lit strip and sign on the door's header, and the mast lamp, so it can be found in
	# the haze.
	var glow := StandardMaterial3D.new()
	glow.albedo_color = WARM
	glow.emission_enabled = true
	glow.emission = WARM
	glow.emission_energy_multiplier = 4.0
	_mesh(BoxMesh.new(), Vector3(door_width_m + 1.4, 0.12, 0.06), Vector3(0.0, door_height_m + 0.12, d / 2.0 + 1.03), glow)
	var mast_h := 24.0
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
	sign.position = Vector3(0.0, door_height_m + 1.3, d / 2.0 + 0.58)
	add_child(sign)
	for z in [-d * 0.25, d * 0.2]:
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(0.92, 0.95, 1.0)
		lamp.light_energy = 1.6
		lamp.omni_range = 14.0
		lamp.position = Vector3(0.0, h - 1.0, z)
		add_child(lamp)
	var warm := OmniLight3D.new()
	warm.light_color = WARM
	warm.light_energy = 0.8
	warm.omni_range = 9.0
	warm.position = Vector3(w / 2.0 - 1.0, 2.0, -d * 0.25)
	add_child(warm)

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


# The garage door ---------------------------------------------------------------------

## A sectional door: panels run up tracks inside the jambs, round a curve and back along
## the ceiling. Built from PropLibrary's DoorPanel models.
func _build_door(d: float) -> void:
	_door_z = d / 2.0 - 0.15
	_door = Node3D.new()
	_door.name = "Door"
	add_child(_door)
	var count := ceili((door_height_m + 0.3) / PANEL_H)
	for k in count:
		var panel := MeshInstance3D.new()
		panel.mesh = PropLibrary.mesh("DoorPanelGlazed" if k == count - 3 else "DoorPanel", {bend = false})
		panel.scale = Vector3(door_width_m / 9.0, 1.0, 1.0)
		_door.add_child(panel)
		_panels.append(panel)
	# Solid while (nearly) shut.
	_door_body = StaticBody3D.new()
	_door_body.name = "DoorBody"
	var shape := BoxShape3D.new()
	shape.size = Vector3(door_width_m, door_height_m, 0.3)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0.0, door_height_m * 0.5, _door_z)
	_door_body.add_child(col)
	add_child(_door_body)
	# A warning lamp on the header inside, spinning while the door moves.
	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.albedo_color = WARM
	lamp_mat.emission_enabled = true
	lamp_mat.emission = WARM
	lamp_mat.emission_energy_multiplier = 6.0
	_beacon = Node3D.new()
	_beacon.position = Vector3(-door_width_m / 2.0 + 0.6, door_height_m + 0.75, _door_z - 0.5)
	add_child(_beacon)
	var cap := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.16
	cm.bottom_radius = 0.2
	cm.height = 0.3
	cm.material = lamp_mat
	cap.mesh = cm
	_beacon.add_child(cap)
	_beacon_light = SpotLight3D.new()
	_beacon_light.light_color = WARM
	_beacon_light.light_energy = 0.0
	_beacon_light.spot_range = 16.0
	_beacon_light.spot_angle = 30.0
	_beacon_light.rotation = Vector3(-0.35, 0.0, 0.0)
	_beacon.add_child(_beacon_light)
	_place_door()


## How open the door is: 0 shut, 1 fully up.
func door_open_amount() -> float:
	return _open


## Set the door at once (no animation), e.g. for a rover that starts inside.
func set_door(amount: float) -> void:
	_open = clampf(amount, 0.0, 1.0)
	_target = _open
	_first = false
	_place_door()


## Where the shelter tablet hangs: on the left inside wall, 1.7 m up, 4 m in from the
## middle toward the back. +Z of the frame points into the room, +Y up.
func tablet_mount() -> Transform3D:
	var x := -inner_size.x / 2.0 + 0.12
	return Transform3D(Basis(Vector3(0, 0, -1), Vector3.UP, Vector3(1, 0, 0)), Vector3(x, 1.7, -4.0))


func _physics_process(delta: float) -> void:
	if _door == null:
		return
	if auto_door:
		_target = 1.0 if _rover_near() else 0.0
	if _first:
		set_door(_target)
		return
	if is_equal_approx(_open, _target):
		if _moving:
			_moving = false
			door_stopped.emit()
			_beacon_light.light_energy = 0.0
		return
	if not _moving:
		_moving = true
		door_started.emit(_target > _open)
	_open = move_toward(_open, _target, delta / DOOR_SECONDS)
	_beacon.rotate_y(delta * 6.0)
	_beacon_light.light_energy = 2.5
	_place_door()


## Opens for a rover in the bay, or one within DOOR_REACH of the door on the outside.
func _rover_near() -> bool:
	if _rover_inside != null:
		return true
	_look_clock -= get_physics_process_delta_time()
	if _rover == null or not is_instance_valid(_rover):
		if _look_clock > 0.0:
			return false
		_look_clock = 1.0
		var found := get_tree().root.find_children("*", "Rover", true, false)
		_rover = found[0] as Rover if not found.is_empty() else null
		if _rover == null:
			return false
	var local := to_local(_rover.global_position)
	return local.z > -inner_size.z * 0.5 and local.distance_to(Vector3(0.0, 0.0, _door_z)) < DOOR_REACH


func _place_door() -> void:
	var travel := door_height_m + 1.2
	for k in _panels.size():
		var s := (k + 0.5) * PANEL_H + _open * travel
		var at := _door_path(s)
		var a: float = at.w
		var panel: MeshInstance3D = _panels[k]
		panel.transform = Transform3D(Basis(Vector3.RIGHT, -a) * Basis.from_scale(panel.scale), Vector3(0.0, at.y, at.z))
	# Solid only while shut.
	(_door_body.get_child(0) as CollisionShape3D).disabled = _open > 0.05


## A point along the door's track, s metres from the floor: (unused, y, z, angle from
## upright toward the ceiling).
func _door_path(s: float) -> Vector4:
	var up := door_height_m + 0.1
	var r := 0.55
	if s <= up:
		return Vector4(0.0, s, _door_z, 0.0)
	var arc := r * PI * 0.5
	if s <= up + arc:
		var a := (s - up) / r
		return Vector4(0.0, up + sin(a) * r, _door_z - (1.0 - cos(a)) * r, a)
	return Vector4(0.0, up + r, _door_z - r - (s - up - arc), PI * 0.5)


## A solid box; drawn only when given a mesh (a unit box, stretched to `size`).
func _box(size: Vector3, pos: Vector3, mesh: Mesh) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	if mesh:
		var view := MeshInstance3D.new()
		view.mesh = mesh
		view.scale = size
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
