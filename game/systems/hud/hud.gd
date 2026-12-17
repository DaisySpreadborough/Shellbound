class_name Hud
extends CanvasLayer
## Cabin readouts (fuel gauge, range estimate, traction lamp, speed, goal distance),
## vehicle messages, the pause menu, and the end-of-run screens. GameFlow decides when
## each shows; the HUD only draws them.
##
## From the driver's seat everything that isn't part of the car is drawn on the
## windscreen instead, as a head-up display (HeadUpDisplay, projected by RoverCabin):
## messages, traction and fuel alerts, the robot arm's menu, the
## soft-key legend, the wheel's status and any standing status line. The flat widgets
## stay for views from outside (the drone) and rovers without a cabin.
##
## Messages read like a car's information system: a short headline, then a detail line,
## passed as "HEADLINE\nDetail." with a Level (information, caution, warning).

signal resume_pressed
signal restart_pressed
signal quit_pressed

const AMBER := Color("f4a259")
const LAVENDER := Color("b98cff")
const SHORT := Color("ff7a59")  ## range will not reach the goal
## How urgent a vehicle message is (the same values as HeadUpDisplay.Level).
enum Level { INFO, CAUTION, WARNING }
## The soft-key legend on the windscreen display: label and input action, in order.
## Each row shows the action's key, or its controller button once a gamepad is in use;
## actions with no controller button drop out of the controller legend.
const LEGEND := [["ARM", &"arm"], ["DRONE", &"drone"], ["WIPERS", &"wipers"], ["LIGHTS", &"headlights"], ["FLARE", &"flare"]]
## Xbox names for Godot's joypad buttons (SDL layout).
const PAD_BUTTONS := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "View", JOY_BUTTON_START: "Menu", JOY_BUTTON_LEFT_STICK: "LS", JOY_BUTTON_RIGHT_STICK: "RS",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_DPAD_UP: "D-pad ↑", JOY_BUTTON_DPAD_DOWN: "D-pad ↓", JOY_BUTTON_DPAD_LEFT: "D-pad ←", JOY_BUTTON_DPAD_RIGHT: "D-pad →",
}

@export var rover: Rover

@onready var _gauge: FuelGauge = %FuelGauge
@onready var _litres: Label = %Litres
@onready var _range: Label = %Range
@onready var _surface: Label = %Surface
@onready var _speed: Label = %Speed
@onready var _goal_label: Label = %Goal
@onready var _prompt: Control = %Prompt
@onready var _prompt_text: Label = %PromptText
@onready var _game_over: Control = %GameOver
@onready var _end_title: Label = %Title
@onready var _game_over_detail: Label = %GameOverDetail
@onready var _end_hint: Label = %Hint
@onready var _pause: Control = %Pause
@onready var _wheel: Label = %WheelStatus

var _fuel: FuelTank
## What the goal readout points at: a GoalZone, a Shelter, anything with a `label`.
var _goal: Node3D
var _condition: RoverCondition
var _cargo: Cargo
var _drone: DroneCamera
var _upkeep: Label  # tires / chassis / engine
var _supplies: Label  # food, kits
var _drone_label: Label
var arm_panel: ArmPanel
## The rover's cabin, when it has dash screens: they take over the readouts in the cabin view.
var _cabin: RoverCabin
var _blink_time := 0.0
var _prompt_left := 0.0
var _prompt_level: int = Level.INFO
## The windscreen display: its picture and the viewport it's drawn in.
var _head_up: HeadUpDisplay
var _head_up_port: SubViewport
## A standing line (heater off, cabin temperature...) set by other systems; "" for none.
var _status_text := ""
var _status_color := AMBER
var _wheel_on := false
## True since the last input came from a gamepad (not a keyboard, mouse or racing wheel).
var using_pad := false
var _wheel_text := ""
var _wheel_attention := false


