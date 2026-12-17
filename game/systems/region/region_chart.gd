class_name RegionChart
extends Control
## The shelter wall map for a generated region, north up: towers (always, they're on the
## horizon), and the roads, shelters and depots the player has charted. Ground within
## `chart_radius_m` of every shelter visited is charted; depots show once the rover has
## been near them. Each tower carries its mark, and shelters visited show the marks on
## the crates outside them (TowerClues). Remote depots, out between the roads, are marked from the start (the
## reason to leave the road): a ringed fuel drop, with its litres once visited. Salvage
## caches show once seen, and a red cross marks each place the roof crane came down. The seed is printed in the corner so it can be shared. Mouse wheel
## zooms around the rover.

const ROAD_COLOR := Color("b98cff")
const ICE_COLOR := Color("cfe9f5")
const HEAT_COLOR := Color("ff8a3d")
const SHELTER_COLOR := Color("f4a259")
const DEPOT_COLOR := Color("7fd8f0")
const DRY_COLOR := Color("ff7a59")
const TOWER_COLOR := Color("e6e0ee")
const ROVER_COLOR := Color("ffffff")
const REMOTE_COLOR := Color("5ff0ff")
const CACHE_COLOR := Color("e8e2d0")
const LOST_COLOR := Color("ff4a3d")

var world: RegionWorld
## Depot indices seen up close this run.
var seen_depots := {}
## Salvage cache indices seen up close this run.
var seen_caches := {}
## Where the roof crane picked the rover up this run.
var rescues: Array[Vector2] = []
## Debug: mark the true tower.
var reveal_true_tower := false
var chart_radius_m := 9000.0
var zoom := 1.0

var _scale := 1.0
var _center := Vector2.ZERO
var _centres: Array[Vector2] = []


