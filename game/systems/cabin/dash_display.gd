class_name DashDisplay
extends Control
## One of the cabin's three dash screens, drawn into a SubViewport that RoverCabin
## shows on the screen's quad. RoverCabin fills `data` with live values a few times a
## second and calls queue_redraw(). The screens take over from the floating HUD.
##
## DRIVER     fuel bar, litres and range, speed, drive mode
## CENTRE     what the tires are on, grip and slip, the next stop and where it is
## CONDITION  a top-down rover coloured by tire / chassis / engine health, supplies, and on
##            a run the flare in the rack and the salvage carried

enum Kind { DRIVER, CENTRE, CONDITION }

const AMBER := Color("f4a259")
const CYAN := Color("7fd8f0")
const LAVENDER := Color("b98cff")
const RED := Color("ff5a4e")
const SCREEN_BG := Color("120d18")

@export var kind := Kind.DRIVER

## Filled by RoverCabin. Missing keys draw as blanks.
var data := {}
## Seconds since start, for blinking warnings.
var clock := 0.0


func _draw() -> void:
	match kind:
		Kind.DRIVER:
			_draw_driver()
		Kind.CENTRE:
			_draw_centre()
		Kind.CONDITION:
			_draw_condition()


func _blink(period := 0.8) -> bool:
	return fmod(clock, period) < period * 0.55


func _text(pos: Vector2, s: String, font_size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	draw_string(ThemeDB.fallback_font, pos, s, align, width, font_size, col)


func _bg(title := "", title_col := LAVENDER) -> void:
	draw_rect(Rect2(Vector2.ZERO, size), SCREEN_BG)
	# Scanlines for a rugged, low-tech display.
	for y in range(0, int(size.y), 4):
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(1, 1, 1, 0.025))
	draw_rect(Rect2(Vector2(6, 6), size - Vector2(12, 12)), Color(LAVENDER, 0.25), false, 2.0)
	if title != "":
		_text(Vector2(20, 38), title, 22, Color(title_col, 0.9))


func _draw_driver() -> void:
	_bg()
	var frac: float = data.get("fuel_fraction", 0.0)
	var low: bool = data.get("fuel_low", false)
	var fuel_col := AMBER
	if low:
		fuel_col = RED if _blink() else RED.darkened(0.45)
	_text(Vector2(26, 52), "FUEL", 30, fuel_col)
	var range_km: float = data.get("range_km", 0.0)
	var short: bool = data.get("range_short", false)
	_text(Vector2(130, 52), "RANGE ~%.1f km" % range_km, 22, RED if short else Color(AMBER, 0.75))
	var segs := 20
	for k in segs:
		var x := 26.0 + k * 21.0
		var on := float(k) / segs < frac
		var col := AMBER if on else Color(AMBER, 0.12)
		if on and (k < 3 or low):
			col = RED
		draw_rect(Rect2(x, 72, 16, 54), col)
	_text(Vector2(26, 186), "%d%%" % roundi(frac * 100.0), 40, fuel_col)
	_text(Vector2(130, 186), "%.1f / %d L" % [data.get("litres", 0.0), roundi(data.get("capacity", 0.0))], 24, Color(AMBER, 0.75))
	_text(Vector2(26, 222), "E", 20, Color(AMBER, 0.6))
	_text(Vector2(426, 222), "F", 20, Color(AMBER, 0.6))
	draw_line(Vector2(470, 20), Vector2(470, 220), Color(LAVENDER, 0.3), 2.0)
	_text(Vector2(480, 140), str(data.get("speed_kmh", 0)), 104, CYAN, HORIZONTAL_ALIGNMENT_CENTER, 220)
	_text(Vector2(480, 182), "km/h", 28, Color(CYAN, 0.75), HORIZONTAL_ALIGNMENT_CENTER, 220)
	var mode: String = data.get("drive_mode", "AWD")
	draw_rect(Rect2(530, 196, 120, 30), Color(CYAN, 0.15))
	_text(Vector2(530, 220), mode, 22, CYAN, HORIZONTAL_ALIGNMENT_CENTER, 120)
	if not data.get("engine_running", true):
		draw_rect(Rect2(490, 26, 200, 34), Color(RED, 0.25))
		_text(Vector2(490, 52), "ENGINE OFF", 24, RED, HORIZONTAL_ALIGNMENT_CENTER, 200)


func _draw_surface_icon(rect: Rect2, surface_kind: int, col: Color) -> void:
	draw_rect(rect, Color(col, 0.15))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	match surface_kind:
		SurfaceType.Kind.PAVED:
			# Lane markings.
			for k in 3:
				draw_rect(Rect2(rect.position + Vector2(rect.size.x * 0.46, 8 + k * 30), Vector2(8, 18)), col)
			draw_line(rect.position + Vector2(10, 4), rect.position + Vector2(10, rect.size.y - 4), col, 3.0)
			draw_line(rect.position + Vector2(rect.size.x - 10, 4), rect.end - Vector2(10, 4), col, 3.0)
		SurfaceType.Kind.ICE:
			# A frost crystal.
			var c := rect.get_center()
			for k in 6:
				var a := k * PI / 3.0
				var d := Vector2(cos(a), sin(a))
				draw_line(c, c + d * 38.0, col, 3.0)
				draw_line(c + d * 22.0, c + d * 22.0 + d.rotated(0.7) * 12.0, col, 2.0)
				draw_line(c + d * 22.0, c + d * 22.0 + d.rotated(-0.7) * 12.0, col, 2.0)
		_:
			# Loose gravel.
			for k in 22:
				draw_circle(rect.position + Vector2(12 + rng.randf() * (rect.size.x - 24), 12 + rng.randf() * (rect.size.y - 24)),
					3.0 + rng.randf() * 4.0, col)


