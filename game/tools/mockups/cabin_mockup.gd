extends Node3D
## A look-development mockup of the rover cabin (V1), built from code so it can be
## rendered in the real game before any modelling starts. It is not wired into the
## rover yet: tools/capture_cabin_mockup.gd adds it to the rover, hides the old box
## interior and the HUD, and saves screenshots.
##
## Layout is in rover space: +Z forward, +Y up, +X is the driver's (left) side.
## The driver's eye is the CabinCamera's rest position.
##
## What it shows:
## - a raked windscreen in a heavy riveted frame, thick A-pillars, side windows
## - three dash screens that take over from the HUD: fuel + speed in front of the
##   driver, surface + route in the centre, rover condition on the right
## - toggle rows, vents, a grab handle, an overhead switch panel, a wiper
## - a steering wheel (the game is played with a wheel, not twin sticks)
## - the white hood with its purple stripe, seen through dusty glass

const EYE := Vector3(0.45, 1.72, 0.35)

const AMBER := Color("f4a259")
const CYAN := Color("7fd8f0")
const LAVENDER := Color("b98cff")
const RED := Color("ff5a4e")
const SCREEN_BG := Color("120d18")

# Windscreen: bottom edge (cowl) and top edge (header), raked back.
const WS_BOTTOM := Vector3(0.0, 1.40, 1.15)
const WS_TOP := Vector3(0.0, 2.0, 0.75)
const WS_WIDTH := 1.84

## Values shown on the screens, so the mockup reads like a moment of play.
@export var fuel_litres := 44.9
@export var fuel_capacity := 60.0
@export var speed_kmh := 34
@export var surface_name := "GRAVEL ROAD"
@export var grip := 0.88
@export var tires := 0.72
@export var chassis := 0.96
@export var engine := 1.0
@export var next_stop := "SHELTER 12"
@export var next_stop_km := 2.9

var _paint: StandardMaterial3D
var _plastic: StandardMaterial3D
var _rubber: StandardMaterial3D
var _metal: StandardMaterial3D
var _hood: StandardMaterial3D
var _stripe: StandardMaterial3D


func _ready() -> void:
	_make_materials()
	_build_shell()
	_build_windscreen()
	_build_side_windows()
	_build_dash()
	_build_screens()
	_build_controls()
	_build_wheel()
	_build_overhead()
	_build_hood()
	_build_lights()


# --- materials -------------------------------------------------------------

func _noise_tex(freq: float, dark: Color, light: Color) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.frequency = freq
	n.fractal_octaves = 5
	var g := Gradient.new()
	g.set_color(0, dark)
	g.set_color(1, light)
	var t := NoiseTexture2D.new()
	t.width = 512
	t.height = 512
	t.seamless = true
	t.noise = n
	t.color_ramp = g
	return t


func _mat(dark: Color, light: Color, rough: float, metal: float, scale: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _noise_tex(0.02, dark, light)
	m.roughness = rough
	m.roughness_texture = _noise_tex(0.05, Color(0.75, 0.75, 0.75), Color(1, 1, 1))
	m.metallic = metal
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _make_materials() -> void:
	# Worn gunmetal paint for the structure, darker plastics for the dash.
	_paint = _mat(Color(0.16, 0.16, 0.175), Color(0.31, 0.305, 0.32), 0.62, 0.35, 1.6)
	_plastic = _mat(Color(0.075, 0.075, 0.085), Color(0.15, 0.145, 0.16), 0.8, 0.0, 2.5)
	_rubber = _mat(Color(0.03, 0.03, 0.035), Color(0.07, 0.07, 0.075), 0.92, 0.0, 4.0)
	_metal = _mat(Color(0.32, 0.32, 0.34), Color(0.5, 0.49, 0.5), 0.4, 0.85, 3.0)
	_hood = _mat(Color(0.66, 0.64, 0.68), Color(0.86, 0.84, 0.88), 0.55, 0.1, 0.8)
	_stripe = _mat(Color(0.28, 0.16, 0.42), Color(0.42, 0.25, 0.63), 0.45, 0.1, 0.8)


# --- helpers ---------------------------------------------------------------

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, basis := Basis.IDENTITY) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.transform = Transform3D(basis, pos)
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, mat: Material, basis := Basis.IDENTITY, segs := 16) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	mi.transform = Transform3D(basis, pos)
	parent.add_child(mi)
	return mi