func _ready() -> void:
	add_to_group(&"hud")
	_game_over.hide()
	_pause.hide()
	_prompt.hide()
	%Resume.pressed.connect(resume_pressed.emit)
	%Restart.pressed.connect(restart_pressed.emit)
	%Quit.pressed.connect(quit_pressed.emit)
	if rover:
		bind(rover)
	var wheels := get_node_or_null(^"/root/WheelManager")
	if wheels:
		wheels.wheel_changed.connect(_on_wheel_changed)
	_on_wheel_changed()


func bind(target: Rover) -> void:
	rover = target
	_fuel = rover.get_node("FuelTank") as FuelTank
	_gauge.low_fraction = _fuel.tuning.low_fraction
	_fuel.changed.connect(_on_fuel_changed)
	_on_fuel_changed(_fuel.litres, _fuel.tuning.capacity_l)
	_condition = rover.get_node_or_null(^"RoverCondition")
	_cargo = rover.get_node_or_null(^"Cargo")
	_drone = rover.get_node_or_null(^"DroneCamera")
	_cabin = rover.find_child("Cabin", true, false) as RoverCabin
	_build_upkeep_panel()
	_build_head_up.call_deferred()
	var arm := rover.get_node_or_null(^"RobotArm") as RobotArm
	if arm and arm_panel == null:
		arm_panel = ArmPanel.new()
		arm_panel.name = "ArmPanel"
		add_child(arm_panel)
		arm_panel.setup(arm)
		arm_panel.message.connect(show_prompt.bind(5.0))
	if _drone:
		_drone.refused.connect(show_prompt.bind(4.0, Level.CAUTION))
	if _condition:
		_condition.damaged.connect(_on_damaged)


## Point the goal readout at a beacon or shelter (null hides it).
func set_goal(goal: Node3D) -> void:
	_goal = goal
	_goal_label.visible = goal != null


## What the goal readout points at (also shown on the cabin's centre screen).
func goal() -> Node3D:
	return _goal if is_instance_valid(_goal) else null


## True while the cabin's dash screens show fuel, speed, surface, goal and condition,
## so the floating readouts step back. They return in the drone view.
func dash_takes_over() -> bool:
	return _cabin != null and is_instance_valid(_cabin) and _cabin.is_showing_dash()


## A vehicle message across the top of the windscreen: "HEADLINE\nDetail.", with how
## long it stays and how urgent it is (Level.INFO, CAUTION or WARNING).
func show_prompt(text: String, seconds := 4.0, level: int = Level.INFO) -> void:
	_prompt_text.text = text
	_prompt_text.add_theme_color_override(&"font_color", _level_screen_color(level))
	_prompt_left = seconds
	_prompt_level = level
	_prompt.modulate.a = 1.0
	_prompt.visible = not dash_takes_over()


## The message showing now (on the glass or on screen), or "".
func prompt_text() -> String:
	return _prompt_text.text if _prompt_left > 0.0 else ""


func prompt_level() -> int:
	return _prompt_level


## A standing status line on the windscreen display (and at the foot of the screen in
## other views). Empty text clears it.
func set_status(text: String, color := AMBER) -> void:
	_status_text = text
	_status_color = color


func status_text() -> String:
	return _status_text


## True while the windscreen display is what shows the HUD's items.
func head_up_showing() -> bool:
	return _head_up != null and dash_takes_over()


## What the windscreen display was last given (see HeadUpDisplay), for tests.
func head_up_data() -> Dictionary:
	return _head_up.data if _head_up else {}


func head_up_viewport() -> SubViewport:
	return _head_up_port


static func _level_screen_color(level: int) -> Color:
	match level:
		Level.CAUTION: return AMBER
		Level.WARNING: return SHORT
	return Color("7fd8f0")


func show_game_over(detail: String, title := "Out of fuel", hint := "Press R or Start to try again") -> void:
	_end_title.text = title
	_end_title.add_theme_color_override(&"font_color", AMBER)
	_game_over_detail.text = detail
	_end_hint.text = hint
	_game_over.show()


