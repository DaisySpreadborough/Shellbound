class_name ShelterTablet
extends Node3D
## The shelter terminal: a rugged wall-mounted tablet with a thick bezel, bolted to a steel
## plate on the inside wall of a shelter. While the driver is out of the rover the shelter
## screen's UI is shown on it (a SubViewport texture) and its camera stands in front of it.
## When nobody is using it, it sits in standby with a slow pulsing logo.
##
## Local frame: the plate sits on the wall at z = 0 and the screen faces local +Z, centred on
## the origin. Built in code, like the shelter around it.

const AMBER := Color("f4a259")
const WARM := Color("ffb46b")

## Visible screen area, metres. 16:10 to match the UI's layout (ShelterScreen.UI_SIZE).
@export var screen_size := Vector2(1.16, 0.725)
## Bezel width on each side: left/right, top and bottom (the bottom carries the nameplate).
@export var bezel_side := 0.14
@export var bezel_top := 0.12
@export var bezel_bottom := 0.17
## Vertical field of view of the terminal camera, degrees.
@export var camera_fov := 36.0
## Share of the view's height (or width, when that's tighter) the tablet's body fills;
## the rest shows the wall plate and lamp around it.
@export_range(0.5, 1.0) var fill := 0.86

var camera: Camera3D
## The screen's quad; its local XY spans the visible screen.
var screen: MeshInstance3D

var _screen_mat: ShaderMaterial
var _led: StandardMaterial3D
var _screen_light: OmniLight3D
var _housing_center := Vector3.ZERO
var _front_z := 0.0
var _clock := 0.0
var _tween: Tween
var _live := false

const SCREEN_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;

uniform sampler2D ui : source_color, filter_linear, repeat_disable;
uniform float live = 0.0;
uniform float brightness = 1.25;
uniform vec3 accent : source_color = vec3(0.96, 0.64, 0.35);