func _draw_centre() -> void:
	_bg("SURFACE")
	var col: Color = data.get("surface_color", AMBER)
	var warn: String = data.get("slip", "")
	if warn != "" and not _blink(0.6):
		col = col.darkened(0.5)
	_draw_surface_icon(Rect2(24, 60, 92, 92), data.get("surface_kind", SurfaceType.Kind.LOOSE), col)
	_text(Vector2(134, 92), data.get("surface_name", "—"), 30, col)
	var grip: float = data.get("grip", 1.0)
	_text(Vector2(134, 128), "GRIP %d%%" % roundi(grip * 100.0), 26, Color(col, 0.8))
	if warn != "":
		_text(Vector2(134, 160), warn, 22, RED)
	draw_line(Vector2(20, 176), Vector2(size.x - 20, 176), Color(LAVENDER, 0.3), 2.0)
	var stop: String = data.get("next_stop", "")
	if stop == "":
		_text(Vector2(24, 222), "NO ROUTE", 24, Color(CYAN, 0.5))
		return
	var stop_col := RED if data.get("range_short", false) else CYAN
	# An arrow pointing where the stop is, relative to the nose.
	var c := Vector2(40, 210)
	var a: float = data.get("next_stop_bearing", 0.0)
	var d := Vector2(-sin(a), -cos(a))
	var side := Vector2(-d.y, d.x)
	draw_colored_polygon(PackedVector2Array([c + d * 16.0, c - d * 10.0 + side * 10.0, c - d * 4.0, c - d * 10.0 - side * 10.0]), stop_col)
	_text(Vector2(66, 222), stop.to_upper(), 24, stop_col)
	_text(Vector2(size.x - 150, 222), "%.1f km" % data.get("next_stop_km", 0.0), 26, stop_col, HORIZONTAL_ALIGNMENT_RIGHT, 126)


func _health_col(h: float) -> Color:
	if h > 0.85:
		return CYAN
	if h > 0.5:
		return AMBER
	return RED


func _draw_condition() -> void:
	_bg("CONDITION")
	var tires: float = data.get("tires", 1.0)
	var chassis: float = data.get("chassis", 1.0)
	var engine: float = data.get("engine", 1.0)
	# Top-down rover: hull, cabin, engine bay, four tyres coloured by wear.
	var o := Vector2(150, 160)
	draw_rect(Rect2(o + Vector2(-46, -92), Vector2(92, 184)), Color(_health_col(chassis), 0.25))
	draw_rect(Rect2(o + Vector2(-46, -92), Vector2(92, 184)), _health_col(chassis), false, 3.0)
	draw_rect(Rect2(o + Vector2(-34, -50), Vector2(68, 70)), Color(LAVENDER, 0.45))
	draw_rect(Rect2(o + Vector2(-20, 40), Vector2(40, 36)), Color(_health_col(engine), 0.6))
	var spots := [Vector2(-62, -70), Vector2(62, -70), Vector2(-62, 66), Vector2(62, 66)]
	for k in 4:
		var col := _health_col(tires)
		if tires < 0.5 and not _blink():
			col = col.darkened(0.5)
		draw_rect(Rect2(o + spots[k] - Vector2(13, 26), Vector2(26, 52)), col)
	if data.get("leak", false):
		var lc := RED if _blink() else RED.darkened(0.5)
		draw_circle(o + Vector2(0, 92), 10.0, lc)
		_text(Vector2(60, 290), "FUEL LEAK", 22, lc)
	var rows := [["TIRES", tires], ["CHASSIS", chassis], ["ENGINE", engine]]
	for k in rows.size():
		var y := 104 + k * 54
		var h: float = rows[k][1]
		_text(Vector2(290, y), rows[k][0], 24, Color(LAVENDER, 0.85))
		_text(Vector2(420, y), "%d%%" % roundi(h * 100.0), 28, _health_col(h), HORIZONTAL_ALIGNMENT_RIGHT, 110)
		draw_rect(Rect2(290, y + 10, 240, 6), Color(LAVENDER, 0.15))
		draw_rect(Rect2(290, y + 10, 240 * h, 6), _health_col(h))
	if data.has("flares"):
		var ready: bool = data.flares > 0
		_text(Vector2(290, 60), "FLARE %s" % ("READY" if ready else "NONE"), 22, RED if ready else Color(LAVENDER, 0.45))
		_text(Vector2(430, 60), "SALV %d" % data.get("salvage", 0), 22, Color(CYAN, 0.8), HORIZONTAL_ALIGNMENT_RIGHT, 100)
	if data.has("rations"):
		var fed := "" if data.get("fed", true) else "  HUNGRY"
		_text(Vector2(290, 282), "FOOD %d   KITS %d%s" % [data.rations, data.get("kits", 0), fed], 22,
			Color(CYAN, 0.8) if fed == "" else AMBER)