func show_win(title: String, detail: String, hint: String) -> void:
	_end_title.text = title
	_end_title.add_theme_color_override(&"font_color", Color("7fd8f0"))
	_game_over_detail.text = detail
	_end_hint.text = hint
	_game_over.show()


func hide_game_over() -> void:
	_game_over.hide()


func show_pause(on: bool) -> void:
	_pause.visible = on
	if on:
		%Resume.grab_focus()


func _process(delta: float) -> void:
	_update_prompt(delta)
	if rover == null:
		return
	_update_upkeep()
	var dash := dash_takes_over()
	$Instruments.visible = not dash
	_speed.visible = not dash
	if _upkeep:
		_upkeep.visible = not dash
	if _supplies:
		_supplies.visible = not dash
	_update_head_up(delta, dash)
	_speed.text = "%d km/h" % roundi(absf(rover.forward_speed) * 3.6)
	var range_m := _fuel.range_m()
	_range.text = "range ~%.1f km" % (range_m / 1000.0)
	_blink_time += delta
	_gauge.warn_blink = _fuel.is_low() and fmod(_blink_time, 0.8) < 0.4

	# Traction lamp: what the tires are on; flashes when grip is poor.
	var s := rover.surface
	if s:
		_surface.text = "● " + s.display_name.to_upper()
		var lamp := s.lamp_color
		var flash := s.grip < 0.5
		# Tires breaking loose: say which way, and flash whatever the surface.
		if rover.locked_wheels > 0:
			_surface.text += "  WHEELS LOCKED"
			flash = true
		elif rover.spinning_wheels > 0:
			_surface.text += "  WHEELSPIN"
			flash = true
		if flash and fmod(_blink_time, 0.6) < 0.3:
			lamp = lamp.darkened(0.5)
		_surface.add_theme_color_override(&"font_color", lamp)

	if _goal and is_instance_valid(_goal):
		var to_goal := _goal.global_position - rover.global_position
		to_goal.y = 0.0
		var dist := to_goal.length()
		var fwd := rover.global_basis.z
		fwd.y = 0.0
		var angle := rad_to_deg(fwd.signed_angle_to(to_goal, Vector3.UP)) if dist > 1.0 else 0.0
		var where := "ahead"
		if absf(angle) > 135.0:
			where = "behind"
		elif angle > 30.0:
			where = "to the left"
		elif angle < -30.0:
			where = "to the right"
		_goal_label.text = "%s %.2f km %s" % [_goal.get(&"label"), dist / 1000.0, where]
		_goal_label.visible = not dash
		# Warn on the range readout when the tank will not reach the goal at this economy.
		var short := range_m < dist
		_range.add_theme_color_override(&"font_color", SHORT if short else AMBER)
		_goal_label.add_theme_color_override(&"font_color", SHORT if short else LAVENDER)


## Tires, chassis and engine health; food and kits; the drone's flight time.
func _update_upkeep() -> void:
	if _upkeep and _condition:
		var parts: PackedStringArray = []
		var worst := 1.0
		for p in RoverCondition.Part.values():
			var h := _condition.health(p)
			var mark := "!" if _condition.is_hurting(p) else ""
			parts.append("%s %d%%%s" % [RoverCondition.PART_NAMES[p].to_upper(), roundi(h * 100.0), mark])
			worst = minf(worst, h)
		var leak := _condition.leak_lps() > 0.0
		_upkeep.text = "  ".join(parts) + ("\nFUEL LEAK" if leak else "")
		var c := LAVENDER
		if worst < 0.5:
			c = AMBER
		if worst < 0.3 or leak:
			c = SHORT if fmod(_blink_time, 0.8) < 0.5 else SHORT.darkened(0.4)
		_upkeep.add_theme_color_override(&"font_color", c)
	if _supplies and _cargo:
		_supplies.text = "FOOD %d · %s   KITS %d   ·   Tab arm · V drone" % [
			_cargo.rations, "fed" if _cargo.fed else "hungry", _cargo.repair_kits]
	if _drone_label and _drone:
		# The drone feed draws its own REC, battery and landing hint.
		_drone_label.visible = _drone.flying and _drone.feed == null
		if _drone.flying:
			_drone_label.text = "DRONE  %d s  (V to land)" % ceili(_drone.time_left)


