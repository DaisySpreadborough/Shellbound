class_name TowerMarks
extends RefCounted
## The stencilled marks that tell the towers apart: one simple symbol a tower, painted on
## its ramp gate, printed by it on the shelter chart, and sprayed on the manifest crates
## outside shelters (each stack names the true tower and one other). Symbols, not words,
## so they read as part of the world. Drawn into textures in code, once, on first use.

const COUNT := 8
const SIZE := 128

static var _textures := {}


## A mark as a white-on-clear texture (tint it with the material or modulate).
static func texture(mark: int) -> ImageTexture:
	if _textures.has(mark):
		return _textures[mark]
	var img := Image.create(SIZE, SIZE, true, Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			# -1..1, y up.
			var p := Vector2((x + 0.5) / SIZE * 2.0 - 1.0, 1.0 - (y + 0.5) / SIZE * 2.0)
			var d := distance(mark, p)
			var a := clampf(0.5 - d * SIZE * 0.5, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_textures[mark] = tex
	return tex


## A material that paints the mark onto a surface (a QuadMesh facing +Z), worn a little.
static func paint(mark: int, colour: Color, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = texture(mark)
	m.albedo_color = colour
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.5
	m.roughness = 0.8
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = colour
		m.emission_energy_multiplier = glow
		m.emission_texture = texture(mark)
	return m


## A flat quad showing a mark, `size` metres across, facing +Z.
static func plate(mark: int, size: float, colour: Color, glow := 0.0) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = paint(mark, colour, glow)
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Signed distance (in the -1..1 square) to the stroke of a mark: under 0 is paint.
static func distance(mark: int, p: Vector2) -> float:
	var w := 0.1  # stroke half-width
	match mark % COUNT:
		0:  # ring
			return absf(p.length() - 0.62) - w
		1:  # triangle, point up
			return absf(_triangle(p, 0.72)) - w
		2:  # square with a dot in it
			return minf(absf(_box(p, Vector2(0.62, 0.62))) - w, p.length() - 0.18)
		3:  # plus
			return minf(_box(p, Vector2(0.72, w)), _box(p, Vector2(w, 0.72)))
		4:  # three bars
			var d := INF
			for y: float in [-0.5, 0.0, 0.5]:
				d = minf(d, _box(p - Vector2(0.0, y), Vector2(0.7, w * 0.9)))
			return d
		5:  # diamond
			return absf(absf(p.x) + absf(p.y) - 0.72) * 0.7071 - w
		6:  # two chevrons, pointing up
			var d := INF
			for y: float in [-0.35, 0.25]:
				var q := Vector2(absf(p.x), p.y - y)
				d = minf(d, _segment(q, Vector2(0.0, 0.32), Vector2(0.62, -0.18)) - w)
			return d
		_:  # ring split by a bar
			return minf(absf(p.length() - 0.62) - w, _box(p, Vector2(0.82, w)))
	return 1.0


## Draws a mark on a CanvasItem (the chart), centred at `at`, `size` px across.
static func draw(canvas: CanvasItem, mark: int, at: Vector2, size: float, colour: Color) -> void:
	canvas.draw_texture_rect(texture(mark), Rect2(at - Vector2(size, size) * 0.5, Vector2(size, size)), false, colour)


static func _box(p: Vector2, half: Vector2) -> float:
	var d := p.abs() - half
	return Vector2(maxf(d.x, 0.0), maxf(d.y, 0.0)).length() + minf(maxf(d.x, d.y), 0.0)


static func _segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Signed distance to an equilateral triangle of circumradius r, point up.
static func _triangle(p: Vector2, r: float) -> float:
	var k := sqrt(3.0)
	var q := Vector2(absf(p.x), p.y + r * 0.25)
	var s := r * 0.75 * k / 2.0 * 2.0 / k
	q.x -= s
	q.y += s / k
	if q.x + k * q.y > 0.0:
		q = Vector2(q.x - k * q.y, -k * q.x - q.y) / 2.0
	q.x -= clampf(q.x, -2.0 * s, 0.0)
	return -q.length() * signf(q.y)
