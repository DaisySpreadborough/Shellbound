@tool
class_name FuelGauge
extends Control
## Needle fuel gauge, E to F, drawn in code so it scales cleanly.
## Colours follow the systems mockup palette.

const BG := Color("17111f")
const AMBER := Color("f4a259")
const LAVENDER := Color("b98cff")
const DIM := Color(0.73, 0.55, 1.0, 0.25)

const START_ANGLE := deg_to_rad(150.0)
const END_ANGLE := deg_to_rad(390.0)

@export_range(0.0, 1.0) var fraction := 1.0:
	set(value):
		fraction = clampf(value, 0.0, 1.0)
		queue_redraw()
@export_range(0.0, 1.0) var low_fraction := 0.2:
	set(value):
		low_fraction = value
		queue_redraw()
## Flashes the needle while low. Driven by the HUD.
var warn_blink := false:
	set(value):
		warn_blink = value
		queue_redraw()


func _draw() -> void:
	var center := size / 2.0
	var radius := minf(size.x, size.y) * 0.45
	draw_circle(center, radius * 1.08, BG)
	# Scale track, with the low zone marked in amber.
	var low_angle := lerpf(START_ANGLE, END_ANGLE, low_fraction)
	draw_arc(center, radius, low_angle, END_ANGLE, 48, DIM, radius * 0.08, true)
	draw_arc(center, radius, START_ANGLE, low_angle, 16, AMBER.darkened(0.3), radius * 0.08, true)
	# Ticks at E, 1/4, 1/2, 3/4, F.
	for i in 5:
		var a := lerpf(START_ANGLE, END_ANGLE, i / 4.0)
		var dir := Vector2.from_angle(a)
		draw_line(center + dir * radius * 0.78, center + dir * radius * 0.92, LAVENDER, 2.0, true)
	var font := get_theme_default_font()
	var fs := int(radius * 0.22)
	_draw_label(font, fs, "E", center + Vector2.from_angle(START_ANGLE) * radius * 0.58)
	_draw_label(font, fs, "F", center + Vector2.from_angle(END_ANGLE) * radius * 0.58)
	# Needle.
	var low := fraction <= low_fraction
	var needle_color := AMBER if low else LAVENDER
	if low and warn_blink:
		needle_color = AMBER.lightened(0.5)
	var needle_angle := lerpf(START_ANGLE, END_ANGLE, fraction)
	draw_line(center, center + Vector2.from_angle(needle_angle) * radius * 0.85, needle_color, radius * 0.05, true)
	draw_circle(center, radius * 0.08, needle_color)


func _draw_label(font: Font, font_size: int, text: String, at: Vector2) -> void:
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
	draw_string(font, at + Vector2(-text_size.x / 2.0, text_size.y / 3.0), text,
		HORIZONTAL_ALIGNMENT_CENTER, -1, font_size, LAVENDER)
