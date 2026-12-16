class_name YardRobot
extends AnimatableBody3D
## A giant gantry robot that works one container bay: four legs on the bay's two rails,
## girders across the top 80 m up, and a trolley whose spreader carries a container. It
## rolls up and down its stretch of rail, pausing at each end, and crosses any road on
## the way: its legs and bogies are solid, so keep clear. Grey box.
## Its position comes from a shared clock, so a robot that streams out and back in is
## where it would have been.

## Seconds since the region started, advanced by RegionWorld.
static var clock := 0.0

const HEIGHT := 84.0
const LEG := 5.0
## Distance between the two legs on each rail.
const LEG_SPAN := 26.0
const PAUSE := 8.0

## From ContainerYard.layout(): {along_x, u_from, u_to, v, gauge, profile, step, phase,
## speed, carrying, box}
var data: Dictionary
var _trolley: Node3D
var _beacons: Array[MeshInstance3D] = []


func _ready() -> void:
	sync_to_physics = false
	collision_layer = 1
	var gauge: float = data.gauge
	var half_g := gauge * 0.5
	# Legs and bogies (solid), girders and trolley (out of reach, visual only).
	for su: float in [-1.0, 1.0]:
		for sv: float in [-1.0, 1.0]:
			_part("robot", Vector3(LEG, HEIGHT, LEG), Vector3(su * LEG_SPAN * 0.5, HEIGHT * 0.5, sv * half_g), true)
	for sv: float in [-1.0, 1.0]:
		_part("robot_dark", Vector3(LEG_SPAN + 12.0, 4.0, 5.0), Vector3(0.0, 2.2, sv * half_g), true)
		_part("robot", Vector3(LEG_SPAN + 6.0, 5.0, 4.0), Vector3(0.0, HEIGHT - 2.5, sv * half_g), false)
	for su: float in [-1.0, 1.0]:
		_part("robot", Vector3(5.0, 7.0, gauge + 6.0), Vector3(su * LEG_SPAN * 0.5, HEIGHT + 3.5, 0.0), false)
	# Crossed braces between each rail's legs, so the frame reads from afar.
	var rise := HEIGHT * 0.6
	for sv: float in [-1.0, 1.0]:
		for d: float in [-1.0, 1.0]:
			var brace := _part("robot_dark", Vector3(1.6, Vector2(LEG_SPAN, rise).length(), 1.6), Vector3(0.0, HEIGHT - rise * 0.5 - 6.0, sv * half_g), false)
			brace.rotation.z = d * atan2(LEG_SPAN, rise)
	_trolley = Node3D.new()
	_trolley.name = "Trolley"
	_trolley.position = Vector3(0.0, HEIGHT + 7.0, 0.0)
	add_child(_trolley)
	var box: Vector3 = data.box
	_part("robot_dark", Vector3(22.0, 7.0, 18.0), Vector3(0.0, 3.5, 0.0), false, _trolley)
	var drop := 16.0
	for su: float in [-1.0, 1.0]:
		for sv: float in [-1.0, 1.0]:
			_part("rail", Vector3(0.4, drop, 0.4), Vector3(su * box.x * 0.35, -drop * 0.5, sv * box.z * 0.3), false, _trolley)
	_part("robot_dark", Vector3(box.x + 2.0, 2.0, box.z + 1.0), Vector3(0.0, -drop - 1.0, 0.0), false, _trolley)
	if data.carrying:
		_part("container", box, Vector3(0.0, -drop - 2.0 - box.y * 0.5, 0.0), false, _trolley)
	for su: float in [-1.0, 1.0]:
		for sv: float in [-1.0, 1.0]:
			_beacons.append(_part("beacon", Vector3(2.0, 2.0, 2.0), Vector3(su * LEG_SPAN * 0.5, HEIGHT + 8.0, sv * (half_g + 2.0)), false))
	if not data.along_x:
		# Yard u runs along chunk z: turn the robot so its local x follows it.
		rotation.y = -PI * 0.5
	_place()


func _physics_process(_delta: float) -> void:
	_place()
	var on := fmod(clock + data.phase, 1.2) < 0.6
	for b in _beacons:
		b.visible = on


## Where along its rails the robot is now (yard u), and its trolley across the bay.
func current_u() -> float:
	var from: float = data.u_from
	var to: float = data.u_to
	var length := to - from
	var travel := length / maxf(data.speed, 0.1) * 1.3
	var period := (travel + PAUSE) * 2.0
	var s := fposmod(clock + data.phase, period)
	if s < PAUSE:
		return from
	if s < PAUSE + travel:
		return from + length * (0.5 - 0.5 * cos(PI * (s - PAUSE) / travel))
	if s < PAUSE * 2.0 + travel:
		return to
	return to - length * (0.5 - 0.5 * cos(PI * (s - PAUSE * 2.0 - travel) / travel))


func _place() -> void:
	var u := current_u()
	var profile: PackedFloat32Array = data.profile
	var f := clampf((u - data.u_from) / data.step, 0.0, profile.size() - 1.001)
	var i := floori(f)
	var h := lerpf(profile[i], profile[mini(i + 1, profile.size() - 1)], f - i)
	var p := Vector3(u, h, data.v) if data.along_x else Vector3(data.v, h, u)
	if position.distance_squared_to(p) > 1e-6:
		position = p
	if _trolley:
		var g: float = data.gauge
		_trolley.position.z = sin((clock + data.phase) * 0.07) * g * 0.3


func _part(look: String, size: Vector3, at: Vector3, solid: bool, parent: Node3D = self) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = PropMaterials.unit_box(look)
	m.scale = size
	m.position = at
	parent.add_child(m)
	if solid:
		var shape := BoxShape3D.new()
		shape.size = size
		var col := CollisionShape3D.new()
		col.shape = shape
		col.position = at
		add_child(col)
	return m
