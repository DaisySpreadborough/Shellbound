class_name YardRobot
extends AnimatableBody3D
## A giant gantry robot that works one container bay: four legs on the bay's two rails,
## girders across the top 80 m up, and a trolley whose spreader carries a container. It
## rolls up and down its stretch of rail, pausing at each end, and crosses any road on
## the way: its legs and bogies are solid, so keep clear. Drawn with PropLibrary's
## RobotFrame, RobotTrolley and RobotSpreader; at each end of its run it lowers the
## spreader, as if setting a container down or picking one up.
## Its position comes from a shared clock, so a robot that streams out and back in is
## where it would have been.

## Seconds since the region started, advanced by RegionWorld.
static var clock := 0.0

const HEIGHT := 84.0
const LEG := 5.0
## Distance between the two legs on each rail.
const LEG_SPAN := 26.0
const PAUSE := 14.0
## The models' own gauge (RobotFrame is built for a 5x container bay).
const MODEL_GAUGE := 81.8
## Rope length when hoisted, and how far the spreader lowers at each end.
const DROP := 16.0
const LOWER := 22.0

## From ContainerYard.layout(): {along_x, u_from, u_to, v, gauge, profile, step, phase,
## speed, carrying, box}
var data: Dictionary
var _trolley: Node3D
var _beacons: Array[MeshInstance3D] = []
var _spreader: Node3D
var _ropes: Array[Node3D] = []


func _ready() -> void:
	sync_to_physics = false
	collision_layer = 1
	var gauge: float = data.gauge
	var half_g := gauge * 0.5
	var stretch := gauge / MODEL_GAUGE
	var frame := MeshInstance3D.new()
	frame.name = "Frame"
	frame.mesh = PropLibrary.mesh("RobotFrame")
	frame.scale = Vector3(1.0, 1.0, stretch)
	frame.extra_cull_margin = 40.0
	add_child(frame)
	# Legs and sill beams are solid (the rest is out of reach).
	for su: float in [-1.0, 1.0]:
		for sv: float in [-1.0, 1.0]:
			_solid(Vector3(LEG, HEIGHT, LEG), Vector3(su * LEG_SPAN * 0.5, HEIGHT * 0.5, sv * half_g))
	for sv: float in [-1.0, 1.0]:
		_solid(Vector3(LEG_SPAN + 12.0, 5.6, 5.0), Vector3(0.0, 2.8, sv * half_g))
	_trolley = Node3D.new()
	_trolley.name = "Trolley"
	_trolley.position = Vector3(0.0, HEIGHT + 7.5, 0.0)
	add_child(_trolley)
	var tm := MeshInstance3D.new()
	tm.mesh = PropLibrary.mesh("RobotTrolley")
	_trolley.add_child(tm)
	for su: float in [-1.0, 1.0]:
		for sv: float in [-1.0, 1.0]:
			var rope := MeshInstance3D.new()
			rope.mesh = PropLibrary.mesh("RobotRope")
			rope.position = Vector3(su * 10.7, 0.2, sv * 3.6)
			rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_trolley.add_child(rope)
			_ropes.append(rope)
	_spreader = Node3D.new()
	_spreader.name = "Spreader"
	_trolley.add_child(_spreader)
	var sm := MeshInstance3D.new()
	sm.mesh = PropLibrary.mesh("RobotSpreader")
	_spreader.add_child(sm)
	if data.carrying:
		var box: Vector3 = data.box
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = ContainerYard.part_mesh("container")
		mm.instance_count = 1
		mm.set_instance_transform(0, Transform3D(Basis.from_scale(box / ContainerYard.MODEL), Vector3(0.0, -3.6 - box.y * 0.5, 0.0)))
		var tints: Array = PropLibrary.CONTAINER_TINTS
		var c: Color = tints[int(data.phase) % tints.size()]
		mm.set_instance_custom_data(0, Color(c.r, c.g, c.b, fmod(data.phase, 1.0)))
		var carried := MultiMeshInstance3D.new()
		carried.name = "Carried"
		carried.multimesh = mm
		_spreader.add_child(carried)
	for su: float in [-1.0, 1.0]:
		for sv: float in [-1.0, 1.0]:
			_beacons.append(_part("beacon", Vector3(1.6, 1.0, 1.6), Vector3(su * LEG_SPAN * 0.5, HEIGHT + 7.9, sv * (half_g + 2.4)), false))
	if not data.along_x:
		# Yard u runs along chunk z: turn the robot so its local x follows it.
		rotation.y = -PI * 0.5
	_place()


func _solid(size: Vector3, at: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = at
	add_child(col)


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
		var drop := DROP + LOWER * _lowering()
		_spreader.position.y = -drop
		for r in _ropes:
			r.scale = Vector3(1.0, drop - 0.4, 1.0)


## 0..1: how far the spreader is lowered. It goes down and back up during each pause.
func _lowering() -> float:
	var length: float = data.u_to - data.u_from
	var travel := length / maxf(data.speed, 0.1) * 1.3
	var s := fposmod(clock + data.phase, (travel + PAUSE) * 2.0)
	var half := travel + PAUSE
	var t := fmod(s, half)
	if t >= PAUSE:
		return 0.0
	return sin(PI * t / PAUSE)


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
