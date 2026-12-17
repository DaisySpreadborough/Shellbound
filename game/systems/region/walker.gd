class_name Walker
extends AnimatableBody3D
## A bipedal work robot milling about a roadside work site (SiteDressing): it walks
## between the site's equipment, stops to work at a piece (arms busy, bent over it), rests
## in a charging stall, idles and looks about. Now and then, when the rover is near, it
## stops and turns its head (and if it must, its body) to watch it, its red eyes burning
## brighter. Very close, it keeps watching for as long as the rover stays.
## Its parts are PropLibrary's Walker<Kind><Part> models, each on the joint it turns
## about; the legs and arms are posed in code (no skeleton). It is solid, and it won't
## step into the rover. It only animates within ACTIVE_M of the rover.

## The rover (or whatever the robots watch). Set by RegionWorld.
static var target: Node3D
## Robots look round at the target now and then when it is this close (RegionTuning's
## walker_look_m). Within CLOSE_M they keep watching it.
static var look_m := 90.0
const CLOSE_M := 14.0

## Joint layout of the models (art/blender/site_props.py; keep in step).
const RIGS := {
	"Box": {hip_x = 0.62, thigh = 1.10, shin = 1.15, ankle = 0.32, waist = 0.30,
		shoulder = Vector2(1.38, 1.30), neck = 1.62, upper_arm = 0.95, forearm = 0.85,
		eye = Vector3(0.0, 0.48, 0.5), width = 2.2, depth = 1.4},
	"Round": {hip_x = 0.50, thigh = 1.00, shin = 1.05, ankle = 0.27, waist = 0.28,
		shoulder = Vector2(1.30, 1.25), neck = 1.86, upper_arm = 0.90, forearm = 0.80,
		eye = Vector3(0.0, 0.4, 0.52), width = 2.0, depth = 1.5},
}
## Paint colours: worn safety yellow, orange, off-white, slate, teal.
const PAINTS := [Color(0.78, 0.55, 0.14), Color(0.74, 0.33, 0.12), Color(0.7, 0.69, 0.64),
	Color(0.3, 0.34, 0.4), Color(0.2, 0.38, 0.38)]
const EYE_COLOR := Color(1.0, 0.08, 0.03)
## Distance to the rover within which the robot animates at all.
const ACTIVE_M := 420.0
## Drawn out to here; the eyes a little farther (they glow through the haze).
const DRAW_M := 650.0
const EYES_M := 900.0
## Walking speed (m/s at full size) and stride (metres per step at full size).
const SPEED := 1.25
const STRIDE := 1.0
const TURN_RATE := 1.3
## Head turn limits (radians) on the torso, the torso's on the hips.
const HEAD_YAW := 1.05
const HEAD_PITCH := 0.55
const TORSO_YAW := 0.45

enum State { IDLE, WALK, WORK, REST, LOOK }

static var _eye_mats := {}

## From SiteDressing: {kind, pos (chunk-local), yaw, spots [{p, face, rest}], obstacles
## (x, z, radius), heights, cell, n, size, paint, seed}.
var data: Dictionary
var looking := false

var _rig: Dictionary
var _rng := RandomNumberGenerator.new()
var _state := State.IDLE
var _resume := State.IDLE
var _timer := 0.0
var _pos := Vector2.ZERO
var _yaw := 0.0
var _path: Array[Vector2] = []
var _spot: Dictionary = {}
var _phase := 0.0
var _gait := 0.0  # 0 standing .. 1 walking
var _work := 0.0  # 0 .. 1 bent over a job
var _rest := 0.0
var _t := 0.0
var _glance := 0.0
var _look := 0.0  # 0 .. 1 how far it has turned to watch
var _look_timer := 0.0
var _head_yaw := 0.0
var _head_pitch := 0.0
var _torso_yaw := 0.0
var _idle_yaw := 0.0

var _hips: Node3D
var _torso: Node3D
var _head: Node3D
var _eyes: MeshInstance3D
var _glow: OmniLight3D
var _legs: Array = []  # [thigh, shin, foot] per side, left first
var _arms: Array = []  # [upper, forearm] per side