void fragment() {
	vec2 p = (UV - 0.5) * vec2(1.6, 1.0);
	// Standby: dark glass with a slow breathing diamond and a hairline under it.
	float pulse = 0.5 + 0.5 * sin(TIME * 1.3);
	float dia = abs(p.x) + abs(p.y);
	float ring = smoothstep(0.010, 0.0, abs(dia - 0.075));
	float core = smoothstep(0.03, 0.0, dia) * 0.5;
	float line = smoothstep(0.004, 0.0, abs(p.y + 0.16)) * smoothstep(0.32, 0.0, abs(p.x));
	vec3 standby = vec3(0.018, 0.014, 0.026)
		+ accent * (ring + core) * (0.25 + 0.55 * pulse)
		+ accent * line * 0.25;
	vec3 shown = texture(ui, UV).rgb * brightness;
	vec3 c = mix(standby, shown, live);
	// A little panel character: corners fall off, faint row structure.
	float vig = smoothstep(1.05, 0.45, length(p * vec2(0.9, 1.15)));
	c *= mix(0.86, 1.0, vig);
	c *= 0.985 + 0.015 * sin(UV.y * 2513.0);
	ALBEDO = c;
}
"""

const STRIPE_SHADER := """
shader_type spatial;
uniform vec3 a : source_color = vec3(0.93, 0.66, 0.2);
uniform vec3 b : source_color = vec3(0.05, 0.045, 0.05);
uniform float count = 14.0;
void fragment() {
	float s = step(0.5, fract((UV.x * count) + UV.y * 0.6));
	ALBEDO = mix(b, a, s);
	ROUGHNESS = 0.7;
	METALLIC = 0.1;
}
"""


## The tablet on this shelter's wall, made on first use.
static func attach(shelter: Shelter) -> ShelterTablet:
	var existing := shelter.get_node_or_null(^"Tablet") as ShelterTablet
	if existing:
		return existing
	var t := ShelterTablet.new()
	t.name = "Tablet"
	t.transform = mount_for(shelter)
	shelter.add_child(t)
	t.set_nameplate(shelter.label)
	return t


## Where the tablet hangs: the shelter's own tablet_mount() if it has one, otherwise the
## left inside wall (x = -width/2, facing +X), a little behind the middle at eye height.
static func mount_for(shelter: Shelter) -> Transform3D:
	if shelter.has_method(&"tablet_mount"):
		return shelter.call(&"tablet_mount")
	var at := Vector3(-shelter.inner_size.x / 2.0, 1.7, -shelter.inner_size.z * 0.22)
	return Transform3D(Basis(Vector3.UP, PI / 2.0), at)


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_build()


func _process(delta: float) -> void:
	_clock += delta
	# Status LED: a slow amber heartbeat in standby, steady cyan while in use.
	if _led:
		if is_live():
			_led.emission = Color("7fd8f0")
			_led.emission_energy_multiplier = 3.0
		else:
			var beat := pow(maxf(0.0, sin(_clock * 2.2)), 8.0)
			_led.emission = AMBER
			_led.emission_energy_multiplier = 0.3 + 4.0 * beat


func is_live() -> bool:
	return _live


## Show this texture on the screen (the shelter UI), or null for standby.
func set_live(ui: Texture2D) -> void:
	if ui:
		_screen_mat.set_shader_parameter(&"ui", ui)
	_live = ui != null
	_screen_mat.set_shader_parameter(&"live", 1.0 if _live else 0.0)
	_screen_light.visible = ui != null


func set_nameplate(text: String) -> void:
	var plate := get_node_or_null(^"Nameplate") as Label3D
	if plate:
		plate.text = "%s  ·  TERMINAL" % text.to_upper()


## Make the terminal camera current and frame the tablet for this aspect ratio. With
## `animate`, it eases in from a step back, as if walking up to it.
func look(aspect: float, animate: bool) -> void:
	var dist := framing_distance(aspect)
	var rest := Vector3(_housing_center.x, _housing_center.y, _front_z + dist)
	camera.make_current()
	if _tween:
		_tween.kill()
	if not animate:
		camera.position = rest
		camera.rotation = Vector3.ZERO
		return
	camera.position = rest + Vector3(0.35, -0.05, dist * 0.5)
	camera.rotation = Vector3(0.0, deg_to_rad(6.0), 0.0)
	_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel()
	_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(camera, ^"position", rest, 0.7)
	_tween.tween_property(camera, ^"rotation", Vector3.ZERO, 0.7)


## Re-fit the camera after a window resize (no animation).
func reframe(aspect: float) -> void:
	if _tween and _tween.is_running():
		return
	camera.position = Vector3(_housing_center.x, _housing_center.y, _front_z + framing_distance(aspect))


func framing_distance(aspect: float) -> float:
	var size := housing_size()
	var half_v := tan(deg_to_rad(camera_fov) / 2.0)
	var by_height := (size.y / fill / 2.0) / half_v
	var by_width := (size.x / fill / 2.0) / (half_v * maxf(aspect, 0.1))
	return maxf(by_height, by_width)


func housing_size() -> Vector2:
	return Vector2(screen_size.x + 2.0 * bezel_side, screen_size.y + bezel_top + bezel_bottom)


## Where a ray through `pos` on the main viewport meets the screen, in 0..1 UV (y down).
## Returns Vector2(-1, -1) when it misses the plane.
func screen_uv(pos: Vector2) -> Vector2:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector2(-1.0, -1.0)
	var from := cam.project_ray_origin(pos)
	var dir := cam.project_ray_normal(pos)
	var xf := screen.global_transform
	var plane := Plane(xf.basis.z.normalized(), xf.origin)
	var hit: Variant = plane.intersects_ray(from, dir)
	if hit == null:
		return Vector2(-1.0, -1.0)
	var local: Vector3 = xf.affine_inverse() * (hit as Vector3)
	return Vector2(local.x / screen_size.x + 0.5, 0.5 - local.y / screen_size.y)


# --- Building -------------------------------------------------------------------------------

func _build() -> void:
	var size := housing_size()
	var plate_t := 0.025
	var standoff := 0.03
	var depth := 0.07
	var back_z := plate_t + standoff
	_front_z = back_z + depth
	# Screen centre is the origin; the housing is offset by the uneven bezels.
	_housing_center = Vector3(0.0, (bezel_top - bezel_bottom) / 2.0, 0.0)
	var hc := _housing_center

	var gunmetal := _metal(Color("2b2533"), 0.55, 0.6)
	var plate_mat := _metal(Color("4a4652"), 0.45, 0.75)
	var steel := _metal(Color("8c8794"), 0.35, 0.9)
	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = Color("9a5a26")
	rubber.roughness = 0.9
	var black := StandardMaterial3D.new()
	black.albedo_color = Color("0b0a0d")
	black.roughness = 0.25
	var stripes := ShaderMaterial.new()
	stripes.shader = Shader.new()
	stripes.shader.code = STRIPE_SHADER

	# Wall plate, bolted at the corners, with a hazard strip along its foot.
	var plate_size := size + Vector2(0.36, 0.34)
	_add_mesh(_slab(plate_size.x / 2.0, plate_size.y / 2.0, 0.03, plate_t, 0.006), Vector3(hc.x, hc.y, 0.0), plate_mat)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			_bolt(Vector3(hc.x + sx * (plate_size.x / 2.0 - 0.06), hc.y + sy * (plate_size.y / 2.0 - 0.06), plate_t), 0.022, steel)
	var strip := BoxMesh.new()
	strip.size = Vector3(plate_size.x - 0.26, 0.045, 0.004)
	_add_mesh(strip, Vector3(hc.x, hc.y - plate_size.y / 2.0 + 0.05, plate_t + 0.002), stripes)
	# Standoffs between plate and tablet.
	for sx in [-0.4, 0.4]:
		for sy in [-0.28, 0.28]:
			var post := CylinderMesh.new()
			post.top_radius = 0.025
			post.bottom_radius = 0.025
			post.height = standoff
			post.radial_segments = 12
			_add_mesh(post, Vector3(hc.x + sx, hc.y + sy, plate_t + standoff / 2.0), steel, Vector3(PI / 2.0, 0.0, 0.0))

	# The housing: rounded slab with a chamfered front edge and a recessed screen.
	_add_mesh(_housing(size, depth, 0.07, 0.014, 0.012), Vector3(hc.x, hc.y, back_z), gunmetal)
	# Rubber corner guards wrapping the four corners.
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var guard := _slab(0.075, 0.075, 0.05, depth + 0.012, 0.012)
			_add_mesh(guard, Vector3(hc.x + sx * (size.x / 2.0 - 0.062), hc.y + sy * (size.y / 2.0 - 0.062), back_z - 0.006), rubber)
	# Hex screws in the bezel.
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			_bolt(Vector3(sx * (screen_size.x / 2.0 + bezel_side * 0.5), sy * 0.14, _front_z), 0.011, steel)
	# Camera eye and status LED in the top bezel.
	var lens := CylinderMesh.new()
	lens.top_radius = 0.012
	lens.bottom_radius = 0.016
	lens.height = 0.006
	_add_mesh(lens, Vector3(0.0, screen_size.y / 2.0 + bezel_top * 0.5, _front_z + 0.002), black, Vector3(PI / 2.0, 0.0, 0.0))
	_led = StandardMaterial3D.new()
	_led.albedo_color = Color(0.1, 0.08, 0.06)
	_led.emission_enabled = true
	_led.emission = AMBER
	var led := SphereMesh.new()
	led.radius = 0.006
	led.height = 0.012
	_add_mesh(led, Vector3(0.06, screen_size.y / 2.0 + bezel_top * 0.5, _front_z + 0.002), _led)
	# Hardware buttons on the bottom bezel, right side.
	var foot_y := -screen_size.y / 2.0 - bezel_bottom * 0.5
	for i in 3:
		var key := _slab(0.032, 0.018, 0.012, 0.01, 0.003)
		_add_mesh(key, Vector3(screen_size.x / 2.0 - 0.06 - i * 0.09, foot_y, _front_z - 0.002), black)
	# Engraved nameplate on the bottom bezel.
	var plate_label := Label3D.new()
	plate_label.name = "Nameplate"
	plate_label.text = "SHELTER  ·  TERMINAL"
	plate_label.font_size = 32
	plate_label.pixel_size = 0.0006
	plate_label.outline_size = 0
	plate_label.shaded = true
	plate_label.modulate = Color("8f879c")
	plate_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	plate_label.position = Vector3(-screen_size.x / 2.0 + 0.03, foot_y, _front_z + 0.001)
	add_child(plate_label)
	var badge_mat := StandardMaterial3D.new()
	badge_mat.albedo_color = AMBER
	badge_mat.emission_enabled = true
	badge_mat.emission = AMBER
	badge_mat.emission_energy_multiplier = 0.6
	var badge := BoxMesh.new()
	badge.size = Vector3(0.02, 0.02, 0.003)
	_add_mesh(badge, Vector3(-screen_size.x / 2.0 + 0.005, foot_y, _front_z + 0.001), badge_mat, Vector3(0.0, 0.0, PI / 4.0))

	# The screen, sunk into the bezel, and a sheet of glass over it to catch the lamp.
	_screen_mat = ShaderMaterial.new()
	_screen_mat.shader = Shader.new()
	_screen_mat.shader.code = SCREEN_SHADER
	var quad := QuadMesh.new()
	quad.size = screen_size
	screen = MeshInstance3D.new()
	screen.name = "Screen"
	screen.mesh = quad
	screen.material_override = _screen_mat
	screen.position = Vector3(0.0, 0.0, _front_z - 0.011)
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(screen)
	var glass_mat := StandardMaterial3D.new()
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.albedo_color = Color(0.8, 0.85, 1.0, 0.035)
	glass_mat.roughness = 0.06
	glass_mat.metallic_specular = 0.9
	var glass_quad := QuadMesh.new()
	glass_quad.size = screen_size + Vector2(0.01, 0.01)
	var glass := MeshInstance3D.new()
	glass.mesh = glass_quad
	glass.material_override = glass_mat
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glass.position = Vector3(0.0, 0.0, _front_z - 0.009)
	add_child(glass)
	_screen_light = OmniLight3D.new()
	_screen_light.light_color = Color("a9c8ff")
	_screen_light.light_energy = 0.35
	_screen_light.omni_range = 2.2
	_screen_light.light_specular = 0.0
	_screen_light.position = Vector3(0.0, 0.0, _front_z + 0.45)
	_screen_light.visible = false
	add_child(_screen_light)

	# Conduit from the plate down to the floor and up toward the roof, clamped to the wall.
	var below := 1.7 - (-hc.y + plate_size.y / 2.0)
	_conduit(Vector3(hc.x + plate_size.x * 0.32, hc.y - plate_size.y / 2.0, 0.045), -below - 0.1, steel, gunmetal)
	_conduit(Vector3(hc.x - plate_size.x * 0.32, hc.y + plate_size.y / 2.0, 0.045), 4.0, steel, gunmetal)
	var junction := _slab(0.07, 0.09, 0.012, 0.06, 0.004)
	_add_mesh(junction, Vector3(hc.x + plate_size.x * 0.32, hc.y - plate_size.y / 2.0 - 0.55, 0.0), gunmetal)

	# A hooded lamp over the plate, lighting the bezel from above.
	var hood_y := hc.y + plate_size.y / 2.0 + 0.12
	var hood := BoxMesh.new()
	hood.size = Vector3(0.7, 0.06, 0.2)
	_add_mesh(hood, Vector3(hc.x, hood_y, 0.1), gunmetal)
	var tube_mat := StandardMaterial3D.new()
	tube_mat.albedo_color = WARM
	tube_mat.emission_enabled = true
	tube_mat.emission = WARM
	tube_mat.emission_energy_multiplier = 5.0
	var tube := BoxMesh.new()
	tube.size = Vector3(0.6, 0.015, 0.05)
	_add_mesh(tube, Vector3(hc.x, hood_y - 0.035, 0.15), tube_mat)
	var lamp := SpotLight3D.new()
	lamp.light_color = WARM
	lamp.light_energy = 2.2
	lamp.spot_range = 3.0
	lamp.spot_angle = 55.0
	lamp.spot_attenuation = 0.8
	lamp.shadow_enabled = true
	lamp.position = Vector3(hc.x, hood_y - 0.05, 0.32)
	lamp.rotation = Vector3(deg_to_rad(-62.0), 0.0, 0.0)
	add_child(lamp)

	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = camera_fov
	camera.near = 0.02
	camera.far = 4000.0
	camera.position = Vector3(hc.x, hc.y, _front_z + framing_distance(16.0 / 9.0))
	var attrs := CameraAttributesPractical.new()
	attrs.dof_blur_far_enabled = true
	attrs.dof_blur_far_distance = framing_distance(16.0 / 9.0) + 0.6
	attrs.dof_blur_far_transition = 2.5
	attrs.dof_blur_amount = 0.06
	camera.attributes = attrs
	add_child(camera)


func _conduit(from: Vector3, length: float, clamp_mat: Material, pipe_mat: Material) -> void:
	var pipe := CylinderMesh.new()
	pipe.top_radius = 0.022
	pipe.bottom_radius = 0.022
	pipe.height = absf(length)
	pipe.radial_segments = 12
	_add_mesh(pipe, from + Vector3(0.0, length / 2.0, 0.0), pipe_mat)
	var n := int(absf(length) / 0.7)
	for i in range(1, n + 1):
		var c := BoxMesh.new()
		c.size = Vector3(0.07, 0.025, 0.05)
		_add_mesh(c, from + Vector3(0.0, signf(length) * i * 0.7, -0.01), clamp_mat)


func _bolt(at: Vector3, radius: float, mat: Material) -> void:
	var head := CylinderMesh.new()
	head.top_radius = radius
	head.bottom_radius = radius
	head.height = radius * 0.6
	head.radial_segments = 6
	_add_mesh(head, at + Vector3(0.0, 0.0, radius * 0.3), mat, Vector3(PI / 2.0, 0.0, 0.0))


func _metal(color: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m


func _add_mesh(mesh: Mesh, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	add_child(mi)
	return mi


## A rounded rectangle outline in XY, counter-clockwise from +X, `seg` steps per corner.
static func _outline(hw: float, hh: float, r: float, seg: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	r = minf(r, minf(hw, hh))
	var centres := [Vector2(hw - r, hh - r), Vector2(-hw + r, hh - r), Vector2(-hw + r, -hh + r), Vector2(hw - r, -hh + r)]
	for c in 4:
		for s in seg + 1:
			var a := (c + float(s) / seg) * PI / 2.0
			pts.append(centres[c] + Vector2(cos(a), sin(a)) * r)
	return pts


## A closed rounded slab from z = 0 to z = depth with a chamfer on the front edge.
static func _slab(hw: float, hh: float, r: float, depth: float, bevel: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var o := _outline(hw, hh, r, 6)
	var inset := _outline(hw - bevel, hh - bevel, maxf(r - bevel, 0.001), 6)
	_cap(st, o, 0.0, Vector3.BACK * -1.0)
	_ring(st, o, 0.0, o, depth - bevel, 1.0)
	_ring(st, o, depth - bevel, inset, depth, 1.0)
	_cap(st, inset, depth, Vector3.BACK)
	return st.commit()


## The tablet body: a rounded slab whose front face has an opening for the screen, sunk
## `recess` metres into it. Centred on the screen opening's centre offset by the bezels.
func _housing(size: Vector2, depth: float, r: float, bevel: float, recess: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := size.x / 2.0
	var hh := size.y / 2.0
	var o := _outline(hw, hh, r, 8)
	var inset := _outline(hw - bevel, hh - bevel, r - bevel, 8)
	# The opening, in housing coordinates (the screen centre is offset from the housing's).
	var off := -Vector2(_housing_center.x, _housing_center.y)
	var hole := _outline(screen_size.x / 2.0 + 0.004, screen_size.y / 2.0 + 0.004, 0.012, 8)
	for i in hole.size():
		hole[i] += off
	var floor_hole := _outline(screen_size.x / 2.0, screen_size.y / 2.0, 0.008, 8)
	for i in floor_hole.size():
		floor_hole[i] += off
	_cap(st, o, 0.0, Vector3.FORWARD)
	_ring(st, o, 0.0, o, depth - bevel, 1.0)
	_ring(st, o, depth - bevel, inset, depth, 1.0)
	_ring(st, inset, depth, hole, depth, 1.0)
	_ring(st, hole, depth, floor_hole, depth - recess, -1.0)
	return st.commit()


## A flat polygon (convex outline) at height z, facing `normal`.
static func _cap(st: SurfaceTool, pts: PackedVector2Array, z: float, normal: Vector3) -> void:
	var c := Vector2.ZERO
	for p in pts:
		c += p
	c /= pts.size()
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		_tri(st, Vector3(c.x, c.y, z), Vector3(a.x, a.y, z), Vector3(b.x, b.y, z), normal)


## A band of quads joining two outlines with matching point counts. `out` = 1.0 when the
## band faces away from the shape's centre (or forward), -1.0 when it faces inward.
static func _ring(st: SurfaceTool, a: PackedVector2Array, za: float, b: PackedVector2Array, zb: float, out: float) -> void:
	var n := a.size()
	for i in n:
		var j := (i + 1) % n
		var p0 := Vector3(a[i].x, a[i].y, za)
		var p1 := Vector3(a[j].x, a[j].y, za)
		var p2 := Vector3(b[j].x, b[j].y, zb)
		var p3 := Vector3(b[i].x, b[i].y, zb)
		var mid := (a[i] + a[j] + b[i] + b[j]) / 4.0
		var hint := Vector3(mid.x, mid.y, 0.0).normalized() * out
		if za != zb:
			hint += Vector3(0.0, 0.0, signf(zb - za) * 0.01)
		else:
			hint = Vector3(0.0, 0.0, 1.0)
		var normal := (p1 - p0).cross(p3 - p0).normalized()
		if normal.dot(hint) < 0.0:
			normal = -normal
		_tri(st, p0, p1, p2, normal)
		_tri(st, p0, p2, p3, normal)


## One triangle wound clockwise as seen from `normal` (Godot's front face).
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, normal: Vector3) -> void:
	if (b - a).cross(c - a).dot(normal) > 0.0:
		var t := b
		b = c
		c = t
	st.set_normal(normal)
	st.add_vertex(a)
	st.set_normal(normal)
	st.add_vertex(b)
	st.set_normal(normal)
	st.add_vertex(c)