## A pivot whose +Z faces the driver's eye (pitch only), for panels and screens.
func _facing(pos: Vector3, extra_pitch := 0.0) -> Node3D:
	var p := Node3D.new()
	var to_eye := EYE - pos
	to_eye.x = 0.0
	var b := Basis.looking_at(-to_eye.normalized(), Vector3.UP)
	b = b * Basis(Vector3.RIGHT, deg_to_rad(extra_pitch))
	p.transform = Transform3D(b, pos)
	add_child(p)
	return p


func _rounded_rect(w: float, h: float, r: float, per_corner: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var cx := w / 2.0 - r
	var cy := h / 2.0 - r
	var centers := [Vector2(cx, cy), Vector2(-cx, cy), Vector2(-cx, -cy), Vector2(cx, -cy)]
	for c in 4:
		for i in per_corner + 1:
			var a := (c + float(i) / per_corner) * PI / 2.0
			pts.append(centers[c] + Vector2(cos(a), sin(a)) * r)
	return pts


## A flat frame between an outer and an inner rounded rectangle, with a lip of
## the given depth around the opening (toward -normal, i.e. into the cabin).
func _frame_mesh(outer: Vector2, inner: Vector2, r_out: float, r_in: float, depth: float) -> ArrayMesh:
	var n := 8
	var o := _rounded_rect(outer.x, outer.y, r_out, n)
	var i := _rounded_rect(inner.x, inner.y, r_in, n)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := o.size()
	for k in count:
		var k2 := (k + 1) % count
		var a := Vector3(o[k].x, o[k].y, 0)
		var b := Vector3(o[k2].x, o[k2].y, 0)
		var c := Vector3(i[k].x, i[k].y, 0)
		var d := Vector3(i[k2].x, i[k2].y, 0)
		st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
		st.add_vertex(b); st.add_vertex(d); st.add_vertex(c)
		# Lip around the opening, and a back skin so it is solid from both sides.
		var c2 := c + Vector3(0, 0, -depth)
		var d2 := d + Vector3(0, 0, -depth)
		st.add_vertex(c); st.add_vertex(d); st.add_vertex(c2)
		st.add_vertex(d); st.add_vertex(d2); st.add_vertex(c2)
		var a2 := a + Vector3(0, 0, -depth)
		var b2 := b + Vector3(0, 0, -depth)
		st.add_vertex(a2); st.add_vertex(c2); st.add_vertex(b2)
		st.add_vertex(b2); st.add_vertex(c2); st.add_vertex(d2)
	st.generate_normals()
	return st.commit()


func _ws_basis() -> Basis:
	var up := (WS_TOP - WS_BOTTOM).normalized()
	var x := Vector3.RIGHT
	var z := x.cross(up).normalized() # points forward/up, out of the cabin
	return Basis(x, up, z)


# --- structure -------------------------------------------------------------

func _build_shell() -> void:
	# Roof, floor, back wall, door panels below the side windows.
	_box(self, Vector3(2.02, 0.07, 2.0), Vector3(0, 2.07, -0.2), _paint)
	_box(self, Vector3(2.0, 0.06, 2.4), Vector3(0, 1.13, 0.1), _rubber)
	# Brow over the windscreen header, closing the roof line.
	_box(self, Vector3(2.08, 0.1, 0.3), Vector3(0, 2.1, 0.66), _paint)
	# Passenger seat, seen on a glance right.
	_box(self, Vector3(0.52, 0.14, 0.5), Vector3(-0.5, 1.3, -0.05), _plastic)
	_box(self, Vector3(0.52, 0.7, 0.14), Vector3(-0.5, 1.68, -0.32), _plastic, Basis(Vector3.RIGHT, deg_to_rad(-12.0)))
	_box(self, Vector3(0.3, 0.16, 0.1), Vector3(-0.5, 2.0, -0.4), _plastic, Basis(Vector3.RIGHT, deg_to_rad(-12.0)))
	_box(self, Vector3(0.5, 0.06, 0.5), Vector3(-0.5, 1.2, -0.05), _metal)
	_box(self, Vector3(2.0, 1.2, 0.08), Vector3(0, 1.5, -1.05), _paint)
	for side in [1.0, -1.0]:
		_box(self, Vector3(0.1, 0.5, 2.3), Vector3(side * 0.99, 1.17, 0.15), _paint)
		# Arm rest / door pull along the door top.
		_box(self, Vector3(0.09, 0.05, 0.9), Vector3(side * 0.92, 1.42, 0.25), _plastic)
		_box(self, Vector3(0.05, 0.08, 0.36), Vector3(side * 0.86, 1.36, 0.45), _rubber)


func _build_windscreen() -> void:
	var b := _ws_basis()
	var center := (WS_BOTTOM + WS_TOP) / 2.0
	var height := WS_BOTTOM.distance_to(WS_TOP)
	var frame := MeshInstance3D.new()
	frame.mesh = _frame_mesh(Vector2(2.06, height + 0.34), Vector2(WS_WIDTH - 0.06, height - 0.04), 0.03, 0.1, 0.07)
	frame.material_override = _paint
	frame.transform = Transform3D(b, center)
	add_child(frame)
	# Glass sits just outside the frame.
	_glass(Vector2(WS_WIDTH, height + 0.02), Transform3D(b, center + b.z * 0.012), true)
	# Rivets along the frame, the tactile "built to survive" read.
	var inner := Vector2(WS_WIDTH - 0.06, height - 0.04)
	for k in 26:
		var t := float(k) / 26.0
		var p := _rect_perimeter(inner.x + 0.1, inner.y + 0.1, t)
		_cyl(frame, 0.009, 0.012, Vector3(p.x, p.y, -0.006), _metal, Basis(Vector3.RIGHT, PI / 2.0), 8)
	# A-pillars with a heavy inner trim, running down the windscreen sides.
	for side in [1.0, -1.0]:
		var bottom := Vector3(side * 0.98, 1.36, 1.10)
		var top := Vector3(side * 0.98, 2.04, 0.70)
		var mid := (bottom + top) / 2.0
		var pb := Basis(Vector3.RIGHT, -(WS_TOP - WS_BOTTOM).angle_to(Vector3.UP))
		_box(self, Vector3(0.16, bottom.distance_to(top) + 0.05, 0.14), mid + Vector3(-side * 0.02, 0, -0.06), _paint, pb)
		_box(self, Vector3(0.05, bottom.distance_to(top) - 0.1, 0.05), mid + Vector3(-side * 0.11, 0, -0.12), _plastic, pb)
	# Grab handle on the driver's A-pillar.
	var gb := Basis(Vector3.RIGHT, -(WS_TOP - WS_BOTTOM).angle_to(Vector3.UP))
	var gmid := Vector3(0.84, 1.74, 0.80)
	_box(self, Vector3(0.035, 0.34, 0.035), gmid + Vector3(0, 0, -0.07), _rubber, gb)
	for s in [-1.0, 1.0]:
		_box(self, Vector3(0.03, 0.03, 0.08), gmid + gb.y * (s * 0.15) + Vector3(0, 0, -0.03), _metal, gb)
	# Wiper on the passenger side, resting at an angle like the concept.
	var piv := WS_BOTTOM + Vector3(-0.35, 0.04, 0) + b.z * 0.03
	var wb := b * Basis(Vector3.BACK, deg_to_rad(58.0))
	_box(self, Vector3(0.012, 0.62, 0.02), piv + wb.y * 0.31, _rubber, wb)
	_box(self, Vector3(0.02, 0.5, 0.015), piv + wb.y * 0.33 + b.z * 0.012, _metal, wb)
	_cyl(self, 0.02, 0.03, piv, _metal, b * Basis(Vector3.RIGHT, PI / 2.0))


func _rect_perimeter(w: float, h: float, t: float) -> Vector2:
	var per := 2.0 * (w + h)
	var d := t * per
	if d < w:
		return Vector2(-w / 2.0 + d, h / 2.0)
	d -= w
	if d < h:
		return Vector2(w / 2.0, h / 2.0 - d)
	d -= h
	if d < w:
		return Vector2(w / 2.0 - d, -h / 2.0)
	d -= w
	return Vector2(-w / 2.0, -h / 2.0 + d)


func _build_side_windows() -> void:
	for side in [1.0, -1.0]:
		var b := Basis(Vector3.UP, side * PI / 2.0)
		var center := Vector3(side * 1.0, 1.72, 0.32)
		var frame := MeshInstance3D.new()
		frame.mesh = _frame_mesh(Vector2(1.9, 0.74), Vector2(1.3, 0.54), 0.02, 0.08, 0.06)
		frame.material_override = _paint
		frame.transform = Transform3D(b, center)
		add_child(frame)
		_glass(Vector2(1.36, 0.58), Transform3D(b, center + b.z * 0.01), false)
		# Vertical B-pillar post behind the window.
		_box(self, Vector3(0.12, 1.2, 0.14), Vector3(side * 0.96, 1.5, -0.62), _paint)


func _glass(size: Vector2, xf: Transform3D, wiper_arc: bool) -> void:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_schlick_ggx;
uniform bool wiper_arc = false;
uniform vec2 size = vec2(1.8, 0.8);
float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p){
	vec2 i = floor(p); vec2 f = fract(p); f = f*f*(3.0-2.0*f);
	return mix(mix(hash(i), hash(i+vec2(1,0)), f.x), mix(hash(i+vec2(0,1)), hash(i+vec2(1,1)), f.x), f.y);
}
float fbm(vec2 p){ float v = 0.0; float a = 0.5; for (int i = 0; i < 5; i++){ v += a*vnoise(p); p *= 2.03; a *= 0.5; } return v; }
void fragment(){
	vec2 p = (UV - 0.5) * size;
	// Dust builds up toward the bottom and the edges.
	float edge = smoothstep(0.25, 0.0, min(size.x*0.5 - abs(p.x), size.y*0.5 - abs(p.y)));
	float bottom = smoothstep(0.0, -size.y*0.5, p.y);
	float dust = fbm(p * 6.0) * (0.35 + 0.65 * max(edge, bottom * 0.8));
	if (wiper_arc) {
		// Two cleaner arcs swept by the wipers.
		float d1 = length(p - vec2(-0.35, -size.y*0.5));
		float d2 = length(p - vec2(0.45, -size.y*0.5));
		float arc = max(smoothstep(0.75, 0.68, d1) * smoothstep(0.12, 0.2, d1),
		                smoothstep(0.75, 0.68, d2) * smoothstep(0.12, 0.2, d2));
		dust *= 1.0 - 0.75 * arc;
	}
	float speck = step(0.985, hash(floor(p * 260.0))) * 0.5;
	ALBEDO = mix(vec3(0.55, 0.58, 0.6), vec3(0.62, 0.52, 0.42), dust);
	ALPHA = clamp(0.05 + dust * 0.32 + speck * 0.3, 0.0, 0.6);
	ROUGHNESS = mix(0.04, 0.6, dust);
	METALLIC = 0.0;
	SPECULAR = 0.6;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter(&"wiper_arc", wiper_arc)
	m.set_shader_parameter(&"size", size)
	var q := QuadMesh.new()
	q.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = m
	mi.transform = xf
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# --- dash ------------------------------------------------------------------

func _build_dash() -> void:
	# Main dash body under the windscreen, and the glare shield on top.
	_box(self, Vector3(1.96, 0.42, 0.42), Vector3(0, 1.07, 1.06), _plastic)
	_box(self, Vector3(1.96, 0.05, 0.3), Vector3(0, 1.35, 1.1), _rubber, Basis(Vector3.RIGHT, deg_to_rad(-12.0)))
	# Lower knee panel and a centre tunnel.
	_box(self, Vector3(1.9, 0.3, 0.1), Vector3(0, 0.98, 0.8), _paint)
	_box(self, Vector3(0.3, 0.12, 0.6), Vector3(-0.05, 1.2, 0.4), _plastic)
	# Vents at both ends of the dash.
	for x in [0.83, -0.86]:
		var v := _facing(Vector3(x, 1.32, 0.86))
		_box(v, Vector3(0.15, 0.13, 0.05), Vector3(0, 0, -0.03), _rubber)
		for k in 5:
			_box(v, Vector3(0.13, 0.008, 0.035), Vector3(0, -0.05 + k * 0.025, 0.0), _metal, Basis(Vector3.RIGHT, deg_to_rad(-25.0)))


## One instrument pod: housing, bezel, visor. Returns the pivot; the screen goes at z=0.
func _pod(pos: Vector3, w: float, h: float, pitch := 0.0) -> Node3D:
	var p := _facing(pos, pitch)
	_box(p, Vector3(w + 0.07, h + 0.07, 0.2), Vector3(0, 0, -0.1), _plastic)
	_box(p, Vector3(w + 0.09, 0.025, 0.12), Vector3(0, h / 2.0 + 0.045, 0.03), _paint) # visor
	for s in [-1.0, 1.0]:
		_box(p, Vector3(0.025, h + 0.09, 0.08), Vector3(s * (w / 2.0 + 0.045), 0, 0.01), _paint)
	_box(p, Vector3(w + 0.09, 0.03, 0.06), Vector3(0, -h / 2.0 - 0.045, 0.0), _paint)
	return p


func _build_screens() -> void:
	# Driver: fuel + speed, right in front of the wheel.
	var d := _pod(Vector3(0.45, 1.42, 0.92), 0.48, 0.16)
	_screen(d, Vector2(0.48, 0.16), Vector2i(720, 240), _draw_driver)
	# Centre: surface / grip and the next stop.
	var c := _pod(Vector3(-0.1, 1.39, 0.93), 0.3, 0.17)
	_screen(c, Vector2(0.3, 0.17), Vector2i(450, 255), _draw_centre)
	# Passenger side: rover condition.
	var r := _pod(Vector3(-0.54, 1.43, 0.95), 0.4, 0.22)
	_screen(r, Vector2(0.4, 0.22), Vector2i(560, 308), _draw_condition)


func _screen(parent: Node3D, size: Vector2, px: Vector2i, painter: Callable) -> void:
	var vp := SubViewport.new()
	vp.size = px
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var canvas := Control.new()
	canvas.size = Vector2(px)
	canvas.draw.connect(func(): painter.call(canvas))
	vp.add_child(canvas)
	add_child(vp)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = vp.get_texture()
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var q := QuadMesh.new()
	q.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = m
	mi.position = Vector3(0, 0, 0.002)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	# A faint glass layer over the screen for a reflection.
	var g := StandardMaterial3D.new()
	g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	g.albedo_color = Color(0.6, 0.6, 0.7, 0.05)
	g.roughness = 0.08
	var gq := MeshInstance3D.new()
	gq.mesh = q
	gq.material_override = g
	gq.position = Vector3(0, 0, 0.006)
	parent.add_child(gq)


# --- screen painters (Control._draw calls) --------------------------------

func _font() -> Font:
	return ThemeDB.fallback_font


func _text(c: Control, pos: Vector2, s: String, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	c.draw_string(_font(), pos, s, align, width, size, col)


func _bg(c: Control, title := "") -> void:
	c.draw_rect(Rect2(Vector2.ZERO, c.size), SCREEN_BG)
	# Scanline texture for a rugged, low-tech display.
	for y in range(0, int(c.size.y), 4):
		c.draw_line(Vector2(0, y), Vector2(c.size.x, y), Color(1, 1, 1, 0.025))
	c.draw_rect(Rect2(Vector2(6, 6), c.size - Vector2(12, 12)), Color(LAVENDER, 0.25), false, 2.0)
	if title != "":
		_text(c, Vector2(20, 38), title, 22, Color(LAVENDER, 0.9))


func _draw_driver(c: Control) -> void:
	_bg(c)
	var frac := fuel_litres / fuel_capacity
	_text(c, Vector2(26, 52), "FUEL", 30, AMBER)
	_text(c, Vector2(26, 186), "%d%%" % roundi(frac * 100.0), 40, AMBER)
	_text(c, Vector2(130, 186), "%.1f / %d L" % [fuel_litres, roundi(fuel_capacity)], 24, Color(AMBER, 0.75))
	# Segmented bar.
	var segs := 20
	for k in segs:
		var x := 26.0 + k * 21.0
		var on := float(k) / segs < frac
		var col := AMBER if on else Color(AMBER, 0.12)
		if on and k < 3:
			col = RED
		c.draw_rect(Rect2(x, 72, 16, 54), col)
	_text(c, Vector2(26, 222), "E", 20, Color(AMBER, 0.6))
	_text(c, Vector2(426, 222), "F", 20, Color(AMBER, 0.6))
	c.draw_line(Vector2(470, 20), Vector2(470, 220), Color(LAVENDER, 0.3), 2.0)
	_text(c, Vector2(480, 140), str(speed_kmh), 104, CYAN, HORIZONTAL_ALIGNMENT_CENTER, 220)
	_text(c, Vector2(480, 182), "km/h", 28, Color(CYAN, 0.75), HORIZONTAL_ALIGNMENT_CENTER, 220)
	c.draw_rect(Rect2(530, 196, 120, 30), Color(CYAN, 0.15))
	_text(c, Vector2(530, 220), "AWD", 22, CYAN, HORIZONTAL_ALIGNMENT_CENTER, 120)


func _draw_centre(c: Control) -> void:
	_bg(c, "SURFACE")
	# Gravel icon.
	c.draw_rect(Rect2(24, 60, 92, 92), Color(AMBER, 0.15))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for k in 22:
		c.draw_circle(Vector2(36 + rng.randf() * 68, 72 + rng.randf() * 68), 3.0 + rng.randf() * 4.0, AMBER)
	_text(c, Vector2(134, 92), surface_name, 30, AMBER)
	_text(c, Vector2(134, 136), "GRIP %d%%" % roundi(grip * 100.0), 26, Color(AMBER, 0.75))
	c.draw_line(Vector2(20, 176), Vector2(c.size.x - 20, 176), Color(LAVENDER, 0.3), 2.0)
	_text(c, Vector2(24, 222), "▶ " + next_stop, 26, CYAN)
	_text(c, Vector2(c.size.x - 150, 222), "%.1f km" % next_stop_km, 26, CYAN, HORIZONTAL_ALIGNMENT_RIGHT, 126)


func _health_col(h: float) -> Color:
	if h > 0.85:
		return CYAN
	if h > 0.5:
		return AMBER
	return RED


func _draw_condition(c: Control) -> void:
	_bg(c, "CONDITION")
	# Top-down rover: hull, cabin, four tyres coloured by wear.
	var o := Vector2(150, 160)
	c.draw_rect(Rect2(o + Vector2(-46, -92), Vector2(92, 184)), Color(_health_col(chassis), 0.25))
	c.draw_rect(Rect2(o + Vector2(-46, -92), Vector2(92, 184)), _health_col(chassis), false, 3.0)
	c.draw_rect(Rect2(o + Vector2(-34, -50), Vector2(68, 70)), Color(LAVENDER, 0.45))
	c.draw_rect(Rect2(o + Vector2(-20, 40), Vector2(40, 36)), Color(_health_col(engine), 0.6))
	var worn := [tires + 0.1, tires - 0.08, tires + 0.05, tires - 0.12]
	var spots := [Vector2(-62, -70), Vector2(62, -70), Vector2(-62, 66), Vector2(62, 66)]
	for k in 4:
		var col := _health_col(worn[k])
		c.draw_rect(Rect2(o + spots[k] - Vector2(13, 26), Vector2(26, 52)), col)
	# Readouts.
	var rows := [["TIRES", tires], ["CHASSIS", chassis], ["ENGINE", engine]]
	for k in rows.size():
		var y := 104 + k * 54
		var h: float = rows[k][1]
		_text(c, Vector2(290, y), rows[k][0], 24, Color(LAVENDER, 0.85))
		_text(c, Vector2(420, y), "%d%%" % roundi(h * 100.0), 28, _health_col(h), HORIZONTAL_ALIGNMENT_RIGHT, 110)
		c.draw_rect(Rect2(290, y + 10, 240, 6), Color(LAVENDER, 0.15))
		c.draw_rect(Rect2(290, y + 10, 240 * h, 6), _health_col(h))
	_text(c, Vector2(290, 282), "FOOD 3   KITS 2", 22, Color(CYAN, 0.8))


# --- switches, wheel, overhead, hood --------------------------------------

func _toggle(parent: Node3D, pos: Vector3, cap: Color, lit: bool) -> void:
	_box(parent, Vector3(0.034, 0.03, 0.012), pos, _metal)
	var stem := _cyl(parent, 0.005, 0.03, pos + Vector3(0, 0.006, 0.018), _metal, Basis(Vector3.RIGHT, deg_to_rad(70.0)), 8)
	stem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.albedo_color = cap.darkened(0.3)
	m.emission_enabled = lit
	m.emission = cap
	m.emission_energy_multiplier = 1.6
	_box(parent, Vector3(0.016, 0.012, 0.012), pos + Vector3(0, 0.022, 0.03), m)


func _button(parent: Node3D, pos: Vector3, col: Color, lit: bool) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = col.darkened(0.55)
	m.emission_enabled = lit
	m.emission = col
	m.emission_energy_multiplier = 2.0
	_box(parent, Vector3(0.028, 0.02, 0.012), pos + Vector3(0, 0, 0.004), m)
	_box(parent, Vector3(0.036, 0.028, 0.006), pos, _rubber)


func _build_controls() -> void:
	# Row of toggles above the centre screen.
	var c := _facing(Vector3(-0.1, 1.53, 1.0))
	_box(c, Vector3(0.4, 0.07, 0.05), Vector3(0, 0, -0.03), _paint)
	var caps := [RED, AMBER, AMBER, CYAN, RED]
	for k in caps.size():
		_button(c, Vector3(-0.14 + k * 0.07, 0, 0.0), caps[k], k != 2)
	# Switch bank below the centre screen.
	var s := _facing(Vector3(-0.1, 1.2, 0.84), 22.0)
	_box(s, Vector3(0.38, 0.17, 0.06), Vector3(0, 0, -0.035), _plastic)
	var row1 := [AMBER, AMBER, CYAN, CYAN, LAVENDER]
	for k in row1.size():
		_toggle(s, Vector3(-0.14 + k * 0.07, 0.035, 0), row1[k], k < 3)
	for k in 4:
		_button(s, Vector3(-0.11 + k * 0.075, -0.045, 0), [CYAN, AMBER, RED, CYAN][k], k == 0)
	# Under the driver pod: drive mode and wiper switches.
	var dsw := _facing(Vector3(0.45, 1.24, 0.84), 15.0)
	_box(dsw, Vector3(0.44, 0.08, 0.05), Vector3(0, 0, -0.03), _plastic)
	for k in 6:
		_button(dsw, Vector3(-0.17 + k * 0.068, 0, 0), [AMBER, AMBER, CYAN, CYAN, LAVENDER, RED][k], k in [0, 2, 4])
	# Passenger side: arm / drone controls under the condition screen.
	var p := _facing(Vector3(-0.54, 1.22, 0.84), 15.0)
	_box(p, Vector3(0.42, 0.09, 0.05), Vector3(0, 0, -0.03), _plastic)
	for k in 5:
		_toggle(p, Vector3(-0.16 + k * 0.08, -0.01, 0), [CYAN, CYAN, AMBER, LAVENDER, RED][k], k < 2)
	# Glovebox handle.
	_box(self, Vector3(0.32, 0.03, 0.04), Vector3(-0.58, 1.08, 0.83), _metal)


func _build_wheel() -> void:
	var hub := EYE + Vector3(0, -0.42, 0.33)
	var to_eye := (EYE - hub).normalized()
	var b := Basis.looking_at(-to_eye, Vector3.UP)
	var w := Node3D.new()
	w.transform = Transform3D(b, hub)
	add_child(w)
	var t := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.165
	tm.outer_radius = 0.2
	tm.rings = 48
	tm.ring_segments = 14
	t.mesh = tm
	t.material_override = _rubber
	t.basis = Basis(Vector3.RIGHT, PI / 2.0)
	w.add_child(t)
	_cyl(w, 0.055, 0.06, Vector3.ZERO, _plastic, Basis(Vector3.RIGHT, PI / 2.0), 24)
	for a in [0.0, PI, -PI / 2.0]:
		var sb := Basis(Vector3.BACK, a)
		_box(w, Vector3(0.15, 0.035, 0.02), sb * Vector3(0.1, 0, 0), _plastic, sb)
	# Column into the dash.
	var col_end := Vector3(0.45, 1.12, 0.86)
	var mid := (hub + col_end) / 2.0
	var dir := (col_end - hub).normalized()
	var cb := Basis(Vector3.RIGHT, dir, Vector3.RIGHT.cross(dir).normalized())
	_cyl(self, 0.05, hub.distance_to(col_end), mid, _plastic, cb)


func _build_overhead() -> void:
	# Overhead console: a strip of switches and a small red warning lamp.
	var o := Node3D.new()
	o.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-60.0)), Vector3(0.1, 1.99, 0.6))
	add_child(o)
	_box(o, Vector3(1.1, 0.16, 0.06), Vector3(0, 0, -0.03), _paint)
	for k in 8:
		_button(o, Vector3(-0.42 + k * 0.12, 0.02, 0), [AMBER, CYAN][k % 2], k % 3 == 0)
	_box(o, Vector3(0.26, 0.06, 0.012), Vector3(0.3, -0.04, 0.004), _metal)
	# Cabin lamp (dim, unlit).
	_box(self, Vector3(0.22, 0.02, 0.1), Vector3(0.0, 2.03, 0.0), _metal)