func _ready() -> void:
	sync_to_physics = false
	collision_layer = 1
	_rig = RIGS[data.kind]
	_rng.seed = data.seed
	_pos = data.pos
	_yaw = data.yaw
	var s: float = data.size
	scale = Vector3.ONE * s
	var paint: Color = PAINTS[posmod(int(data.paint), PAINTS.size())]
	var look := {"w_bot": {tint = paint}}
	var kind: String = data.kind
	var pre := "Walker" + kind
	_hips = _node(self, "Hips", pre + "Hips", look)
	_torso = _node(_hips, "Torso", pre + "Torso", look)
	_torso.position = Vector3(0.0, _rig.waist, 0.0)
	_head = _node(_torso, "Head", pre + "Head", look)
	_head.position = Vector3(0.0, _rig.neck, 0.0)
	_eyes = MeshInstance3D.new()
	_eyes.name = "Eyes"
	_eyes.mesh = PropLibrary.mesh(pre + "Eyes")
	_eyes.material_override = eye_material(false)
	_eyes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_eyes.visibility_range_end = EYES_M
	_head.add_child(_eyes)
	_glow = OmniLight3D.new()
	_glow.light_color = EYE_COLOR
	_glow.omni_range = 2.2
	_glow.light_energy = 0.5
	_glow.shadow_enabled = false
	_glow.distance_fade_enabled = true
	_glow.distance_fade_begin = 90.0
	_glow.distance_fade_length = 30.0
	_glow.position = (_rig.eye as Vector3) + Vector3(0.0, 0.0, 0.35)
	_head.add_child(_glow)
	for side: float in [-1.0, 1.0]:
		var thigh := _node(_hips, "Thigh", pre + "Thigh", look)
		thigh.position = Vector3(side * _rig.hip_x, 0.0, 0.0)
		var shin := _node(thigh, "Shin", pre + "Shin", look)
		shin.position = Vector3(0.0, -_rig.thigh, 0.0)
		var foot := _node(shin, "Foot", pre + "Foot", look)
		foot.position = Vector3(0.0, -_rig.shin, 0.0)
		_legs.append([thigh, shin, foot])
		var upper := _node(_torso, "UpperArm", pre + "UpperArm", look)
		upper.position = Vector3(side * (_rig.shoulder as Vector2).x, (_rig.shoulder as Vector2).y, 0.0)
		var fore := _node(upper, "Forearm", pre + "Forearm", look)
		fore.position = Vector3(0.0, -_rig.upper_arm, 0.0)
		_arms.append([upper, fore])
	# Solid: one box round the legs and body.
	var tall := _standing_height()
	var shape := BoxShape3D.new()
	shape.size = Vector3(_rig.width, tall, _rig.depth)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0.0, tall * 0.5, 0.0)
	add_child(col)
	_glance = _rng.randf_range(1.0, 8.0)
	_idle_yaw = _rng.randf_range(-0.6, 0.6)
	_t = _rng.randf() * 100.0
	_begin(State.IDLE)
	_pose(0.0)
	_place()


func _node(parent: Node3D, n: String, model: String, look: Dictionary) -> Node3D:
	var m := MeshInstance3D.new()
	m.name = n
	m.mesh = PropLibrary.mesh(model, {}, look)
	m.visibility_range_end = DRAW_M
	parent.add_child(m)
	return m


## The eyes' material: glowing red, brighter while watching.
static func eye_material(bright: bool) -> StandardMaterial3D:
	if _eye_mats.has(bright):
		return _eye_mats[bright]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.3, 0.0, 0.0)
	m.emission_enabled = true
	m.emission = EYE_COLOR
	m.emission_energy_multiplier = 14.0 if bright else 5.0
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.25, 0.15) if bright else Color(0.85, 0.08, 0.04)
	_eye_mats[bright] = m
	return m


## Height of the body standing straight, at full size.
func _standing_height() -> float:
	return _rig.ankle + _rig.thigh + _rig.shin + _rig.waist + _rig.neck + 0.9


func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	var d := global_position.distance_to(target.global_position)
	if d > ACTIVE_M:
		return
	delta = minf(delta, 0.1)
	_t += delta
	_think(delta, d)
	_move(delta)
	_pose(delta)
	_place()


func _begin(s: State) -> void:
	_state = s
	match s:
		State.IDLE:
			_timer = _rng.randf_range(2.0, 6.0)
			_idle_yaw = _rng.randf_range(-0.7, 0.7)
		State.WORK:
			_timer = _rng.randf_range(5.0, 14.0)
		State.REST:
			_timer = _rng.randf_range(10.0, 25.0)
		State.LOOK:
			pass
		State.WALK:
			_choose_spot()


