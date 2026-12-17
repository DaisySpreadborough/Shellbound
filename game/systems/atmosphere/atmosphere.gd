class_name Atmosphere
extends Node3D
## The air round the rover on a generated region (levels/region):
## - ground haze: drifting dust banks low over the ground in a box of volumetric fog that
##   follows the camera, lit by the roof light and by
## - headlights: two lamps on the front beam whose beams show in the dust (H toggles),
## - the air of the halls: in a freezer, breath on the cold cab's glass and ice crystals
##   glinting round the rover; in an oven, embers rising and the view wobbling in the
##   heat. The mist and glowing haze that fill each hall are the hall's own
##   (IndustrialHall), as are the light shafts from the roof lamps (shell_sky.gdshader).
## Purely visual: nothing here touches the driving.

const DEFAULT_TUNING := "res://data/atmosphere.tres"
## Front beam lamps on the body (art/blender/rover_body.py), rover space, +Z forward.
const HEADLIGHT_SPOTS := [Vector3(0.6, 0.55, 2.66), Vector3(-0.6, 0.55, 2.66)]

@export var tuning: AtmosphereTuning
@export var world: RegionWorld
@export var rover: Rover
## Breath shows while the run's cold sets in, too.
@export var run_loop: RunLoop

## 0..1: how much the rover is in a freezer's or an oven's air (eased in and out).
var cold := 0.0
var heat := 0.0
## The hall the rover is in (-1 none), and its kind.
var hall := -1
var headlights_on := true

var _haze: FogVolume
var _headlights: Array[SpotLight3D] = []
var _breath: GPUParticles3D
var _crystals: GPUParticles3D
var _embers: GPUParticles3D
var _shimmer: MeshInstance3D
var _breath_clock := 0.0
var _hall_clock := 0.0


func _ready() -> void:
	if tuning == null:
		tuning = load(DEFAULT_TUNING)
	headlights_on = tuning.headlights_on
	_haze = FogVolume.new()
	_haze.name = "GroundHaze"
	_haze.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	_haze.size = Vector3(tuning.haze_size, tuning.haze_falloff * 6.0, tuning.haze_size)
	var hm := ShaderMaterial.new()
	hm.shader = preload("res://systems/atmosphere/ground_haze.gdshader")
	hm.set_shader_parameter(&"density", tuning.haze_density)
	hm.set_shader_parameter(&"falloff", tuning.haze_falloff)
	hm.set_shader_parameter(&"albedo", tuning.haze_color)
	_haze.material = hm
	add_child(_haze)
	_breath = _make_breath()
	_crystals = _make_crystals()
	_embers = _make_embers()
	_shimmer = _make_shimmer()
	if rover:
		_add_headlights()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"headlights"):
		set_headlights(not headlights_on)


func set_headlights(on: bool) -> void:
	headlights_on = on
	for l in _headlights:
		l.visible = on


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position
	# The haze box sits on the ground under the camera (the rover's wheels, or the camera
	# itself when it flies high: the haze then simply stays below).
	var floor_y := rover.global_position.y - 1.0 if rover else eye.y - 2.0
	_haze.global_position = Vector3(eye.x, floor_y + _haze.size.y * 0.5, eye.z)

	_hall_clock -= delta
	if _hall_clock <= 0.0 and world and world.plan:
		_hall_clock = 0.25
		hall = world.plan.hall_at(world.rover_map()) if rover else -1
	var kind: int = world.plan.halls[hall].kind if hall >= 0 else -1
	var k := clampf(delta / tuning.hall_blend_s, 0.0, 1.0)
	cold = move_toward(cold, 1.0 if kind == RegionPlan.HallKind.FREEZER else 0.0, k)
	heat = move_toward(heat, 1.0 if kind == RegionPlan.HallKind.OVEN else 0.0, k)

	var in_cab := rover != null and cam == rover.get_node_or_null(^"CabinCamera")
	_update_breath(delta, cam, in_cab)
	for p: GPUParticles3D in [_crystals, _embers]:
		if p:
			p.global_position = eye
	if _crystals:
		_crystals.emitting = cold > 0.05
		_crystals.amount_ratio = cold
	if _embers:
		_embers.emitting = heat > 0.05
		_embers.amount_ratio = heat
	_shimmer.visible = heat > 0.01 and tuning.shimmer > 0.0
	(_shimmer.material_override as ShaderMaterial).set_shader_parameter(&"strength", heat)


func _update_breath(delta: float, cam: Camera3D, in_cab: bool) -> void:
	if _breath == null:
		return
	var chill := cold
	if run_loop and run_loop.cold_clock > 0.0:
		chill = maxf(chill, clampf(run_loop.cold_clock / 8.0, 0.0, 1.0))
	_breath_clock += delta
	if _breath_clock > tuning.breath_every_s:
		_breath_clock = 0.0
	# Breathe out for the first part of each cycle.
	_breath.emitting = in_cab and chill > 0.3 and _breath_clock < 0.9
	_breath.amount_ratio = clampf(chill, 0.0, 1.0)
	# Just ahead of the eyes and a little below, toward the glass.
	_breath.global_transform = cam.global_transform.translated_local(Vector3(0.0, -0.14, -0.3))


