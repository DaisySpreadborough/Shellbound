class_name SeedPanel
extends CanvasLayer
## F6 in a generated region: shows the run's seed so it can be shared, and starts a new
## run from a typed seed or a fresh random one, at full or small test scale. The world
## pauses while it's open.

signal play_requested(seed_text: String, test_scale: bool)

const AMBER := Color("f4a259")
const LAVENDER := Color("b98cff")
const CYAN := Color("7fd8f0")

var plan: RegionPlan
var chart: RegionChart

var _seed_label: Label
var _info: Label
var _edit: LineEdit
var _small: CheckButton
var _reveal: CheckButton
var _was_paused := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 8
	_build()
	hide()


# _input, not _unhandled_input: while open, Esc must close this before GameFlow sees it.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F6:
		set_open(not visible)
		get_viewport().set_input_as_handled()
	elif visible and event.is_action_pressed(&"ui_cancel"):
		set_open(false)
		get_viewport().set_input_as_handled()


func set_open(on: bool) -> void:
	if on == visible:
		return
	if on:
		_was_paused = get_tree().paused
		get_tree().paused = true
		_refresh()
		show()
		_edit.grab_focus()
	else:
		hide()
		get_tree().paused = _was_paused


## Start a run on this seed (empty: a new random one).
func play(seed_text: String) -> void:
	var text := RegionSeed.format(seed_text)
	if not RegionSeed.is_valid(text):
		text = RegionSeed.random_code()
	hide()
	get_tree().paused = false
	play_requested.emit(text, _small.button_pressed)


func _refresh() -> void:
	if plan == null:
		return
	_seed_label.text = plan.seed_text
	_info.text = plan.summary()
	_small.button_pressed = plan.tuning.scale < 1.0
	_reveal.button_pressed = chart != null and chart.reveal_true_tower


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.035, 0.07, 0.8)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var box := PanelContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.custom_minimum_size = Vector2(640, 0)
	box.position = Vector2(-320, -220)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.067, 0.12, 1.0)
	style.set_content_margin_all(24)
	style.border_color = LAVENDER
	style.set_border_width_all(1)
	box.add_theme_stylebox_override(&"panel", style)
	add_child(box)
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 10)
	box.add_child(col)
	_label(col, "THIS RUN'S SEED", 14, LAVENDER)
	_seed_label = _label(col, "", 40, AMBER)
	_info = _label(col, "", 13, Color(1, 1, 1, 0.6))
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.custom_minimum_size = Vector2(590, 0)
	var copy := Button.new()
	copy.text = "Copy seed"
	copy.pressed.connect(func(): DisplayServer.clipboard_set(plan.seed_text if plan else ""))
	col.add_child(copy)
	_label(col, "PLAY A SEED  (type one a friend shared, or any word)", 14, LAVENDER)
	_edit = LineEdit.new()
	_edit.placeholder_text = "e.g. KT4-MZ8"
	_edit.add_theme_font_size_override(&"font_size", 22)
	_edit.text_submitted.connect(play)
	col.add_child(_edit)
	_small = CheckButton.new()
	_small.text = "Small test map (quarter scale, for quick drives)"
	col.add_child(_small)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	col.add_child(row)
	var go := Button.new()
	go.text = "Play this seed"
	go.pressed.connect(func(): play(_edit.text))
	row.add_child(go)
	var fresh := Button.new()
	fresh.text = "New random seed"
	fresh.pressed.connect(func(): play(""))
	row.add_child(fresh)
	var close := Button.new()
	close.text = "Back  (F6 / Esc)"
	close.pressed.connect(set_open.bind(false))
	row.add_child(close)
	_reveal = CheckButton.new()
	_reveal.text = "Debug: mark the true tower on the shelter map"
	_reveal.toggled.connect(func(on: bool): if chart: chart.reveal_true_tower = on)
	col.add_child(_reveal)


func _label(parent: Control, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	parent.add_child(l)
	return l
