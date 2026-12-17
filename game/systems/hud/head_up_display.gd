class_name HeadUpDisplay
extends Control
## The windscreen head-up display's picture, drawn into a SubViewport that RoverCabin
## projects onto the inside of the glass (systems/hud/head_up.gdshader). Hud fills `data`
## every frame from the same state its on-screen widgets use; nothing here decides what
## to show. Transparent background: only what's drawn lights up on the glass.
##
## Layout, in the viewport's pixels:
##   top centre     vehicle messages: an icon, a headline and a detail line
##   top left       a standing status line (heater off, cabin temperature, air)
##   right          the robot arm's menu while it's open
##   bottom         speed straight ahead of the driver (data.forward_x), with navigation
##                  to the left and traction / fuel alerts to the right
##   left / right   the steering wheel's status; the soft-key legend (arm menu shut)

enum Level { INFO, CAUTION, WARNING }

const SIZE := Vector2i(1600, 488)
const CYAN := Color("8fe6ff")
const AMBER := Color("ffb45e")
const RED := Color("ff5a4e")
const DIM := Color(0.56, 0.9, 1.0, 0.45)

## Filled by Hud. Missing keys draw nothing.
var data := {}
## Seconds since start, for blinking alerts.
var clock := 0.0


static func level_color(level: int) -> Color:
	match level:
		Level.CAUTION: return AMBER
		Level.WARNING: return RED
	return CYAN


func _blink(period := 0.8) -> bool:
	return fmod(clock, period) < period * 0.6


func _font() -> Font:
	return ThemeDB.fallback_font