func _build_hood() -> void:
	# The rover's white hood with its purple stripe, sloping away under the glass.
	var b := Basis(Vector3.RIGHT, deg_to_rad(7.0))
	_box(self, Vector3(2.1, 0.12, 1.5), Vector3(0, 1.28, 1.95), _hood, b)
	_box(self, Vector3(0.5, 0.125, 1.5), Vector3(0.0, 1.285, 1.95), _stripe, b)
	# Sensor hump and two air scoops.
	_box(self, Vector3(0.36, 0.1, 0.4), Vector3(0, 1.35, 1.55), _hood, b)
	_box(self, Vector3(0.2, 0.03, 0.18), Vector3(0, 1.41, 1.53), _rubber, b)
	for x in [0.6, -0.6]:
		_box(self, Vector3(0.32, 0.05, 0.28), Vector3(x, 1.35, 1.7), _paint, b)
	# Cowl between hood and glass, with washer jets.
	_box(self, Vector3(2.0, 0.06, 0.14), Vector3(0, 1.38, 1.24), _plastic)
	for x in [0.35, -0.35]:
		_box(self, Vector3(0.03, 0.025, 0.04), Vector3(x, 1.42, 1.28), _metal)


func _build_lights() -> void:
	# Screens light the dash and the driver a little.
	for spec in [[Vector3(0.45, 1.5, 0.82), AMBER, 0.08], [Vector3(-0.1, 1.39, 0.8), AMBER, 0.12], [Vector3(-0.58, 1.43, 0.82), CYAN, 0.15]]:
		var l := OmniLight3D.new()
		l.position = spec[0]
		l.light_color = spec[1]
		l.light_energy = spec[2]
		l.omni_range = 0.9
		l.shadow_enabled = false
		add_child(l)
	# Soft fill standing in for light bouncing in through the glass.
	var fill := OmniLight3D.new()
	fill.position = Vector3(0.0, 1.85, 0.6)
	fill.light_color = Color(0.82, 0.8, 0.88)
	fill.light_energy = 0.35
	fill.omni_range = 2.2
	add_child(fill)
