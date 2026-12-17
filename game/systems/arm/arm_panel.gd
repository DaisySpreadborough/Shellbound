class_name ArmPanel
extends PanelContainer
## The robot arm's menu: Tab (X on a gamepad) opens it, the list shows what the arm can do
## here, and 1-9, or up/down and Enter (D-pad and A), picks one. The rover holds still while
## the menu is open. Esc, Tab, X or Menu (Start) closes it. Hud adds one when the rover has a RobotArm.
## From the driver's seat the panel goes invisible (it still takes the keys) and the
## windscreen display draws menu_state() instead.

signal message(text: String)

const HINT := "Select  1–9 / Enter     Close  Tab / Esc"
const PAD_HINT := "Select  D-pad / A     Close  X / Menu"

var arm: RobotArm
var _rover: Rover
var _title: Label
var _list: VBoxContainer
var _bar: ProgressBar
var _hint: Label
var _actions: Array[Dictionary] = []


func setup(target: RobotArm) -> void:
	arm = target
	_rover = arm.get_parent() as Rover
	arm.action_started.connect(_on_started)
	arm.action_finished.connect(_on_finished)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	hide()
	set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	custom_minimum_size = Vector2(460, 0)
	offset_left = -490.0
	offset_right = -30.0
	offset_top = -160.0
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.067, 0.12, 0.88)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(14)
	add_theme_stylebox_override(&"panel", style)
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 8)
	add_child(col)
	_title = Label.new()
	_title.text = "ROBOT ARM"
	_title.add_theme_color_override(&"font_color", Color("f4a259"))
	_title.add_theme_font_size_override(&"font_size", 20)
	col.add_child(_title)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override(&"separation", 4)
	col.add_child(_list)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(0, 18)
	_bar.max_value = 1.0
	_bar.show_percentage = false
	_bar.hide()
	col.add_child(_bar)
	_hint = Label.new()
	_hint.add_theme_color_override(&"font_color", Color("b98cff"))
	_hint.add_theme_font_size_override(&"font_size", 13)
	_hint.text = HINT
	col.add_child(_hint)


## Open the menu (or explain why not). Returns true if it opened.
func open() -> bool:
	if arm == null or visible:
		return false
	if _rover.linear_velocity.length() > 3.0 and not arm.busy:
		message.emit("ROBOT ARM UNAVAILABLE\nBring the vehicle to a stop first.")
		return false
	show()
	_rover.parked = true
	_refresh()
	return true


func close() -> void:
	if not visible:
		return
	hide()
	if not arm.busy:
		_rover.parked = false


## Pick the n-th action (0-based), as the number keys do.
func choose(index: int) -> bool:
	if index < 0 or index >= _actions.size() or arm.busy:
		return false
	return arm.start(_actions[index])


func _input(event: InputEvent) -> void:
	if arm == null:
		return
	if event.is_action_pressed(&"arm"):
		if visible:
			close()
		else:
			open()
		get_viewport().set_input_as_handled()
		return
	if not visible:
		return
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"pause"):
		close()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		var n: int = event.keycode - KEY_1
		if n >= 0 and n < 9:
			choose(n)
			get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if not visible:
		return
	if arm.busy:
		_bar.value = arm.progress
	elif Engine.get_process_frames() % 15 == 0:
		_refresh()  # crates come into reach, the rover stops...


func _refresh() -> void:
	var focused := -1
	for i in _list.get_child_count():
		if _list.get_child(i).has_focus():
			focused = i
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_actions = arm.actions()
	_bar.visible = arm.busy
	_list.visible = not arm.busy
	for i in _actions.size():
		var a := _actions[i]
		var b := Button.new()
		b.text = "%d  %s" % [i + 1, a.label]
		if not a.enabled and not str(a.why).is_empty():
			b.text += "  (%s)" % a.why
		b.disabled = not a.enabled
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_mode = Control.FOCUS_ALL
		b.pressed.connect(choose.bind(i))
		_list.add_child(b)
	if not arm.busy and _list.get_child_count() > 0:
		var pick := clampi(focused, 0, _list.get_child_count() - 1)
		for i in _list.get_child_count():
			var b := _list.get_child((pick + i) % _list.get_child_count()) as Button
			if not b.disabled:
				b.grab_focus()
				break


## Show the controller's buttons in the hint (Hud calls this when the input device changes).
func set_pad_hints(pad: bool) -> void:
	if _hint:
		_hint.text = PAD_HINT if pad else HINT


## What the menu shows now, for the windscreen display: title, the items (text,
## enabled, focused), whether the arm is working and how far along.
func menu_state() -> Dictionary:
	var items: Array[Dictionary] = []
	for c in _list.get_children():
		var b := c as Button
		if b and not b.is_queued_for_deletion():
			items.append({text = b.text, enabled = not b.disabled, focused = b.has_focus()})
	return {
		title = _title.text,
		items = items,
		busy = arm != null and arm.busy,
		progress = _bar.value,
		hint = HINT,
	}


func _on_started(label: String, _seconds: float) -> void:
	_title.text = "ROBOT ARM: " + label.get_slice(":", 0).get_slice("(", 0).strip_edges().to_upper()
	if not visible:
		show()
	_bar.value = 0.0
	_refresh()


func _on_finished(text: String) -> void:
	_title.text = "ROBOT ARM"
	message.emit(text)
	hide()
	_rover.parked = false