func _add_headlights() -> void:
	for at: Vector3 in HEADLIGHT_SPOTS:
		var l := SpotLight3D.new()
		l.name = "Headlight"
		l.position = at
		# Spot lights shine down their -Z; the rover faces +Z. Dipped a little.
		l.basis = Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, deg_to_rad(-3.0))
		l.light_color = tuning.headlight_color
		l.light_energy = tuning.headlight_energy
		l.spot_range = tuning.headlight_range
		l.spot_angle = tuning.headlight_angle
		l.spot_angle_attenuation = 0.6
		l.spot_attenuation = 0.9
		l.light_volumetric_fog_energy = tuning.headlight_beam
		l.shadow_enabled = at.x > 0.0  # one shadow is plenty
		l.light_specular = 0.6
		l.visible = headlights_on
		rover.add_child(l)
		_headlights.append(l)


# Particles and the heat haze ------------------------------------------------------------

func _soft_quad(size: float, color: Color, glow := 0.0) -> QuadMesh:
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 64
	tex.height = 64
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = color
	mat.albedo_texture = tex
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.disable_receive_shadows = true
	if glow > 0.0:
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.albedo_color = Color(color.r * glow, color.g * glow, color.b * glow, color.a)
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	quad.material = mat
	return quad


func _fade_ramp(offsets: PackedFloat32Array, alphas: PackedFloat32Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = offsets
	var cols := PackedColorArray()
	for a in alphas:
		cols.append(Color(1, 1, 1, a))
	g.colors = cols
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


## Breath fogging the air of the cab: a soft puff rolling forward onto the glass.
func _make_breath() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Breath"
	p.amount = 18
	p.lifetime = 2.4
	p.local_coords = false
	p.emitting = false
	p.draw_pass_1 = _soft_quad(0.16, Color(0.92, 0.95, 1.0, 0.22))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0.0, 0.25, -1.0)
	m.spread = 18.0
	m.initial_velocity_min = 0.18
	m.initial_velocity_max = 0.32
	m.gravity = Vector3(0.0, 0.03, 0.0)
	m.damping_min = 0.08
	m.damping_max = 0.15
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.03
	m.turbulence_enabled = true
	m.turbulence_noise_strength = 0.3
	m.turbulence_noise_scale = 1.5
	m.turbulence_influence_min = 0.02
	m.turbulence_influence_max = 0.06
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.3))
	grow.add_point(Vector2(1.0, 3.2))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	m.scale_curve = grow_tex
	m.color_ramp = _fade_ramp(PackedFloat32Array([0.0, 0.15, 1.0]), PackedFloat32Array([0.0, 1.0, 0.0]))
	p.process_material = m
	add_child(p)
	return p


## Ice crystals drifting and glinting in a freezer's air.
func _make_crystals() -> GPUParticles3D:
	if tuning.ice_crystals <= 0:
		return null
	var p := GPUParticles3D.new()
	p.name = "IceCrystals"
	p.amount = tuning.ice_crystals
	p.lifetime = 6.0
	p.preprocess = 6.0
	p.local_coords = false
	p.emitting = false
	p.draw_pass_1 = _soft_quad(0.04, Color(0.85, 0.95, 1.0, 0.9), 1.8)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-40, -20, -40), Vector3(80, 40, 80))
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(22.0, 7.0, 22.0)
	m.direction = Vector3(1.0, -0.2, 0.4)
	m.spread = 60.0
	m.initial_velocity_min = 0.2
	m.initial_velocity_max = 0.9
	m.gravity = Vector3(0.0, -0.08, 0.0)
	m.turbulence_enabled = true
	m.turbulence_noise_strength = 1.2
	m.turbulence_noise_scale = 4.0
	m.turbulence_influence_min = 0.05
	m.turbulence_influence_max = 0.2
	m.scale_min = 0.4
	m.scale_max = 1.2
	m.color_ramp = _fade_ramp(PackedFloat32Array([0.0, 0.2, 0.5, 0.8, 1.0]), PackedFloat32Array([0.0, 1.0, 0.3, 1.0, 0.0]))
	p.process_material = m
	add_child(p)
	return p


## Embers and sparks rising through an oven's air.
func _make_embers() -> GPUParticles3D:
	if tuning.embers <= 0:
		return null
	var p := GPUParticles3D.new()
	p.name = "Embers"
	p.amount = tuning.embers
	p.lifetime = 5.0
	p.preprocess = 5.0
	p.local_coords = false
	p.emitting = false
	p.draw_pass_1 = _soft_quad(0.07, Color(1.0, 0.45, 0.12, 1.0), 4.0)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-50, -20, -50), Vector3(100, 60, 100))
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(30.0, 4.0, 30.0)
	m.direction = Vector3(0.0, 1.0, 0.0)
	m.spread = 25.0
	m.initial_velocity_min = 1.0
	m.initial_velocity_max = 3.5
	m.gravity = Vector3(0.0, 0.6, 0.0)
	m.turbulence_enabled = true
	m.turbulence_noise_strength = 2.0
	m.turbulence_noise_scale = 3.0
	m.turbulence_influence_min = 0.1
	m.turbulence_influence_max = 0.3
	m.scale_min = 0.3
	m.scale_max = 1.0
	m.color_ramp = _fade_ramp(PackedFloat32Array([0.0, 0.1, 0.6, 1.0]), PackedFloat32Array([0.0, 1.0, 0.7, 0.0]))
	p.process_material = m
	add_child(p)
	return p


func _make_shimmer() -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var mi := MeshInstance3D.new()
	mi.name = "HeatShimmer"
	mi.mesh = quad
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://systems/atmosphere/heat_shimmer.gdshader")
	mat.set_shader_parameter(&"amplitude", tuning.shimmer)
	mi.material_override = mat
	# Drawn over the whole screen wherever the camera is.
	mi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	add_child(mi)
	return mi
