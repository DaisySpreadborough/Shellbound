class_name ShelterScreen
extends CanvasLayer
## What the driver does out of the rover at a shelter: eat, repair, swap parts and read the
## map. GameFlow opens it (the world pauses) and closes it when the player heads back out.
##
## The screen is a rugged tablet with a thick bezel, bolted to the inside wall of the shelter
## (ShelterTablet). Its UI is drawn into a SubViewport and shown on the tablet's screen; a
## camera stands in front of it while it's open. Keys and gamepad go straight to the tablet's
## UI; the mouse is traced onto the screen through the camera.

signal leave_pressed

const AMBER := Color("f4a259")
const LAVENDER := Color("b98cff")
const CYAN := Color("7fd8f0")
const BAD := Color("ff7a59")
const INK := Color("ece6f4")
const DIM := Color(0.93, 0.9, 0.97, 0.55)
## The tablet's UI layout, in pixels (16:10, matching the tablet's screen).
const UI_SIZE := Vector2i(1152, 720)

@export var rover: Rover
@export var network: RoadNetwork

var shelter: Shelter
## The tablet in use while open.
var tablet: ShelterTablet

var _condition: RoverCondition
var _loadout: Loadout
var _cargo: Cargo
var _fuel: FuelTank
var _viewport: SubViewport
var _ui: Control
var _boot: ColorRect
var _title: Label
var _status: Label
var _health: Label
var _repair: Button
var _food: Label
var _eat: Button
var _slots := {}  # PartDef.Slot -> {button, info}
var _fuel_label: Label
## The run's kit (generated regions only): salvage, flares, tank size.
var _kit_card: Control
var _kit_label: Label
var _tank: Button
var _air: Label
var _log: Label
var _leave: Button
var _map: RouteMap
## A level's own map in place of the route map (generated regions); redrawn on refresh.
var _custom_map: Control
var _open := false
var _camera_before: Camera3D
var _hidden_huds: Array[CanvasLayer] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 5
	_condition = rover.get_node_or_null(^"RoverCondition")
	_loadout = rover.get_node_or_null(^"Loadout")
	_cargo = rover.get_node_or_null(^"Cargo")
	_fuel = rover.get_node_or_null(^"FuelTank")
	_build()
	hide()
	# Every shelter gets its terminal on the wall, so it's there when you drive in.
	get_tree().node_added.connect(_on_node_added)
	for s in get_tree().get_nodes_in_group(&"shelter"):
		_mount.call_deferred(s)
	get_viewport().size_changed.connect(_on_resized)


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
	_open = true
	show()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_show_on_wall(at)
	_leave.grab_focus()


## Show this map on the right instead of the route map (a generated region's chart).
func use_map(map: Control) -> void:
	_custom_map = map
	map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map.get_parent().add_child(map)
	_map.hide()


func close() -> void:
	_open = false
	hide()
	if is_instance_valid(tablet):
		tablet.set_live(null)
	tablet = null
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if is_instance_valid(_camera_before):
		_camera_before.make_current()
	_camera_before = null
	for h in _hidden_huds:
		if is_instance_valid(h):
			h.show()
	_hidden_huds.clear()
	shelter = null


func is_open() -> bool:
	return _open


## The tablet's UI viewport (its texture is what the wall screen shows).
func ui_viewport() -> SubViewport:
	return _viewport


## Eat one ration. Returns false if there is none.
func eat() -> bool:
	if not _cargo.eat():
		_say("Nothing to eat.")
		return false
	_say("You eat a ration. Fed for the next leg.")
	_refresh()
	return true


## Fit the next tank size up for salvage; the shelter pump fills the new space.
## Returns false if there is no bigger tank or not enough salvage.
func upgrade_tank() -> bool:
	var kit := RunKit.of(rover)
	if kit == null or not kit.upgrade_tank():
		return false
	var added := 0.0
	if shelter and shelter.free_fuel:
		added = _fuel.refuel(_fuel.tuning.capacity_l)
	_say("The workshop fits a %d L tank%s." % [roundi(kit.tank_l()), "" if added <= 0.05 else " and the pump fills it (%.1f L)" % added])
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


func _input(event: InputEvent) -> void:
	if not _open:
		return
	if event.is_action_pressed(&"interact") or event.is_action_pressed(&"ui_cancel"):
		leave_pressed.emit()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouse:
		if not is_instance_valid(tablet):
			return
		var uv := tablet.screen_uv((event as InputEventMouse).position)
		var local := event.duplicate() as InputEventMouse
		local.position = uv * Vector2(UI_SIZE)
		local.global_position = local.position
		_viewport.push_input(local, true)
	else:
		_viewport.push_input(event, true)
	# Keys the tablet didn't use (restart, switch level) carry on to the game.
	if _viewport.is_input_handled():
		get_viewport().set_input_as_handled()