func _build_upkeep_panel() -> void:
	if _condition == null and _cargo == null:
		return
	var box := VBoxContainer.new()
	box.name = "Upkeep"
	box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	box.offset_left = 26.0
	box.offset_top = -322.0
	box.offset_right = 626.0
	box.offset_bottom = -272.0
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(box)
	_upkeep = Label.new()
	_upkeep.add_theme_font_size_override(&"font_size", 15)
	box.add_child(_upkeep)
	_supplies = Label.new()
	_supplies.add_theme_font_size_override(&"font_size", 13)
	_supplies.add_theme_color_override(&"font_color", Color(1, 1, 1, 0.65))
	box.add_child(_supplies)
	_drone_label = Label.new()
	_drone_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_drone_label.offset_left = -200.0
	_drone_label.offset_right = 200.0
	_drone_label.offset_top = 112.0
	_drone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drone_label.add_theme_font_size_override(&"font_size", 18)
	_drone_label.add_theme_color_override(&"font_color", Color("7fd8f0"))
	_drone_label.hide()
	add_child(_drone_label)


func _on_damaged(part: RoverCondition.Part, health: float) -> void:
	var name: String = RoverCondition.PART_NAMES[part].to_upper()
	var effect := "DAMAGE"
	var hurting := _condition.is_hurting(part)
	if hurting:
		match part:
			RoverCondition.Part.TIRES: effect = "WORN · REDUCED GRIP"
			RoverCondition.Part.CHASSIS: effect = "DAMAGED · FUEL LEAK"
			RoverCondition.Part.ENGINE: effect = "FAULT · REDUCED POWER"
	show_prompt("%s %s %d%%\nRepair with a kit using the robot arm (Tab)." % [name, effect, roundi(health * 100.0)],
		5.0, Level.WARNING if hurting else Level.CAUTION)


func _update_prompt(delta: float) -> void:
	if _prompt_left <= 0.0:
		return
	_prompt_left -= delta
	if _prompt_left <= 0.0:
		_prompt.hide()
	elif _prompt_left < 0.5:
		_prompt.modulate.a = _prompt_left / 0.5


# --- windscreen display ------------------------------------------------------

func _build_head_up() -> void:
	if _cabin == null or not is_instance_valid(_cabin) or _head_up:
		return
	_head_up_port = SubViewport.new()
	_head_up_port.name = "HeadUpView"
	_head_up_port.size = HeadUpDisplay.SIZE
	_head_up_port.transparent_bg = true
	_head_up_port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_head_up = HeadUpDisplay.new()
	_head_up.size = Vector2(HeadUpDisplay.SIZE)
	_head_up_port.add_child(_head_up)
	add_child(_head_up_port)
	if _cabin.attach_head_up(_head_up_port.get_texture()) == null:
		_head_up_port.queue_free()
		_head_up_port = null
		_head_up = null


