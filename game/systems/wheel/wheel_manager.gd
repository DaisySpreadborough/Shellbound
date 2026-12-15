extends Node
## Autoload "WheelManager": finds a racing wheel, maps it through its WheelProfile,
## and passes force feedback to it.
##
## Wheels come from two places:
## - the shellbound_wheels GDExtension (SdlWheels singleton), which reads the wheel with
##   its own SDL3 and drives force feedback. This is the normal path.
## - Godot's own joypads, as a fallback with no force feedback (extension missing, or a
##   wheel plugged in after the game started, which Godot grabs first).
##
## It also keeps wheel axes out of the gamepad bindings in the input map, so a pedal
## resting at full scale never looks like a held trigger.

signal wheel_changed  ## A wheel connected, disconnected, or its profile changed.

const SOURCE_NONE := ""
const SOURCE_SDL := "sdl"
const SOURCE_GODOT := "godot"
const SOURCE_VIRTUAL := "virtual"  ## a pretend wheel for tests, driven by virtual_axes/buttons
const USER_DIR := "user://wheels/"
const BUILTIN_DIR := "res://data/wheels/"
## Name fragments that mark a Godot joypad as a wheel.
const WHEEL_WORDS := ["wheel", "racing", "driving force", "steering", "g25", "g27", "g29",
	"g920", "g923", "fanatec", "moza", "simucube", "simagic", "thrustmaster t", "t300",
	"t150", "t248", "tmx"]

var source := SOURCE_NONE
var device_id := -1
var device_name := ""
var device_key := ""
var profile: WheelProfile
## Set by the setup screen so driving input stops while it reads raw axes.
var suspended := false
## State of the virtual wheel (see attach_virtual_wheel).
var virtual_axes := PackedFloat32Array()
var virtual_buttons: Array[bool] = []

var _sdl: Object
var _gamepad_templates := {}  # action -> Array of joypad InputEvents with device -1
var _poll_timer := 0.0
var _any_bindings_isolated := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -100  # read the wheel before anything uses it this frame
	if Engine.has_singleton("SdlWheels"):
		_sdl = Engine.get_singleton("SdlWheels")
		if _sdl.get_hidden_from_godot().size() > 0:
			print("WheelManager: wheels handled by shellbound_wheels: ", _sdl.get_hidden_from_godot())
		if _sdl.get_last_error() != "":
			push_warning("shellbound_wheels: " + _sdl.get_last_error())
	_capture_gamepad_templates()
	Input.joy_connection_changed.connect(func(_d, _c): _refresh(true))
	_refresh()
	if not has_wheel():
		_log_no_wheel()


func _process(delta: float) -> void:
	if _sdl:
		_sdl.poll()
		_poll_timer += delta
		if _poll_timer > 1.0:
			_poll_timer = 0.0
			_refresh()


## Use a pretend wheel instead of real devices, for tests and debugging without hardware.
func attach_virtual_wheel(name: String, key: String, axis_count := 4, button_count := 16) -> void:
	stop_forces()
	source = SOURCE_VIRTUAL
	device_id = 0
	device_name = name
	device_key = key
	virtual_axes.resize(axis_count)
	virtual_axes.fill(0.0)
	virtual_buttons.resize(button_count)
	virtual_buttons.fill(false)
	profile = _load_profile(key, name)
	wheel_changed.emit()


func detach_virtual_wheel() -> void:
	source = SOURCE_NONE
	device_id = -1
	_refresh()
	wheel_changed.emit()


func has_wheel() -> bool:
	return source != SOURCE_NONE


## Driving controls from the wheel: steer (-1 right .. 1 left), accelerate, reverse, handbrake.
func read_controls() -> Dictionary:
	if not has_wheel() or suspended:
		return {steer = 0.0, accelerate = 0.0, reverse = 0.0, handbrake = false}
	var p := profile
	return {
		steer = p.steer_from(raw_axis(p.steer_axis)),
		accelerate = p.pedal_from(raw_axis(p.throttle_axis), p.throttle_rest, p.throttle_full),
		reverse = p.pedal_from(raw_axis(p.brake_axis), p.brake_rest, p.brake_full),
		handbrake = p.handbrake_button >= 0 and raw_button(p.handbrake_button),
	}