func _show_on_wall(at: Shelter) -> void:
	tablet = ShelterTablet.attach(at)
	tablet.set_live(_viewport.get_texture())
	var cam := get_viewport().get_camera_3d()
	if cam != tablet.camera:
		_camera_before = cam
	tablet.look(_aspect(), true)
	for h in get_tree().get_nodes_in_group(&"hud"):
		if h is CanvasLayer and h.visible:
			h.hide()
			_hidden_huds.append(h)
	# The screen wakes as you walk up.
	_boot.color.a = 1.0
	var tw := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_interval(0.25)
	tw.tween_property(_boot, ^"color:a", 0.0, 0.45)


func _aspect() -> float:
	var s := get_viewport().get_visible_rect().size
	return s.x / maxf(s.y, 1.0)


func _on_resized() -> void:
	if _open and is_instance_valid(tablet):
		tablet.reframe(_aspect())


func _on_node_added(node: Node) -> void:
	if node is Shelter:
		_mount.call_deferred(node)


func _mount(s: Shelter) -> void:
	if is_instance_valid(s) and s.is_inside_tree():
		ShelterTablet.attach(s)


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
	_refresh_kit()
	_fuel_label.text = "Fuel %.1f / %d L   ·   range ~%.1f km   ·   cargo %d kg" % [
		_fuel.litres, roundi(_fuel.tuning.capacity_l), _fuel.range_m() / 1000.0, roundi(rover.cargo_kg)]
	_air.text = "AIR SEALED   ·   TANK %d%%" % roundi(100.0 * _fuel.litres / maxf(_fuel.tuning.capacity_l, 0.001))
	_map.queue_redraw()
	if _custom_map:
		_custom_map.queue_redraw()


func _refresh_kit() -> void:
	var kit := RunKit.of(rover)
	_kit_card.get_parent().visible = kit != null
	if kit == null:
		return
	_kit_label.text = "Salvage %d   ·   Flares %d / %d   ·   Tank %d L" % [kit.salvage, kit.flares, kit.tuning.max_flares, roundi(kit.tank_l())]
	var next := kit.next_tank()
	if next.is_empty():
		_tank.text = "Biggest tank fitted"
		_tank.disabled = true
	else:
		_tank.text = "Fit a %d L tank   ·   %d salvage" % [roundi(next.litres), next.cost]
		_tank.disabled = not kit.can_upgrade_tank()


func _build() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "TabletScreen"
	_viewport.size = UI_SIZE
	_viewport.transparent_bg = false
	_viewport.disable_3d = true
	_viewport.gui_embed_subwindows = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)

	_ui = Control.new()
	_ui.name = "UI"
	_ui.size = Vector2(UI_SIZE)
	_ui.theme = _theme()
	_viewport.add_child(_ui)
	var bg := ColorRect.new()
	bg.color = Color("100c16")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.add_child(bg)

	var page := VBoxContainer.new()
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.add_theme_constant_override(&"separation", 0)
	_ui.add_child(page)

	# Status bar along the top, like a tablet's.
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override(&"panel", _box(Color("1c1526"), 0, 0, Color.TRANSPARENT, 10, 22))
	page.add_child(bar)
	var bar_row := HBoxContainer.new()
	bar_row.add_theme_constant_override(&"separation", 14)
	bar.add_child(bar_row)
	var badge := Panel.new()
	badge.custom_minimum_size = Vector2(14, 14)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.add_theme_stylebox_override(&"panel", _box(AMBER, 2))
	bar_row.add_child(badge)
	_title = _label(bar_row, "SHELTER", 26, AMBER)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_row.add_child(spacer)
	_air = _label(bar_row, "AIR SEALED", 15, CYAN)
	_air.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var body := MarginContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side in [&"margin_left", &"margin_right", &"margin_top", &"margin_bottom"]:
		body.add_theme_constant_override(side, 18)
	page.add_child(body)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 18)
	body.add_child(row)

	# Left: the rover and the shelter's services, as cards. Scrolls if it runs long.
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(520, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	row.add_child(scroll)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override(&"separation", 10)
	scroll.add_child(col)

	var arrival := _card(col, "")
	_status = _label(arrival, "", 16, CYAN)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var rover_card := _card(col, "ROVER")
	_health = _label(rover_card, "", 18, INK)
	_fuel_label = _label(rover_card, "", 15, AMBER)
	_fuel_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_repair = _button(rover_card, "Repair in the workshop", repair)

	var food_card := _card(col, "FOOD")
	_food = _label(food_card, "", 16, AMBER)
	_food.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_eat = _button(food_card, "Eat a ration", func(): eat())

	_kit_card = _card(col, "RUN   ·   salvage buys bigger tanks")
	_kit_label = _label(_kit_card, "", 16, AMBER)
	_kit_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tank = _button(_kit_card, "", func(): upgrade_tank())

	var parts_card := _card(col, "PARTS   ·   press to swap")
	for slot in PartDef.Slot.values():
		var b := _button(parts_card, "", swap.bind(slot))
		var info := _label(parts_card, "", 14, DIM)
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_slots[slot] = {button = b, info = info}

	# Right: the map.
	var right := _card(row, "MAP")
	right.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map = RouteMap.new()
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(_map)

	# Bottom bar: what just happened, and the way out.
	var foot := PanelContainer.new()
	foot.add_theme_stylebox_override(&"panel", _box(Color("1c1526"), 0, 0, Color.TRANSPARENT, 10, 22))
	page.add_child(foot)
	var foot_row := HBoxContainer.new()
	foot_row.add_theme_constant_override(&"separation", 16)
	foot.add_child(foot_row)
	_log = _label(foot_row, "", 16, CYAN)
	_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_leave = _button(foot_row, "Back to the rover   F / B", func(): leave_pressed.emit())
	_leave.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_leave.custom_minimum_size = Vector2(300, 0)
	_leave.add_theme_color_override(&"font_color", Color("17111f"))
	_leave.add_theme_color_override(&"font_hover_color", Color("17111f"))
	_leave.add_theme_color_override(&"font_focus_color", Color("17111f"))
	_leave.add_theme_color_override(&"font_pressed_color", Color("17111f"))
	_leave.add_theme_stylebox_override(&"normal", _box(AMBER.darkened(0.1), 10))
	_leave.add_theme_stylebox_override(&"hover", _box(AMBER, 10))
	_leave.add_theme_stylebox_override(&"pressed", _box(AMBER.darkened(0.25), 10))
	_leave.add_theme_stylebox_override(&"focus", _box(Color.TRANSPARENT, 10, 3, Color.WHITE))

	# Black over the screen while it wakes up.
	_boot = ColorRect.new()
	_boot.color = Color(0.0, 0.0, 0.0, 0.0)
	_boot.set_anchors_preset(Control.PRESET_FULL_RECT)
	_boot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_boot)