func _think(delta: float, d: float) -> void:
	_timer -= delta
	# Glances at the rover.
	_glance -= delta
	if _state != State.LOOK:
		var close := d < CLOSE_M
		if close or (_glance <= 0.0 and d < look_m):
			_glance = _rng.randf_range(4.0, 12.0)
			var chance := 1.0 if close else lerpf(0.7, 0.25, d / look_m)
			if _rng.randf() < chance:
				_look_timer = _rng.randf_range(2.5, 4.0) + (4.0 if d < 35.0 else 0.0)
				_resume = _state
				_state = State.LOOK
		elif _glance <= 0.0:
			_glance = _rng.randf_range(4.0, 12.0)
	match _state:
		State.LOOK:
			_look_timer -= delta
			if _look_timer <= 0.0 and d >= CLOSE_M:
				_state = _resume
				if _state == State.WALK and _path.is_empty():
					_begin(State.IDLE)
		State.IDLE, State.WORK, State.REST:
			if _timer <= 0.0:
				_begin(State.WALK)
		State.WALK:
			if _path.is_empty():
				_begin(State.REST if _spot.get("rest", false) else (State.WORK if _rng.randf() < 0.75 else State.IDLE))


func _choose_spot() -> void:
	var spots: Array = data.spots
	if spots.is_empty():
		_path.clear()
		return
	var pick: Dictionary = spots[_rng.randi() % spots.size()]
	for attempt in 4:
		if (pick.p as Vector2).distance_to(_pos) > 2.0:
			break
		pick = spots[_rng.randi() % spots.size()]
	_spot = pick
	_path.clear()
	var goal: Vector2 = pick.p
	# Round anything in the way: step out to its side first.
	var obstacles: PackedVector3Array = data.obstacles
	for o in obstacles:
		var c := Vector2(o.x, o.y)
		var r := o.z + 1.8
		var ab := goal - _pos
		var tt := clampf((c - _pos).dot(ab) / maxf(ab.length_squared(), 1e-4), 0.0, 1.0)
		var near := _pos + ab * tt
		if near.distance_to(c) < r and c.distance_to(goal) > r and c.distance_to(_pos) > r:
			var away := (near - c).normalized()
			if away == Vector2.ZERO:
				away = Vector2(-ab.y, ab.x).normalized()
			_path.append(c + away * (r + 0.6))
			break
	_path.append(goal)


func _move(delta: float) -> void:
	var s: float = data.size
	var want_gait := 0.0
	var turn_to := _yaw
	if _state == State.WALK and not _path.is_empty():
		var to := _path[0] - _pos
		if to.length() < 0.4:
			_path.remove_at(0)
			if _path.is_empty():
				_yaw = _approach_angle(_yaw, _spot.get("face", _yaw), TURN_RATE * delta)
				return
			to = _path[0] - _pos
		turn_to = atan2(to.x, to.y)
		var off := absf(angle_difference(_yaw, turn_to))
		# Keep clear of the rover: stop if the next steps would walk into it.
		var blocked := false
		if target:
			var tl := _to_local2(target.global_position)
			var ahead := Vector2(sin(_yaw), cos(_yaw))
			blocked = tl.distance_to(_pos + ahead * 2.0 * s) < 4.0 + 1.5 * s
		if off < 0.5 and not blocked:
			want_gait = 1.0
			var step := SPEED * s * delta * _gait
			_pos += Vector2(sin(_yaw), cos(_yaw)) * minf(step, to.length())
		else:
			want_gait = 0.35 if off > 0.2 and not blocked else 0.0  # shuffle round on the spot
	elif _state in [State.WORK, State.REST] and not _spot.is_empty():
		turn_to = _spot.face
	elif _state == State.LOOK and target:
		var tl := _to_local2(target.global_position)
		var dir := tl - _pos
		var want := atan2(dir.x, dir.y)
		# Turn the whole body only when the head and torso can't reach.
		if absf(angle_difference(_yaw, want)) > HEAD_YAW + TORSO_YAW - 0.1:
			turn_to = want
			want_gait = 0.35
	_yaw = _approach_angle(_yaw, turn_to, TURN_RATE * delta)
	_gait = move_toward(_gait, want_gait, delta * 2.0)
	_phase += delta * _gait * SPEED / (2.0 * STRIDE) * TAU * (1.0 if want_gait >= 0.9 else 1.4)
	_work = move_toward(_work, 1.0 if _state == State.WORK else 0.0, delta * 1.2)
	_rest = move_toward(_rest, 1.0 if _state == State.REST else 0.0, delta * 0.8)
	_look = move_toward(_look, 1.0 if _state == State.LOOK else 0.0, delta * 1.6)


func _approach_angle(from: float, to: float, step: float) -> float:
	var d := angle_difference(from, to)
	return from + clampf(d, -step, step)