func raw_axis_count() -> int:
	match source:
		SOURCE_VIRTUAL: return virtual_axes.size()
		SOURCE_SDL: return _sdl.get_axis_count(device_id)
		SOURCE_GODOT: return JOY_AXIS_MAX
	return 0


func raw_axis(axis: int) -> float:
	match source:
		SOURCE_VIRTUAL: return virtual_axes[axis] if axis < virtual_axes.size() else 0.0
		SOURCE_SDL: return _sdl.get_axis(device_id, axis)
		SOURCE_GODOT: return Input.get_joy_axis(device_id, axis)
	return 0.0


func raw_button_count() -> int:
	match source:
		SOURCE_VIRTUAL: return virtual_buttons.size()
		SOURCE_SDL: return _sdl.get_button_count(device_id)
		SOURCE_GODOT: return JOY_BUTTON_SDL_MAX
	return 0


func raw_button(button: int) -> bool:
	match source:
		SOURCE_VIRTUAL: return button < virtual_buttons.size() and virtual_buttons[button]
		SOURCE_SDL: return _sdl.is_button_pressed(device_id, button)
		SOURCE_GODOT: return Input.is_joy_button_pressed(device_id, button)
	return false


func has_force_feedback() -> bool:
	return source == SOURCE_SDL and _sdl.has_force_feedback(device_id)


## Why force feedback is on or off, in words a player can act on.
func force_feedback_status() -> String:
	if not has_wheel():
		return "No wheel connected."
	if has_force_feedback():
		return "Force feedback is on."
	if source == SOURCE_VIRTUAL:
		return "Test wheel: no force feedback."
	if _sdl == null:
		return "Force feedback is off: the shellbound_wheels plugin didn't load. Check that game/addons/shellbound_wheels/bin/ has the plugin for this system."
	if source == SOURCE_SDL:
		return "Force feedback is off: this wheel doesn't report any force feedback effects. Make sure its driver software is running (Logitech Gaming Software or G HUB for Logitech wheels)."
	if _sdl.get_last_error() != "":
		return "Force feedback is off: the plugin failed to start (%s)." % _sdl.get_last_error()
	return "Force feedback is off: the plugin can't see this wheel, so it's being read as a plain controller. Plug the wheel in and start its driver software (Logitech Gaming Software or G HUB for Logitech wheels) before launching the game."


## Force toward the left (positive) or right (negative) of the steering, -1..1.
func set_steering_force(level: float) -> void:
	if has_force_feedback():
		_sdl.set_constant_force(device_id, level * profile.ffb_strength * profile.ffb_left_sign())


## Push the wheel left at a fixed level, ignoring strength settings. For the setup test.
func push_wheel_left(level: float, with_profile: WheelProfile) -> void:
	if has_force_feedback():
		_sdl.set_constant_force(device_id, level * with_profile.ffb_left_sign())


func set_damper(strength: float) -> void:
	if has_force_feedback():
		_sdl.set_damper(device_id, strength * profile.ffb_strength)


func set_spring(strength: float) -> void:
	if has_force_feedback():
		_sdl.set_spring(device_id, strength * profile.ffb_strength, 1.0)


func set_rumble(magnitude: float, period_ms: int) -> void:
	if has_force_feedback():
		_sdl.set_rumble(device_id, magnitude * profile.ffb_strength, period_ms)


func stop_forces() -> void:
	if has_force_feedback():
		_sdl.stop_forces(device_id)


func save_profile(new_profile: WheelProfile) -> Error:
	new_profile.device_key = device_key
	new_profile.device_name = device_name
	DirAccess.make_dir_recursive_absolute(USER_DIR)
	var err := ResourceSaver.save(new_profile, _user_path(device_key))
	if err == OK:
		profile = new_profile
		wheel_changed.emit()
	return err


func _user_path(key: String) -> String:
	return USER_DIR + key.validate_filename().replace(":", "_") + ".tres"


