class_name RouteMap
extends Control
## A top-down map of a RoadNetwork's layout, north up: roads, the icy stretch, the collapsed
## stretch, shelters, salvage sites and the rover. Shown on the shelter screen.

const ROAD_COLOR := Color("b98cff")
const ICE_COLOR := Color("cfe9f5")
const BROKEN_COLOR := Color("ff7a59")
const SHELTER_COLOR := Color("f4a259")
const SITE_COLOR := Color("7fd8f0")
const ROVER_COLOR := Color("ffffff")

var network: RoadNetwork
var rover: Rover
## Shelters already visited are drawn filled.
var visited: Array[StringName] = []

var _scale := 1.0
var _center := Vector2.ZERO


func _ready() -> void:
	custom_minimum_size = Vector2(420, 420)
	resized.connect(queue_redraw)


## Screen point for a world position. North (+z) is up; the driver's left when facing north
## is +x, so +x is drawn to the left.
func to_map(world: Vector3) -> Vector2:
	var p := Vector2(-(world.x - _center.x), -(world.z - _center.y))
	return size / 2.0 + p * _scale


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.06, 0.045, 0.08, 0.9))
	if network == null or network.layout == null:
		return
	var layout := network.layout
	var bounds := layout.bounds().grow(120.0)
	_center = bounds.get_center()
	_scale = minf(size.x / bounds.size.x, size.y / bounds.size.y)
	var font := get_theme_default_font()
	var width := maxf(layout.road_width_m * _scale, 4.0)
	# Faint grid, 500 m.
	var grid := Color(1, 1, 1, 0.05)
	for gx in range(int(floor(bounds.position.x / 500.0)), int(ceil(bounds.end.x / 500.0)) + 1):
		var a := to_map(Vector3(gx * 500.0, 0, bounds.position.y))
		var b := to_map(Vector3(gx * 500.0, 0, bounds.end.y))
		draw_line(a, b, grid)
	for gz in range(int(floor(bounds.position.y / 500.0)), int(ceil(bounds.end.y / 500.0)) + 1):
		draw_line(to_map(Vector3(bounds.position.x, 0, gz * 500.0)), to_map(Vector3(bounds.end.x, 0, gz * 500.0)), grid)
	for span in layout.spans:
		var a := to_map(network.stop_position(span.from))
		var b := to_map(network.stop_position(span.to))
		draw_line(a, b, ROAD_COLOR, width, true)
		if span.has_ice():
			draw_line(a.lerp(b, span.ice_from), a.lerp(b, span.ice_to), ICE_COLOR, width, true)
		if span.is_broken():
			var p0 := a.lerp(b, span.broken_from)
			var p1 := a.lerp(b, span.broken_to)
			draw_line(p0, p1, Color(0.06, 0.045, 0.08), width + 2.0)
			draw_dashed_line(p0, p1, BROKEN_COLOR, 3.0, 6.0)
			var mid := (p0 + p1) / 2.0
			draw_line(mid + Vector2(-6, -6), mid + Vector2(6, 6), BROKEN_COLOR, 3.0)
			draw_line(mid + Vector2(-6, 6), mid + Vector2(6, -6), BROKEN_COLOR, 3.0)
	for stop in layout.stops:
		var p := to_map(stop.world_position())
		match stop.kind:
			RouteStop.Kind.SHELTER:
				var r := Rect2(p - Vector2(8, 8), Vector2(16, 16))
				if stop.id in visited:
					draw_rect(r, SHELTER_COLOR)
				else:
					draw_rect(r, SHELTER_COLOR, false, 2.0)
				draw_string(font, p + Vector2(12, 5), stop.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, SHELTER_COLOR)
			RouteStop.Kind.SITE:
				var pts := PackedVector2Array([p + Vector2(0, -9), p + Vector2(9, 0), p + Vector2(0, 9), p + Vector2(-9, 0), p + Vector2(0, -9)])
				draw_polyline(pts, SITE_COLOR, 2.0)
				draw_string(font, p + Vector2(-40, -16), stop.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, SITE_COLOR)
			RouteStop.Kind.JUNCTION:
				draw_circle(p, 4.0, ROAD_COLOR)
	if rover:
		var p := to_map(rover.global_position)
		var f := rover.global_basis.z
		var d := Vector2(-f.x, -f.z).normalized()
		var side := Vector2(-d.y, d.x)
		draw_colored_polygon(PackedVector2Array([p + d * 11.0, p - d * 7.0 + side * 6.0, p - d * 4.0, p - d * 7.0 - side * 6.0]), ROVER_COLOR)
	# Legend and north arrow.
	var y := size.y - 70.0
	for item in [["road", ROAD_COLOR], ["ice", ICE_COLOR], ["road out: go around", BROKEN_COLOR], ["salvage", SITE_COLOR]]:
		draw_line(Vector2(14, y), Vector2(34, y), item[1], 4.0)
		draw_string(font, Vector2(42, y + 5), item[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.7))
		y += 17.0
	draw_string(font, Vector2(size.x - 30, 26), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.7))
	draw_line(Vector2(size.x - 25, 32), Vector2(size.x - 25, 52), Color(1, 1, 1, 0.7), 2.0)