## A rounded card with an optional small header; returns the box to fill.
func _card(parent: Control, heading: String) -> VBoxContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override(&"panel", _box(Color("1b1424"), 12, 1, Color("2f2540"), 14))
	parent.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 6)
	card.add_child(box)
	if not heading.is_empty():
		_label(box, heading, 13, LAVENDER)
	return box


func _box(bg: Color, radius: int, border := 0, border_color := Color.TRANSPARENT, pad_y := -1, pad_x := -1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(border)
	sb.border_color = border_color
	sb.anti_aliasing = true
	if pad_y >= 0:
		sb.content_margin_top = pad_y
		sb.content_margin_bottom = pad_y
		sb.content_margin_left = pad_x if pad_x >= 0 else pad_y
		sb.content_margin_right = pad_x if pad_x >= 0 else pad_y
	return sb


func _theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 16
	var pad := func(sb: StyleBoxFlat) -> StyleBoxFlat:
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 9
		sb.content_margin_bottom = 9
		return sb
	t.set_stylebox(&"normal", &"Button", pad.call(_box(Color("261d33"), 9, 1, Color("3a2e4b"))))
	t.set_stylebox(&"hover", &"Button", pad.call(_box(Color("31253f"), 9, 1, Color("5a4772"))))
	t.set_stylebox(&"pressed", &"Button", pad.call(_box(Color("1a1324"), 9, 1, AMBER)))
	t.set_stylebox(&"disabled", &"Button", pad.call(_box(Color("19131f"), 9, 1, Color("251d2e"))))
	t.set_stylebox(&"focus", &"Button", _box(Color.TRANSPARENT, 9, 2, AMBER))
	t.set_color(&"font_color", &"Button", INK)
	t.set_color(&"font_hover_color", &"Button", Color.WHITE)
	t.set_color(&"font_focus_color", &"Button", Color.WHITE)
	t.set_color(&"font_pressed_color", &"Button", AMBER)
	t.set_color(&"font_disabled_color", &"Button", Color(0.93, 0.9, 0.97, 0.35))
	t.set_font_size(&"font_size", &"Button", 17)
	var grab := _box(Color("3a2e4b"), 4)
	t.set_stylebox(&"grabber", &"VScrollBar", grab)
	t.set_stylebox(&"grabber_highlight", &"VScrollBar", _box(Color("5a4772"), 4))
	t.set_stylebox(&"grabber_pressed", &"VScrollBar", _box(AMBER, 4))
	var track := _box(Color("17111f"), 4)
	track.content_margin_left = 4
	track.content_margin_right = 4
	t.set_stylebox(&"scroll", &"VScrollBar", track)
	return t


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
	b.pressed.connect(action)
	parent.add_child(b)
	return b
