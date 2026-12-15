class_name ShelterScreen
extends CanvasLayer
## What the driver does out of the rover at a shelter: eat, repair, swap parts and read the
## map. GameFlow opens it (the world pauses) and closes it when the player heads back out.

signal leave_pressed

const AMBER := Color("f4a259")
const LAVENDER := Color("b98cff")
const CYAN := Color("7fd8f0")
const BAD := Color("ff7a59")

@export var rover: Rover
@export var network: RoadNetwork

var shelter: Shelter

var _condition: RoverCondition
var _loadout: Loadout
var _cargo: Cargo
var _fuel: FuelTank
var _title: Label
var _status: Label
var _health: Label
var _repair: Button
var _food: Label
var _eat: Button
var _slots := {}  # PartDef.Slot -> {button, info}
var _fuel_label: Label
var _log: Label
var _leave: Button
var _map: RouteMap
## A level's own map in place of the route map (generated regions); redrawn on refresh.
var _custom_map: Control


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 5
	_condition = rover.get_node_or_null(^"RoverCondition")
	_loadout = rover.get_node_or_null(^"Loadout")
	_cargo = rover.get_node_or_null(^"Cargo")
	_fuel = rover.get_node_or_null(^"FuelTank")
	_build()
	hide()


func open(at: Shelter, status: String) -> void:
	shelter = at
	_title.text = at.label.to_upper()
	_status.text = status
	_log.text = ""
	if network:
		_map.network = network
		_map.rover = rover
		if not (_shelter_id(at) in _map.visited):
			_map.visited.append(_shelter_id(at))
	_refresh()
	show()
	_leave.grab_focus()


## Show this map on the right instead of the route map (a generated region's chart).
func use_map(map: Control) -> void:
	_custom_map = map
	map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map.get_parent().add_child(map)
	_map.hide()


func close() -> void:
	hide()
	shelter = null


func is_open() -> bool:
	return visible


## Eat one ration. Returns false if there is none.
func eat() -> bool:
	if not _cargo.eat():
		_say("Nothing to eat.")
		return false
	_say("You eat a ration. Fed for the next leg.")
	_refresh()
	return true


## Mend everything in the workshop.
func repair() -> void:
	_condition.repair_all()
	_say("The workshop puts the tires, chassis and engine back in order.")
	_refresh()


## The parts that could go in a slot here: what's fitted first, then the shelf, then the
## cargo hold. Non-tire slots can also be left empty (null).
func options(slot: PartDef.Slot) -> Array:
	var opts: Array = [_loadout.part_in(slot)]
	for p in shelter.stock_parts:
		if p.slot == slot and not opts.has(p):
			opts.append(p)
	for p in _cargo.parts:
		if p.slot == slot and not opts.has(p):
			opts.append(p)
	if slot != PartDef.Slot.TIRES and not opts.has(null):
		opts.append(null)
	return opts


## Fit the next option in a slot. The part taken off stays on this shelter's shelf.
func swap(slot: PartDef.Slot) -> void:
	var opts := options(slot)
	if opts.size() < 2:
		return
	var next: PartDef = opts[1]
	var old: PartDef
	if next == null:
		old = _loadout.remove(slot)
	else:
		if next in shelter.stock_parts:
			shelter.stock_parts.erase(next)
		elif next in _cargo.parts:
			_cargo.remove_part(next)
		old = _loadout.fit(next)
	if old:
		shelter.stock_parts.append(old)
	if next:
		_say("Fitted the %s%s." % [next.display_name.to_lower(), "" if old == null else "; the %s stay%s on the shelf" % [old.display_name.to_lower(), "" if old.display_name.ends_with("s") else "s"]])
	else:
		_say("Took the %s off; it stays on the shelf." % old.display_name.to_lower())
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(&"interact") or event.is_action_pressed(&"ui_cancel"):
		leave_pressed.emit()
		get_viewport().set_input_as_handled()


func _say(text: String) -> void:
	_log.text = text


func _shelter_id(at: Shelter) -> StringName:
	return StringName(at.name.trim_prefix("Shelter_"))


func _refresh() -> void:
	if shelter == null:
		return
	var parts: PackedStringArray = []
	var all_new := true
	for p in RoverCondition.Part.values():
		var h := _condition.health(p)
		all_new = all_new and h >= 0.995
		parts.append("%s %d%%" % [RoverCondition.PART_NAMES[p], roundi(h * 100.0)])
	_health.text = "   ".join(parts)
	_repair.disabled = all_new
	_repair.text = "Repair in the workshop" if not all_new else "Rover in good order"
	_food.text = "Rations: %d   ·   %s" % [_cargo.rations, "fed for the next leg" if _cargo.fed else "not eaten yet (field repairs are slow when hungry)"]
	_food.add_theme_color_override(&"font_color", LAVENDER if _cargo.fed else AMBER)
	_eat.disabled = _cargo.fed or _cargo.rations <= 0
	_eat.text = "Eat a ration" if not _cargo.fed else "Eaten"
	for slot in PartDef.Slot.values():
		var part := _loadout.part_in(slot)
		var row: Dictionary = _slots[slot]
		var n := options(slot).size()
		(row.button as Button).text = "%s:  %s%s" % [PartDef.slot_name(slot), part.display_name if part else "(empty)", "   [swap]" if n > 1 else ""]
		(row.button as Button).disabled = n < 2
		(row.info as Label).text = part.description if part else ""
	_fuel_label.text = "Fuel %.1f / %d L   ·   range ~%.1f km   ·   cargo %d kg" % [
		_fuel.litres, roundi(_fuel.tuning.capacity_l), _fuel.range_m() / 1000.0, roundi(rover.cargo_kg)]
	_map.queue_redraw()
	if _custom_map:
		_custom_map.queue_redraw()


func _build() -> void:
	var bg := PanelContainer.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.067, 0.12, 1.0)
	style.set_content_margin_all(28)
	bg.add_theme_stylebox_override(&"panel", style)
	add_child(bg)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 32)
	bg.add_child(row)
	# The left column scrolls if the window is too short to show it all.
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(660, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	row.add_child(scroll)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override(&"separation", 6)
	scroll.add_child(col)
	_title = _label(col, "SHELTER", 32, AMBER)
	_status = _label(col, "", 15, CYAN)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(600, 0)

	_label(col, "ROVER", 15, LAVENDER)
	_health = _label(col, "", 18, Color.WHITE)
	_repair = _button(col, "Repair in the workshop", repair)

	_label(col, "FOOD", 15, LAVENDER)
	_food = _label(col, "", 17, AMBER)
	_eat = _button(col, "Eat a ration", func(): eat())

	_label(col, "PARTS  (press to swap)", 15, LAVENDER)
	for slot in PartDef.Slot.values():
		var b := _button(col, "", swap.bind(slot))
		var info := _label(col, "", 13, Color(1, 1, 1, 0.6))
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.custom_minimum_size = Vector2(600, 0)
		_slots[slot] = {button = b, info = info}

	_fuel_label = _label(col, "", 16, AMBER)
	_log = _label(col, "", 16, CYAN)
	_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log.custom_minimum_size = Vector2(600, 0)
	_leave = _button(col, "Back to the rover  (F, or B on a gamepad)", func(): leave_pressed.emit())

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(right)
	_label(right, "MAP", 15, LAVENDER)
	_map = RouteMap.new()
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(_map)


func _label(parent: Control, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	parent.add_child(l)
	return l


func _button(parent: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override(&"font_size", 16)
	b.pressed.connect(action)
	parent.add_child(b)
	return b