func _refresh(joypads_changed := false) -> void:
	if source == SOURCE_VIRTUAL:
		return
	var found := _find_wheel()
	if found.source == source and found.id == device_id:
		if joypads_changed:
			_isolate_gamepad_bindings()
		return
	if has_wheel():
		stop_forces()
	source = found.source
	device_id = found.id
	device_name = found.get("name", "")
	device_key = found.get("key", "")
	profile = _load_profile(device_key, device_name) if has_wheel() else null
	_isolate_gamepad_bindings()
	if has_wheel():
		print("WheelManager: using %s (%s, %s, force feedback %s)" % [
			device_name, device_key, source, "on" if has_force_feedback() else "off"])
		if not has_force_feedback():
			print("WheelManager: " + force_feedback_status())
			if _sdl:
				print("WheelManager: controllers shellbound_wheels can see: ", _sdl.get_seen_devices())
	wheel_changed.emit()


## Startup note for the log when no wheel is found, so a missing wheel can be told apart
## from one the game sees but can't use.
func _log_no_wheel() -> void:
	print("WheelManager: no racing wheel found.")
	if _sdl == null:
		print("WheelManager: the shellbound_wheels plugin didn't load.")
	else:
		print("WheelManager: controllers shellbound_wheels can see: ", _sdl.get_seen_devices())
	var pads := Input.get_connected_joypads().map(func(id): return Input.get_joy_name(id))
	print("WheelManager: controllers Godot can see: ", pads)


func _find_wheel() -> Dictionary:
	if _sdl:
		for id in _sdl.get_wheel_ids():
			var info: Dictionary = _sdl.get_wheel_info(id)
			return {source = SOURCE_SDL, id = id, name = info.name,
				key = _key(info.vendor_id, info.product_id, info.name)}
	for id in Input.get_connected_joypads():
		if _is_godot_wheel(id):
			var info := Input.get_joy_info(id)
			return {source = SOURCE_GODOT, id = id, name = Input.get_joy_name(id),
				key = _key(int(info.get("vendor_id", "0")), int(info.get("product_id", "0")), Input.get_joy_name(id))}
	return {source = SOURCE_NONE, id = -1}


func _is_godot_wheel(id: int) -> bool:
	var info := Input.get_joy_info(id)
	if info.get("mapping_handled", false):
		return false  # SDL treats it as a gamepad
	var name := Input.get_joy_name(id).to_lower()
	for word in WHEEL_WORDS:
		if word in name:
			return true
	return false


func _key(vendor: int, product: int, name: String) -> String:
	if vendor == 0 and product == 0:
		return name.to_lower()
	return "%04x:%04x" % [vendor, product]


func _load_profile(key: String, name: String) -> WheelProfile:
	var user_path := _user_path(key)
	if ResourceLoader.exists(user_path):
		var saved := ResourceLoader.load(user_path, "", ResourceLoader.CACHE_MODE_IGNORE) as WheelProfile
		if saved:
			return saved
	for file in ResourceLoader.list_directory(BUILTIN_DIR):
		var builtin := load(BUILTIN_DIR + file) as WheelProfile
		if builtin and builtin.device_key == key:
			return builtin.duplicate()
	var guess := WheelProfile.new()  # common layout: wheel on X, pedals on Y and Z
	guess.device_key = key
	guess.device_name = name
	return guess


## Gamepad bindings in the input map use device -1 (any joypad), which would include a
## wheel that Godot sees. Rebind them to each connected non-wheel joypad instead.
func _capture_gamepad_templates() -> void:
	for action in InputMap.get_actions():
		var pads: Array[InputEvent] = []
		for event in InputMap.action_get_events(action):
			if event is InputEventJoypadButton or event is InputEventJoypadMotion:
				pads.append(event)
		if not pads.is_empty():
			_gamepad_templates[action] = pads


func _isolate_gamepad_bindings() -> void:
	var godot_wheel := device_id if source == SOURCE_GODOT else -1
	if godot_wheel < 0 and not _any_bindings_isolated:
		return  # nothing to do; keep the stock "any device" bindings
	var pads := Input.get_connected_joypads().filter(func(id): return id != godot_wheel)
	for action in _gamepad_templates:
		for event in InputMap.action_get_events(action):
			if event is InputEventJoypadButton or event is InputEventJoypadMotion:
				InputMap.action_erase_event(action, event)
		for template: InputEvent in _gamepad_templates[action]:
			if godot_wheel < 0:
				InputMap.action_add_event(action, template)
				continue
			for pad in pads:
				var copy := template.duplicate() as InputEvent
				copy.device = pad
				InputMap.action_add_event(action, copy)
	_any_bindings_isolated = godot_wheel >= 0