## Text with a soft halo, the way a projected image blooms on glass.
func _text(pos: Vector2, s: String, font_size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	var f := _font()
	draw_string_outline(f, pos, s, align, width, font_size, maxi(4, font_size / 6), Color(col, col.a * 0.22))
	draw_string(f, pos, s, align, width, font_size, col)


func _text_width(s: String, font_size: int) -> float:
	return _font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x


func _draw() -> void:
	_draw_message()
	_draw_status()
	_draw_arm()
	_draw_cluster()
	_draw_footer()


# --- messages ----------------------------------------------------------------

func _draw_message() -> void:
	var msg: Dictionary = data.get("message", {})
	if msg.is_empty():
		return
	var alpha: float = msg.get("alpha", 1.0)
	var col := level_color(msg.get("level", Level.INFO))
	col.a *= alpha
	var title: String = msg.get("title", "")
	var detail: String = msg.get("detail", "")
	var w := 1060.0
	var x := (SIZE.x - w) / 2.0
	# A thin frame, open at the sides, like an infotainment card.
	draw_line(Vector2(x, 6), Vector2(x + w, 6), Color(col, col.a * 0.55), 3.0)
	draw_line(Vector2(x, 176), Vector2(x + w, 176), Color(col, col.a * 0.3), 3.0)
	_draw_icon(Vector2(x + 50, 62), msg.get("level", Level.INFO), col)
	_text(Vector2(x + 110, 70), title, 52, col, HORIZONTAL_ALIGNMENT_LEFT, w - 120)
	if detail != "":
		var lines := _wrap(detail, 36, w - 120)
		for k in mini(lines.size(), 2):
			_text(Vector2(x + 110, 118 + k * 42), lines[k], 36, Color(col, col.a * 0.85), HORIZONTAL_ALIGNMENT_LEFT, w - 120)


## Information: a ringed "i". Caution and warning: a triangle with "!".
func _draw_icon(c: Vector2, level: int, col: Color) -> void:
	if level == Level.INFO:
		draw_arc(c, 30, 0, TAU, 40, col, 4.0, true)
		draw_circle(c + Vector2(0, -14), 4.5, col)
		draw_line(c + Vector2(0, -4), c + Vector2(0, 17), col, 6.0)
		return
	if level == Level.WARNING and not _blink(0.6):
		col = Color(col, col.a * 0.45)
	var pts := PackedVector2Array([c + Vector2(0, -34), c + Vector2(34, 26), c + Vector2(-34, 26), c + Vector2(0, -34)])
	draw_polyline(pts, col, 5.0, true)
	draw_line(c + Vector2(0, -14), c + Vector2(0, 8), col, 6.0)
	draw_circle(c + Vector2(0, 17), 4.5, col)


func _wrap(s: String, font_size: int, width: float) -> PackedStringArray:
	var out: PackedStringArray = []
	for para in s.split("\n"):
		var line := ""
		for word in para.split(" "):
			var trial := word if line == "" else line + " " + word
			if _text_width(trial, font_size) > width and line != "":
				out.append(line)
				line = word
			else:
				line = trial
		out.append(line)
	return out


func _draw_status() -> void:
	var st: Dictionary = data.get("status", {})
	if st.is_empty() or str(st.get("text", "")) == "":
		return
	var col: Color = st.get("color", AMBER)
	_text(Vector2(24, 228), st.text, 32, col)


# --- robot arm menu ----------------------------------------------------------

func _draw_arm() -> void:
	var arm: Dictionary = data.get("arm", {})
	if arm.is_empty():
		return
	var x := 1080.0
	var w := 500.0
	var y := 196.0
	draw_line(Vector2(x - 18, y - 6), Vector2(x - 18, SIZE.y - 10), Color(CYAN, 0.35), 3.0)
	_text(Vector2(x, y + 30), arm.get("title", "ROBOT ARM"), 40, AMBER, HORIZONTAL_ALIGNMENT_LEFT, w)
	y += 50.0
	if arm.get("busy", false):
		var p: float = arm.get("progress", 0.0)
		draw_rect(Rect2(x, y + 14, w, 18), Color(CYAN, 0.18))
		draw_rect(Rect2(x, y + 14, w * clampf(p, 0.0, 1.0), 18), CYAN)
		_text(Vector2(x, y + 72), "WORKING  %d%%" % roundi(p * 100.0), 30, Color(CYAN, 0.8))
		return
	var items: Array = arm.get("items", [])
	if items.is_empty():
		_text(Vector2(x, y + 32), "Nothing in reach", 28, DIM)
	# Four rows at a time, scrolled to keep the focused one in view.
	var rows := mini(items.size(), 4)
	var focus := items.map(func(it): return it.get("focused", false)).find(true)
	var first := clampi(focus - 2, 0, items.size() - rows)
	if items.size() > rows:
		_text(Vector2(x + w - 110, y - 22), "%d–%d / %d" % [first + 1, first + rows, items.size()], 22, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 110)
	for k in rows:
		var it: Dictionary = items[first + k]
		var row := Rect2(x - 8, y + k * 44, w + 8, 40)
		var col := CYAN if it.get("enabled", true) else DIM
		if it.get("focused", false):
			draw_rect(row, Color(CYAN, 0.16))
			draw_rect(Rect2(row.position, Vector2(5, row.size.y)), CYAN)
		_text(Vector2(x + 8, y + k * 44 + 30), it.get("text", ""), 30, col, HORIZONTAL_ALIGNMENT_LEFT, w - 12)
	_text(Vector2(x, y + rows * 44 + 32), arm.get("hint", ""), 24, DIM, HORIZONTAL_ALIGNMENT_LEFT, w)


# --- speed, navigation, alerts -----------------------------------------------

func _draw_cluster() -> void:
	if not data.has("speed_kmh"):
		return
	# Speed sits straight ahead of the driver.
	var cx: float = data.get("forward_x", SIZE.x / 2.0)
	_text(Vector2(cx - 150, 432), str(data.speed_kmh), 140, CYAN, HORIZONTAL_ALIGNMENT_CENTER, 300)
	_text(Vector2(cx - 150, 474), "km/h", 34, Color(CYAN, 0.7), HORIZONTAL_ALIGNMENT_CENTER, 300)
	_draw_nav(Vector2(cx - 440, 330))
	_draw_alerts(Vector2(cx + 170, 330))


func _draw_nav(at: Vector2) -> void:
	var stop: String = data.get("next_stop", "")
	if stop == "":
		return
	var col := AMBER if data.get("range_short", false) else CYAN
	# A chevron pointing at the stop, relative to the nose.
	var c := at + Vector2(46, 60)
	var a: float = data.get("next_stop_bearing", 0.0)
	var d := Vector2(-sin(a), -cos(a))
	var side := Vector2(-d.y, d.x)
	var tip := c + d * 38.0
	draw_colored_polygon(PackedVector2Array([tip, c - d * 22.0 + side * 28.0, c - d * 8.0, c - d * 22.0 - side * 28.0]), Color(col, 0.9))
	_text(at + Vector2(106, 66), "%.1f km" % data.get("next_stop_km", 0.0), 50, col)
	_text(at + Vector2(106, 108), stop.to_upper(), 30, Color(col, 0.8), HORIZONTAL_ALIGNMENT_LEFT, 240)
	if data.get("range_short", false):
		_text(at + Vector2(106, 144), "BEYOND RANGE", 26, AMBER)


func _draw_alerts(at: Vector2) -> void:
	var y := at.y + 50.0
	var slip: String = data.get("slip", "")
	var grip: float = data.get("grip", 1.0)
	if slip != "" or grip < 0.5:
		var col := RED if slip != "" else AMBER
		if slip != "" and not _blink(0.5):
			col = Color(col, 0.45)
		_draw_skid_icon(Vector2(at.x + 24, y), col)
		_text(Vector2(at.x + 64, y + 12), slip if slip != "" else "LOW GRIP · %s" % data.get("surface_name", ""), 32, col)
		y += 52.0
	if data.get("fuel_low", false):
		var col := AMBER if _blink() else Color(AMBER, 0.5)
		_draw_pump_icon(Vector2(at.x + 24, y), col)
		_text(Vector2(at.x + 64, y + 12), "LOW FUEL · %.1f km" % data.get("range_km", 0.0), 32, col)


## The skidding-car lamp: a car body with two wavy tracks behind it.
func _draw_skid_icon(c: Vector2, col: Color) -> void:
	draw_rect(Rect2(c + Vector2(-10, -16), Vector2(20, 18)), col, false, 3.0)
	for sx in [-8.0, 8.0]:
		var pts := PackedVector2Array()
		for k in 6:
			pts.append(c + Vector2(sx + sin(k * 1.3) * 3.0, 4 + k * 3.0))
		draw_polyline(pts, col, 2.5, true)


func _draw_pump_icon(c: Vector2, col: Color) -> void:
	draw_rect(Rect2(c + Vector2(-12, -16), Vector2(16, 28)), col, false, 3.0)
	draw_rect(Rect2(c + Vector2(-9, -12), Vector2(10, 8)), col)
	draw_polyline(PackedVector2Array([c + Vector2(4, -10), c + Vector2(12, -6), c + Vector2(12, 8), c + Vector2(8, 10)]), col, 2.5, true)


func _draw_footer() -> void:
	var keys: String = data.get("keys", "")
	# One soft key a row, "ARM  Tab|DRONE  V|...", at the right while the arm menu is shut.
	if keys != "" and data.get("arm", {}).is_empty():
		var rows := keys.split("|", false)
		for k in rows.size():
			var row := rows[k].strip_edges()
			var cut := row.find(" ")
			var name := row if cut < 0 else row.left(cut)
			var key := "" if cut < 0 else row.substr(cut).strip_edges()
			_text(Vector2(SIZE.x - 250, 330 + k * 30), name, 24, DIM)
			_text(Vector2(SIZE.x - 110, 330 + k * 30), key, 24, Color(CYAN, 0.7))
	var wheel: Dictionary = data.get("wheel", {})
	if not wheel.is_empty():
		var col := AMBER if wheel.get("attention", false) else DIM
		_text(Vector2(24, 270), wheel.get("text", ""), 22, col, HORIZONTAL_ALIGNMENT_LEFT, 600)
