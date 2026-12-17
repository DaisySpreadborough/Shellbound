class_name DroneFeed
extends CanvasLayer
## Makes the drone's view look like a camcorder video feed while it flies: a full-screen
## video filter (drone_feed.gdshader) and a viewfinder overlay with a blinking REC light,
## a running timecode, a battery that drains with the flight time, frame corners and a
## centre cross. A burst of static as the feed comes up and as it cuts out.
## Sits below the HUD layer so the HUD stays crisp over it.

const STATIC_IN_S := 0.35
const STATIC_OUT_S := 0.25
const WHITE := Color(0.95, 0.95, 0.92, 0.92)
const RED := Color(1.0, 0.18, 0.15)

var _drone: DroneCamera
var _filter: ColorRect
var _overlay: Control
var _font: Font
var _rec_s := 0.0  # seconds the feed has been up
var _out_s := -1.0  # counts down the static as the feed cuts out


func _ready() -> void:
	layer = 0
	_drone = get_parent() as DroneCamera
	assert(_drone != null, "DroneFeed must be a child of a DroneCamera")
	_filter = ColorRect.new()
	_filter.set_anchors_preset(Control.PRESET_FULL_RECT)
	_filter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://systems/drone/drone_feed.gdshader")
	_filter.material = mat
	add_child(_filter)
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["DejaVu Sans Mono", "Consolas", "Courier New", "monospace"])
	_font = mono
	_drone.launched.connect(_on_launched)
	_drone.landed.connect(_on_landed)
	visible = false


func _on_launched() -> void:
	_rec_s = 0.0
	_out_s = -1.0
	visible = true


func _on_landed() -> void:
	# The cabin camera is current again, so the static would sit over the cabin: cut clean.
	visible = false


## How much static to show now, 0..1.
func static_amount() -> float:
	return clampf(1.0 - _rec_s / STATIC_IN_S, 0.0, 1.0)


func _process(delta: float) -> void:
	if not visible:
		return
	_rec_s += delta
	var s := static_amount()
	if _drone.flying and _drone.time_left < STATIC_OUT_S:
		s = maxf(s, 1.0 - _drone.time_left / STATIC_OUT_S)
	(_filter.material as ShaderMaterial).set_shader_parameter(&"static_amount", s)
	_overlay.queue_redraw()


## Hours:minutes:seconds:frames of the current recording, 30 frames a second.
func timecode() -> String:
	var f := int(_rec_s * 30.0)
	return "%02d:%02d:%02d:%02d" % [f / 108000, (f / 1800) % 60, (f / 30) % 60, f % 30]


func _draw_overlay() -> void:
	var size := _overlay.size
	var u := size.y / 720.0  # scale everything with the screen height
	var fs := int(round(22.0 * u))
	var m := 44.0 * u  # margin to the safe frame
	var c := _overlay

	# Safe-frame corners.
	var arm := 46.0 * u
	var w := maxf(2.0 * u, 1.0)
	for corner in [Vector2(m, m), Vector2(size.x - m, m), Vector2(m, size.y - m), Vector2(size.x - m, size.y - m)]:
		var sx := 1.0 if corner.x < size.x * 0.5 else -1.0
		var sy := 1.0 if corner.y < size.y * 0.5 else -1.0
		c.draw_line(corner, corner + Vector2(arm * sx, 0.0), WHITE, w)
		c.draw_line(corner, corner + Vector2(0.0, arm * sy), WHITE, w)

	# Centre cross.
	var mid := size * 0.5
	var r := 14.0 * u
	c.draw_line(mid - Vector2(r, 0.0), mid - Vector2(r * 0.35, 0.0), WHITE, w)
	c.draw_line(mid + Vector2(r * 0.35, 0.0), mid + Vector2(r, 0.0), WHITE, w)
	c.draw_line(mid - Vector2(0.0, r), mid - Vector2(0.0, r * 0.35), WHITE, w)
	c.draw_line(mid + Vector2(0.0, r * 0.35), mid + Vector2(0.0, r), WHITE, w)

	var top := m + 26.0 * u + fs * 0.4
	# Blinking REC light, top left.
	if fmod(_rec_s, 1.0) < 0.6:
		c.draw_circle(Vector2(m + 30.0 * u, top - fs * 0.35), 9.0 * u, RED)
	c.draw_string(_font, Vector2(m + 48.0 * u, top), "REC", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, WHITE)
	# Timecode, top right.
	var tc := timecode()
	var tw := _font.get_string_size(tc, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	c.draw_string(_font, Vector2(size.x - m - 20.0 * u - tw, top), tc, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, WHITE)

	# Under the timecode: battery, draining with the flight time left.
	var frac := clampf(_drone.time_left / maxf(_drone.tuning.flight_seconds, 0.01), 0.0, 1.0)
	var bh := 18.0 * u
	var bw := 44.0 * u
	var row := top + 34.0 * u
	var bpos := Vector2(size.x - m - 20.0 * u - bw - 4.0 * u, row - bh + 2.0 * u)
	var low := frac < 0.25
	var bcol := RED if low else WHITE
	c.draw_rect(Rect2(bpos, Vector2(bw, bh)), bcol, false, w)
	c.draw_rect(Rect2(bpos + Vector2(bw, bh * 0.3), Vector2(4.0 * u, bh * 0.4)), bcol)
	if not low or fmod(_rec_s, 0.5) < 0.3:
		var bars := ceili(frac * 4.0)
		var gap := 3.0 * u
		var seg := (bw - gap * 5.0) / 4.0
		for i in bars:
			c.draw_rect(Rect2(bpos + Vector2(gap + i * (seg + gap), gap), Vector2(seg, bh - gap * 2.0)), bcol)
	var small := int(fs * 0.8)
	var secs := "%ds" % ceili(_drone.time_left)
	var sw := _font.get_string_size(secs, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
	c.draw_string(_font, Vector2(bpos.x - 10.0 * u - sw, row), secs, HORIZONTAL_ALIGNMENT_LEFT, -1, small, bcol)

	# Under REC: channel and mode. Kept to the top so it never sits on the HUD.
	c.draw_string(_font, Vector2(m + 20.0 * u, row), "CAM 1  SP  AUTO", HORIZONTAL_ALIGNMENT_LEFT, -1, small, WHITE)
	var hint := "V  LAND"
	var hw := _font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
	c.draw_string(_font, Vector2(mid.x - hw * 0.5, size.y - m - 10.0 * u), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, small, Color(WHITE, 0.6))