## In the cabin the flat widgets step back and the windscreen display draws them; outside
## it, the other way round.
func _update_head_up(delta: float, dash: bool) -> void:
	var on := dash and _head_up != null
	if _prompt_left > 0.0:
		_prompt.visible = not on
	if _wheel_on:
		_wheel.visible = not on
	if arm_panel:
		arm_panel.modulate.a = 0.0 if on else 1.0
	if _head_up_port:
		_head_up_port.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	if not on:
		return
	var d := _cabin.screen_data()
	# Speed, the next stop and supplies stay on the dash screens; the glass keeps to
	# messages and alerts.
	for k in ["rations", "speed_kmh", "next_stop", "next_stop_km", "next_stop_bearing"]:
		d.erase(k)
	if _prompt_left > 0.0:
		var parts := _prompt_text.text.split("\n", true, 1)
		d.message = {
			title = parts[0],
			detail = parts[1] if parts.size() > 1 else "",
			level = _prompt_level,
			alpha = clampf(_prompt_left / 0.5, 0.0, 1.0),
		}
	if _status_text != "":
		d.status = {text = _status_text, color = _status_color}
	if arm_panel and arm_panel.visible:
		d.arm = arm_panel.menu_state()
	d.keys = key_legend()
	if d.has("arm"):
		d.arm.hint = ArmPanel.PAD_HINT if using_pad else ArmPanel.HINT
	d.forward_x = _cabin.head_up_forward_u() * HeadUpDisplay.SIZE.x
	if _wheel_on:
		d.wheel = {text = _wheel_text, attention = _wheel_attention}
	_head_up.data = d
	_head_up.clock = _blink_time
	_head_up.queue_redraw()


func _on_fuel_changed(litres: float, capacity: float) -> void:
	_gauge.fraction = litres / capacity if capacity > 0.0 else 0.0
	_litres.text = "%.1f / %d L" % [litres, roundi(capacity)]


## Notice which the driver is using, keyboard or gamepad, for the key legend.
func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed:
		_set_pad(_is_gamepad(event.device))
	elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.5:
		_set_pad(_is_gamepad(event.device))
	elif (event is InputEventKey and event.pressed) or (event is InputEventMouseButton and event.pressed):
		_set_pad(false)


func _set_pad(on: bool) -> void:
	using_pad = on
	if arm_panel:
		arm_panel.set_pad_hints(on)


## A controller with a known gamepad layout; a racing wheel isn't one, so it doesn't
## switch the legend to controller buttons.
static func _is_gamepad(device: int) -> bool:
	return Input.is_joy_known(device) and not Input.get_joy_name(device).to_lower().contains("wheel")


## "ARM  Tab|DRONE  V|...": each legend action's key, or its controller button.
func key_legend() -> String:
	var rows: PackedStringArray = []
	for row in LEGEND:
		var button := _binding(row[1], using_pad)
		if button != "":
			rows.append("%s  %s" % [row[0], button])
	return "|".join(rows)


static func _binding(action: StringName, pad: bool) -> String:
	if not InputMap.has_action(action):
		return ""
	for e in InputMap.action_get_events(action):
		if pad and e is InputEventJoypadButton:
			return PAD_BUTTONS.get(e.button_index, "Button %d" % e.button_index)
		if not pad and e is InputEventKey:
			var code: Key = e.physical_keycode if e.physical_keycode != KEY_NONE else e.keycode
			return OS.get_keycode_string(code)
	return ""


## The steering wheel's status line, wherever it shows ("" with no wheel).
func wheel_status_text() -> String:
	return _wheel_text if _wheel_on else ""


func _on_wheel_changed() -> void:
	var wheels := get_node_or_null(^"/root/WheelManager")
	_wheel_on = wheels != null and wheels.has_wheel()
	if not _wheel_on:
		_wheel.hide()
		return
	_wheel.visible = not head_up_showing()
	var ffb := "Force feedback on" if wheels.has_force_feedback() else "Force feedback unavailable"
	_wheel_attention = not wheels.profile.calibrated
	if wheels.profile.calibrated:
		_wheel_text = "%s connected · %s · F1 Wheel setup" % [wheels.device_name, ffb]
		_wheel.modulate = Color(1, 1, 1, 0.6)
	else:
		_wheel_text = "%s detected · %s · Press F1 to calibrate" % [wheels.device_name, ffb]
		_wheel.modulate = Color.WHITE
	_wheel.text = _wheel_text