func _ready() -> void:
	custom_minimum_size = Vector2(420, 420)
	clip_contents = true
	resized.connect(queue_redraw)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = minf(zoom * 1.25, 16.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = maxf(zoom / 1.25, 1.0)
		else:
			return
		queue_redraw()
		accept_event()


## Screen point for a map point: north (+z) up, +x to the left (the driver's left facing
## north), as on the route map.
func to_chart(p: Vector2) -> Vector2:
	return size / 2.0 + Vector2(-(p.x - _center.x), -(p.y - _center.y)) * _scale


## True when a map point is near the start or a shelter the player has got out at.
func is_charted(p: Vector2) -> bool:
	if world == null:
		return false
	if _centres.is_empty():
		_find_centres()
	for c in _centres:
		if c.distance_to(p) < chart_radius_m:
			return true
	return false


func _find_centres() -> void:
	_centres = [world.plan.shelters[world.plan.start_shelter].pos]
	for i in world.visited_shelters():
		_centres.append(world.plan.shelters[i].pos)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.06, 0.045, 0.08, 0.95))
	if world == null or world.plan == null:
		return
	var plan := world.plan
	var font := get_theme_default_font()
	var bounds := plan.bounds
	var fit := minf(size.x / bounds.size.x, size.y / bounds.size.y)
	_scale = fit * zoom
	var here := world.rover_map()
	_center = bounds.get_center().lerp(here, clampf((zoom - 1.0) / 1.5, 0.0, 1.0))
	# 5 km grid.
	var grid := Color(1, 1, 1, 0.05)
	var step := 5000.0
	for gx in range(floori(bounds.position.x / step), ceili(bounds.end.x / step) + 1):
		draw_line(to_chart(Vector2(gx * step, bounds.position.y)), to_chart(Vector2(gx * step, bounds.end.y)), grid)
	for gz in range(floori(bounds.position.y / step), ceili(bounds.end.y / step) + 1):
		draw_line(to_chart(Vector2(bounds.position.x, gz * step)), to_chart(Vector2(bounds.end.x, gz * step)), grid)
	# Charted ground, as soft discs.
	var charted := Color(1, 1, 1, 0.035)
	_find_centres()
	for c in _centres:
		draw_circle(to_chart(c), chart_radius_m * _scale, charted)
	# Roads.
	var width := clampf(plan.tuning.road_width_m * _scale, 1.5, 4.0)
	for r in plan.roads:
		var pts: PackedVector2Array = r.points
		if not (is_charted(pts[0]) or is_charted(pts[pts.size() - 1])):
			continue
		var line := PackedVector2Array()
		var stride := maxi(1, int(4.0 / maxf(plan.tuning.road_step_m * _scale, 0.01)))
		for k in range(0, pts.size(), stride):
			line.append(to_chart(pts[k]))
		line.append(to_chart(pts[pts.size() - 1]))
		draw_polyline(line, ROAD_COLOR, width, true)
		if r.ice_from >= 0:
			var ice := PackedVector2Array()
			for k in range(r.ice_from, r.ice_to + 1):
				ice.append(to_chart(pts[k]))
			draw_polyline(ice, ICE_COLOR, width + 1.0, true)
		if r.heat_from >= 0:
			var heat := PackedVector2Array()
			for k in range(r.heat_from, r.heat_to + 1):
				heat.append(to_chart(pts[k]))
			draw_polyline(heat, HEAT_COLOR, width + 1.0, true)
	# Halls on charted ground: freezers and ovens, as their footprints.
	for h in plan.halls:
		if not is_charted(h.centre):
			continue
		var half: Vector2 = h.half
		var corners := PackedVector2Array()
		for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1)]:
			corners.append(to_chart(RegionPlan.hall_to_map(h, c * half)))
		var col := ICE_COLOR if h.kind == RegionPlan.HallKind.FREEZER else HEAT_COLOR
		draw_colored_polygon(corners.slice(0, 4), Color(col, 0.25))
		draw_polyline(corners, col, 1.5, true)
	# Remote depots: always marked.
	for i in plan.depots.size():
		var d: Dictionary = plan.depots[i]
		if not d.get("remote", false):
			continue
		_draw_remote(to_chart(d.pos), d, seen_depots.has(i), font)
	# Roadside depots seen.
	for i: int in seen_depots:
		var d: Dictionary = plan.depots[i]
		if d.get("remote", false):
			continue
		var p := to_chart(d.pos)
		var col := DEPOT_COLOR if d.stock > 0.05 else DRY_COLOR
		draw_polyline(PackedVector2Array([p + Vector2(0, -6), p + Vector2(6, 0), p + Vector2(0, 6), p + Vector2(-6, 0), p + Vector2(0, -6)]), col, 2.0)
		if zoom >= 3.0:
			draw_string(font, p + Vector2(8, 4), "%d L" % roundi(d.stock), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
	# Salvage caches seen: a small crate mark, hollow once emptied.
	for i: int in seen_caches:
		var c: Dictionary = plan.caches[i]
		var p := to_chart(c.pos)
		var full := false
		for crate: Dictionary in c.crates:
			full = full or crate.amount > 0.0
		var col := CACHE_COLOR if full else Color(CACHE_COLOR, 0.35)
		draw_rect(Rect2(p - Vector2(4, 4), Vector2(8, 8)), col, full)
	# Where the crane picked the rover up.
	for r in rescues:
		var p := to_chart(r)
		draw_line(p + Vector2(-5, -5), p + Vector2(5, 5), LOST_COLOR, 2.0)
		draw_line(p + Vector2(-5, 5), p + Vector2(5, -5), LOST_COLOR, 2.0)
	# Shelters.
	var visited := world.visited_shelters()
	for i in plan.shelters.size():
		var s: Dictionary = plan.shelters[i]
		if not is_charted(s.pos):
			continue
		var p := to_chart(s.pos)
		var r := Rect2(p - Vector2(5, 5), Vector2(10, 10))
		if i in visited or i == plan.start_shelter:
			draw_rect(r, SHELTER_COLOR)
		else:
			draw_rect(r, SHELTER_COLOR, false, 1.5)
		if zoom >= 2.0 or i in visited:
			draw_string(font, p + Vector2(8, 4), s.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SHELTER_COLOR)
		# The marks seen on the crates outside a shelter the player has been to.
		if (i in visited or i == plan.start_shelter) and not (s.get("manifest", []) as Array).is_empty():
			var mx := p + Vector2(10, -12)
			for ti: int in s.manifest:
				TowerMarks.draw(self, plan.towers[ti].get("mark", 0), mx, 12.0, Color(1, 1, 1, 0.8))
				mx.x += 14.0
	# Towers: always known, from the horizon.
	for t in plan.towers:
		var p := to_chart(t.pos)
		var dome := maxf(TowerModel.dome_radius(plan.tuning.tower_radius_m) * _scale, 5.0)
		var col := TOWER_COLOR
		if reveal_true_tower and t.is_true:
			col = DEPOT_COLOR
		draw_arc(p, dome, 0.0, TAU, 32, col, 2.0)
		draw_circle(p, maxf(plan.tuning.tower_radius_m * _scale, 2.5), col)
		# Its mark, as stencilled on its gate and on the manifest crates.
		TowerMarks.draw(self, t.get("mark", 0), p + Vector2(dome + 14, 0), 20.0, col)
		draw_string(font, p + Vector2(dome + 28, 5), t.name + ("  (true)" if reveal_true_tower and t.is_true else ""), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, col)
	# The rover.
	var rp := to_chart(here)
	var f := world.rover.global_basis.z
	var dir := Vector2(-f.x, -f.z).normalized()
	var side := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([rp + dir * 10.0, rp - dir * 6.0 + side * 5.0, rp - dir * 3.0, rp - dir * 6.0 - side * 5.0]), ROVER_COLOR)
	# Seed, scale bar, legend, north.
	draw_string(font, Vector2(14, 24), "SEED  %s" % plan.seed_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, SHELTER_COLOR)
	draw_string(font, Vector2(14, 44), "%s · wheel to zoom" % plan.tuning.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.55))
	var bar_m := 1000.0 if _scale * 1000.0 > 40.0 else 5000.0
	var y := size.y - 18.0
	draw_line(Vector2(size.x - 20 - bar_m * _scale, y), Vector2(size.x - 20, y), Color(1, 1, 1, 0.7), 2.0)
	draw_string(font, Vector2(size.x - 20 - bar_m * _scale, y - 6), "%d km" % roundi(bar_m / 1000.0), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.7))
	y = size.y - 126.0
	draw_rect(Rect2(6, y - 14.0, 196, 129), Color(0.06, 0.045, 0.08, 0.9))
	for item in [["road", ROAD_COLOR], ["freezer (ice)", ICE_COLOR], ["oven (heat)", HEAT_COLOR], ["fuel depot", DEPOT_COLOR], ["dry depot", DRY_COLOR]]:
		draw_line(Vector2(14, y), Vector2(34, y), item[1], 4.0)
		draw_string(font, Vector2(42, y + 5), item[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.7))
		y += 17.0
	_draw_drop(Vector2(24, y - 1), 6.0, REMOTE_COLOR, true)
	draw_string(font, Vector2(42, y + 5), "remote fuel (off road)", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.7))
	y += 17.0
	draw_rect(Rect2(20, y - 5, 8, 8), CACHE_COLOR)
	draw_string(font, Vector2(42, y + 5), "salvage", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.7))
	draw_string(font, Vector2(size.x - 30, 26), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.7))
	draw_line(Vector2(size.x - 25, 32), Vector2(size.x - 25, 52), Color(1, 1, 1, 0.7), 2.0)


## A remote depot: a fuel drop inside a ring, filled until it has been drunk dry.
func _draw_remote(p: Vector2, d: Dictionary, seen: bool, font: Font) -> void:
	var empty: bool = d.stock <= 0.05
	var col := DRY_COLOR if empty else REMOTE_COLOR
	draw_circle(p, 11.0, Color(col, 0.16))
	draw_arc(p, 11.0, 0.0, TAU, 24, col, 1.5, true)
	_draw_drop(p, 6.5, col, not empty)
	if seen or zoom >= 3.0:
		var text := "DRY" if empty else ("%d L" % roundi(d.stock) if seen else "FUEL")
		draw_string(font, p + Vector2(14, 4), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)


## A fuel drop shape centred on p.
func _draw_drop(p: Vector2, r: float, col: Color, filled: bool) -> void:
	var pts := PackedVector2Array([p + Vector2(0, -r * 1.5)])
	for k in 13:
		var a := -PI * 0.15 + PI * 1.3 * k / 12.0
		pts.append(p + Vector2(0, r * 0.25) + Vector2(cos(a), sin(a)) * r)
	if filled:
		draw_colored_polygon(pts, col)
	pts.append(pts[0])
	draw_polyline(pts, col, 1.5, true)