## A world point as chunk-local x,z (this robot's parent is the chunk).
func _to_local2(world: Vector3) -> Vector2:
	var p := get_parent() as Node3D
	var l := p.to_local(world) if p else world
	return Vector2(l.x, l.z)


func _pose(_delta: float) -> void:
	var rig := _rig
	var g := _gait
	var ph := _phase
	var swing := 0.42 * g
	var knee_lift := 0.75 * g
	var crouch := 0.35 * _work + 0.15 * _rest
	var foot_y: Array[float] = []
	var legs_h := 0.0
	for k in 2:
		var p := ph + PI * k
		var hip := swing * sin(p) + crouch * 0.6
		var knee := knee_lift * maxf(0.0, cos(p)) + crouch
		var leg: Array = _legs[k]
		(leg[0] as Node3D).rotation = Vector3(-hip, 0.0, 0.0)
		(leg[1] as Node3D).rotation = Vector3(knee, 0.0, 0.0)
		(leg[2] as Node3D).rotation = Vector3(hip - knee, 0.0, 0.0)
		var h: float = rig.thigh * cos(hip) + rig.shin * cos(hip - knee) + rig.ankle
		legs_h = maxf(legs_h, h)
		foot_y.append(h)
	_hips.position = Vector3(0.0, legs_h, 0.0)
	_hips.rotation = Vector3(0.0, 0.0, 0.04 * g * sin(ph))
	# Torso: bends over a job, sways as it walks, turns to watch.
	var watch_yaw := 0.0
	var watch_pitch := 0.0
	if target and _look > 0.0:
		var eye := _head.global_position + _head.global_basis * (rig.eye as Vector3)
		var to := target.global_position + Vector3.UP * 1.6 - eye
		var local := global_basis.inverse() * to
		var rel := atan2(local.x, local.z)
		watch_yaw = clampf(rel, -(HEAD_YAW + TORSO_YAW), HEAD_YAW + TORSO_YAW)
		watch_pitch = clampf(atan2(local.y, Vector2(local.x, local.z).length()), -HEAD_PITCH, HEAD_PITCH)
	var idle_scan := 0.0
	if _state == State.IDLE:
		idle_scan = _idle_yaw + 0.25 * sin(_t * 0.4)
	var want_torso := clampf(watch_yaw * 0.4, -TORSO_YAW, TORSO_YAW) * _look
	_torso_yaw = lerpf(_torso_yaw, want_torso, 0.12)
	var want_head := clampf(watch_yaw - _torso_yaw, -HEAD_YAW, HEAD_YAW) * _look + idle_scan * (1.0 - _look)
	_head_yaw = lerpf(_head_yaw, want_head, 0.1)
	var work_nod := 0.35 * _work + 0.1 * sin(_t * 1.7) * _work - 0.15 * _rest
	_head_pitch = lerpf(_head_pitch, -watch_pitch * _look + work_nod * (1.0 - _look), 0.1)
	_torso.rotation = Vector3(0.35 * _work + 0.05 * g, _torso_yaw - 0.05 * g * sin(ph), 0.0)
	_head.rotation = Vector3(_head_pitch, _head_yaw, 0.0)
	# Arms: swing against the legs walking; reach and fiddle at a job; hang at rest.
	for k in 2:
		var side := -1.0 if k == 0 else 1.0
		var arm: Array = _arms[k]
		var walk_swing := -0.35 * g * sin(ph + PI * k)
		var reach := (-1.0 + 0.25 * sin(_t * 2.3 + k * 1.7)) * _work
		var elbow := -0.25 - (0.6 + 0.35 * sin(_t * 3.1 + k)) * _work - 0.2 * g
		(arm[0] as Node3D).rotation = Vector3(walk_swing + reach, 0.0, side * (0.08 + 0.05 * _rest))
		(arm[1] as Node3D).rotation = Vector3(elbow, 0.0, 0.0)
	# Eyes: brighter while it watches.
	var bright := _look > 0.6
	if bright != looking:
		looking = bright
		_eyes.material_override = eye_material(bright)
	_glow.light_energy = lerpf(0.5, 1.6, _look)


func _place() -> void:
	var p := Vector3(_pos.x, SiteDressing.ground_height(data, _pos), _pos.y)
	var xf := Transform3D(Basis(Vector3.UP, _yaw).scaled(Vector3.ONE * float(data.size)), p)
	if not transform.is_equal_approx(xf):
		transform = xf


## The state, for tests: "idle", "walk", "work", "rest" or "look".
func state_name() -> String:
	return ["idle", "walk", "work", "rest", "look"][_state]


## Where it stands (chunk-local x,z).
func spot() -> Vector2:
	return _pos
