class_name WheelSetup
extends CanvasLayer
## Wheel setup screen (F1). Walks through centring, full lock both ways, both pedals,
## a handbrake button and a force feedback test, then saves a WheelProfile for this
## wheel. Works for any wheel the game can see. Builds its own UI in code.

enum Step { NO_WHEEL, REST, LEFT, RIGHT, THROTTLE, BRAKE, HANDBRAKE, FORCE_TEST, FINISH }

const BG := Color("17111f")
const AMBER := Color("f4a259")
const LAVENDER := Color("b98cff")
const CYAN := Color("7fd8f0")

var _step := Step.REST
var _draft: WheelProfile
var _rest: PackedFloat32Array = []
var _buttons_at_step_start: Array[bool] = []
var _force_test_time := -1.0

var _title: Label
var _body: Label
var _axes_box: VBoxContainer
var _axis_bars: Array[ProgressBar] = []
var _buttons_label: Label
var _next: Button
var _skip: Button
var _choices: HBoxContainer
var _strength: HSlider
var _strength_row: HBoxContainer
var _was_paused := false
var _old_mouse_mode := Input.MOUSE_MODE_VISIBLE
@onready var _wm: Node = get_node(^"/root/WheelManager")


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build_ui()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"wheel_setup"):
		if visible:
			close()
		else:
			open()
		get_viewport().set_input_as_handled()
	elif visible and event.is_action_pressed(&"ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func open() -> void:
	_was_paused = get_tree().paused
	get_tree().paused = true
	_old_mouse_mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_wm.suspended = true
	_wm.stop_forces()
	visible = true
	if _wm.has_wheel():
		_draft = _wm.profile.duplicate()
		_go(Step.REST)
	else:
		_go(Step.NO_WHEEL)


func close() -> void:
	visible = false
	_wm.stop_forces()
	_wm.suspended = false
	get_tree().paused = _was_paused
	Input.mouse_mode = _old_mouse_mode


func _process(delta: float) -> void:
	if not visible:
		return
	_update_live_readout()
	match _step:
		Step.HANDBRAKE:
			var pressed := _newly_pressed_button()
			if pressed >= 0:
				_draft.handbrake_button = pressed
				_go(Step.FORCE_TEST)
		Step.FORCE_TEST:
			if _force_test_time >= 0.0:
				_force_test_time += delta
				_wm.push_wheel_left(0.5 if _force_test_time < 1.0 else 0.0, _draft)
				if _force_test_time >= 1.0:
					_force_test_time = -1.0
					_show_choices(["It turned left", "It turned right", "It didn't move"])


func _go(step: Step) -> void:
	_step = step
	_next.visible = true
	_next.text = "Next"
	_skip.visible = false
	_skip.text = "Skip"
	_choices.visible = false
	_strength_row.visible = false
	_axes_box.visible = step != Step.NO_WHEEL
	match step:
		Step.NO_WHEEL:
			_title.text = "No wheel found"
			_body.text = "Plug in the wheel, then restart the game so it can take over force feedback.\nOn Windows, a Logitech G27 also needs Logitech Gaming Software installed.\n\nPress Esc or F1 to close."
			_next.visible = false
		Step.REST:
			_title.text = "Wheel setup: %s" % _wm.device_name
			_body.text = "Centre the wheel and take your feet off the pedals, then press Next.\n\nThe bars below show every axis the wheel reports."
		Step.LEFT:
			_body.text = "Turn the wheel all the way to the LEFT and hold it there, then press Next."
		Step.RIGHT:
			_body.text = "Now turn it all the way to the RIGHT and hold it, then press Next."
		Step.THROTTLE:
			_body.text = "Centre the wheel. Press the ACCELERATOR all the way down and hold it, then press Next."
		Step.BRAKE:
			_body.text = "Let go of the accelerator. Press the BRAKE all the way down and hold it, then press Next."
		Step.HANDBRAKE:
			_body.text = "Press the wheel button you want for the HANDBRAKE, or press Skip."
			_next.visible = false
			_skip.visible = true
			_buttons_at_step_start = _button_states()
		Step.FORCE_TEST:
			if not _wm.has_force_feedback():
				_go(Step.FINISH)
				_body.text = _wm.force_feedback_status() + "\n\nThe wheel still works for driving. Press Save."
				return
			_body.text = "Force feedback test. Let go of the wheel and press Test.\nThe game will push the wheel to the left for one second."
			_next.text = "Test"
			_skip.visible = true
		Step.FINISH:
			_body.text = "All set. Adjust the force feedback strength if you like, then press Save."
			_next.text = "Save"
			_strength_row.visible = _wm.has_force_feedback()
			_strength.value = _draft.ffb_strength


func _on_next() -> void:
	match _step:
		Step.REST:
			_rest = _axis_values()
			_go(Step.LEFT)
		Step.LEFT:
			var axis := _most_moved_axis([])
			if axis < 0:
				_body.text = "I couldn't see the wheel move. Turn it fully left and hold it, then press Next."
				return
			_draft.steer_axis = axis
			_draft.steer_left = _wm.raw_axis(axis)
			_go(Step.RIGHT)
		Step.RIGHT:
			_draft.steer_right = _wm.raw_axis(_draft.steer_axis)
			if absf(_draft.steer_right - _draft.steer_left) < 0.5:
				_body.text = "That's too close to the left position. Turn fully RIGHT and hold, then press Next."
				return
			_go(Step.THROTTLE)
		Step.THROTTLE:
			var axis := _most_moved_axis([_draft.steer_axis])
			if axis < 0:
				_body.text = "I couldn't see a pedal move. Press the accelerator fully and hold it, then press Next."
				return
			_draft.throttle_axis = axis
			_draft.throttle_rest = _rest[axis]
			_draft.throttle_full = _wm.raw_axis(axis)
			_go(Step.BRAKE)
		Step.BRAKE:
			var axis := _most_moved_axis([_draft.steer_axis])
			if axis < 0 or (axis == _draft.throttle_axis
					and signf(_wm.raw_axis(axis) - _rest[axis]) == signf(_draft.throttle_full - _draft.throttle_rest)):
				_body.text = "I couldn't tell the brake from the accelerator. Press only the brake, fully, then press Next."
				return
			_draft.brake_axis = axis
			_draft.brake_rest = _rest[axis]
			_draft.brake_full = _wm.raw_axis(axis)
			_go(Step.HANDBRAKE)
		Step.FORCE_TEST:
			_next.visible = false
			_skip.visible = false
			_body.text = "Pushing left..."
			_force_test_time = 0.0
		Step.FINISH:
			_draft.ffb_strength = _strength.value
			_draft.calibrated = true
			var err: int = _wm.save_profile(_draft)
			if err != OK:
				_body.text = "Couldn't save the profile (error %d)." % err
				return
			close()


func _on_skip() -> void:
	match _step:
		Step.HANDBRAKE:
			_draft.handbrake_button = -1
			_go(Step.FORCE_TEST)
		Step.FORCE_TEST:
			_go(Step.FINISH)


func _on_choice(index: int) -> void:
	match index:
		0:
			pass  # correct as is
		1:
			_draft.ffb_invert = not _draft.ffb_invert
		2:
			_body.text = "No force feedback reached the wheel. Check that the wheel's driver software is running (Logitech Gaming Software for a G27) and that no other program is using the wheel."
			_choices.visible = false
			_next.visible = false
			_skip.visible = true
			_skip.text = "Continue"
			return
	_go(Step.FINISH)


func _axis_values() -> PackedFloat32Array:
	var values := PackedFloat32Array()
	for i in _wm.raw_axis_count():
		values.append(_wm.raw_axis(i))
	return values


func _most_moved_axis(exclude: Array) -> int:
	var best := -1
	var best_change := 0.4  # ignore noise and small wobbles
	var now := _axis_values()
	for i in mini(now.size(), _rest.size()):
		if i in exclude:
			continue
		var change := absf(now[i] - _rest[i])
		if change > best_change:
			best_change = change
			best = i
	return best


func _button_states() -> Array[bool]:
	var states: Array[bool] = []
	for i in _wm.raw_button_count():
		states.append(_wm.raw_button(i))
	return states


func _newly_pressed_button() -> int:
	var now := _button_states()
	for i in mini(now.size(), _buttons_at_step_start.size()):
		if now[i] and not _buttons_at_step_start[i]:
			return i
	return -1


func _update_live_readout() -> void:
	var values := _axis_values()
	for i in _axis_bars.size():
		var bar := _axis_bars[i]
		bar.visible = i < values.size()
		if bar.visible:
			bar.value = values[i]
	var pressed: Array[String] = []
	for i in _wm.raw_button_count():
		if _wm.raw_button(i):
			pressed.append(str(i))
	_buttons_label.text = "Buttons held: " + (", ".join(pressed) if not pressed.is_empty() else "none")


func _show_choices(labels: Array) -> void:
	for child in _choices.get_children():
		child.queue_free()
	for i in labels.size():
		var b := Button.new()
		b.text = labels[i]
		b.pressed.connect(_on_choice.bind(i))
		_choices.add_child(b)
	_body.text = "Which way did the wheel turn?"
	_choices.visible = true


func _build_ui() -> void:
	var shade := ColorRect.new()
	shade.color = Color(BG, 0.85)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(640, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = BG
	style.border_color = LAVENDER
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	panel.add_child(column)

	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 28)
	_title.add_theme_color_override("font_color", AMBER)
	column.add_child(_title)

	_body = Label.new()
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_theme_color_override("font_color", LAVENDER)
	column.add_child(_body)

	_axes_box = VBoxContainer.new()
	column.add_child(_axes_box)
	for i in 8:
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = "Axis %d" % i
		label.custom_minimum_size.x = 70
		label.add_theme_color_override("font_color", CYAN)
		row.add_child(label)
		var bar := ProgressBar.new()
		bar.min_value = -1.0
		bar.max_value = 1.0
		bar.step = 0.001
		bar.show_percentage = false
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.custom_minimum_size.y = 14
		var fill := StyleBoxFlat.new()
		fill.bg_color = LAVENDER
		fill.set_corner_radius_all(4)
		var track := StyleBoxFlat.new()
		track.bg_color = Color(LAVENDER, 0.15)
		track.set_corner_radius_all(4)
		bar.add_theme_stylebox_override("fill", fill)
		bar.add_theme_stylebox_override("background", track)
		row.add_child(bar)
		_axes_box.add_child(row)
		_axis_bars.append(bar)
		bar.visibility_changed.connect(func(): row.visible = bar.visible)
	_buttons_label = Label.new()
	_buttons_label.add_theme_color_override("font_color", CYAN)
	_axes_box.add_child(_buttons_label)

	_strength_row = HBoxContainer.new()
	var strength_label := Label.new()
	strength_label.text = "Force feedback strength"
	strength_label.add_theme_color_override("font_color", LAVENDER)
	_strength_row.add_child(strength_label)
	_strength = HSlider.new()
	_strength.min_value = 0.0
	_strength.max_value = 1.0
	_strength.step = 0.05
	_strength.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_strength_row.add_child(_strength)
	column.add_child(_strength_row)

	_choices = HBoxContainer.new()
	_choices.add_theme_constant_override("separation", 10)
	column.add_child(_choices)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 10)
	column.add_child(buttons)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(close)
	buttons.add_child(cancel)
	_skip = Button.new()
	_skip.text = "Skip"
	_skip.pressed.connect(_on_skip)
	buttons.add_child(_skip)
	_next = Button.new()
	_next.text = "Next"
	_next.pressed.connect(_on_next)
	buttons.add_child(_next)
