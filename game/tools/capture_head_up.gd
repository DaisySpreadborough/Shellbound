extends SceneTree
## Renders the windscreen head-up display (systems/hud/head_up_display.gd) from the
## driver's seat in the route level: a route message, a caution while driving, the robot
## arm's menu in the salvage yard, a warning with the heater status line, and a glance aside (the display
## fades out of the eyebox). Also saves the flat display picture. Needs a real renderer:
##   godot --path game --script res://tools/capture_head_up.gd -- <out_dir> [quality] [views]
## views is a comma list (route,caution,arm,warning,glance,flat,pad); all but pad by default.

const ROUTE := "res://levels/route/route.tscn"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://head_up"
	var quality: String = args[1] if args.size() > 1 else "high"
	var views := (args[2] if args.size() > 2 else "route,caution,arm,warning,glance,flat").split(",")
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	root.get_node("VisualQuality").set_quality(quality)
	var level: Node = load(ROUTE).instantiate()
	root.add_child(level)
	var rover: Rover = level.get_node("Rover")
	var flow: GameFlow = level.get_node("GameFlow")
	var roads: RoadNetwork = level.get_node("Roads")
	var hud: Hud = level.get_node("Hud")
	await _frames(20)
	flow.leave_shelter()
	var a := roads.stop_position(&"merge")
	var b := roads.stop_position(&"collapse_south")
	_put(rover, a.lerp(b, 0.35) + Vector3(0, 0.6, 0), b)
	await _frames(90)
	var cam: Camera3D = rover.get_node("CabinCamera")
	cam.set_process(false)
	var rest := Transform3D(Basis(Vector3.UP, PI), Vector3(0.45, 1.72, 0.35))
	cam.transform = rest
	# Rolling along so the speed reads something.
	rover.input_override = func() -> Dictionary:
		return {accelerate = 0.45, reverse = 0.0, steer = 0.0, handbrake = false}
	await _frames(60)
	rover.input_override = func() -> Dictionary:
		return {accelerate = 0.12, reverse = 0.0, steer = 0.0, handbrake = false}
	if "pad" in views:
		hud._set_pad(true)  # legend and arm hint in controller buttons
		hud.show_prompt("ROUTE SET · SHELTER 12\nFollow the arrow on the centre screen.", 30.0)
		await _view(out_dir, "hud_controller", cam, rest, 0.0, 0.0)
		hud._set_pad(false)
	if "route" in views:
		hud.show_prompt("ROUTE SET · SHELTER 12\nFollow the arrow on the centre screen. Robot arm: Tab · Drone: V.", 30.0)
		await _view(out_dir, "hud_route", cam, rest, 0.0, 0.0)
	if "caution" in views:
		hud.show_prompt("ICE DETECTED\nLonger braking distances. Steer into a slide to recover.", 30.0, Hud.Level.CAUTION)
		await _view(out_dir, "hud_caution", cam, rest, 0.0, 0.0)
	rover.input_override = func() -> Dictionary:
		return {accelerate = 0.0, reverse = 0.0, steer = 0.0, handbrake = true}
	if "arm" in views:
		# In the salvage yard, with crates in the arm's reach.
		var yard: Node3D = roads.get_node("Site_yard")
		_put(rover, yard.global_position + Vector3(0, 0.6, 0), b)
		await _frames(120)
		hud.show_prompt("FUEL TRANSFERRED · 20.0 L\nCrate emptied.", 30.0)
		hud.arm_panel.open()
		await _view(out_dir, "hud_arm_menu", cam, rest, 0.0, 0.0)
		hud.arm_panel.close()
	if "warning" in views:
		hud.show_prompt("OUT OF FUEL · NO FLARES\nEngine stopped. Cabin heating off.", 30.0, Hud.Level.WARNING)
		hud.set_status("HEATING OFF   ·   CABIN -9 °C   ·   O₂ 19.4 %", Color("7fd8f0").lerp(Color("ff7a59"), 0.4))
		await _view(out_dir, "hud_warning", cam, rest, 0.0, 0.0)
		hud.set_status("")
	if "glance" in views:
		hud.show_prompt("ROUTE SET · SHELTER 12\nFollow the arrow on the centre screen.", 30.0)
		await _view(out_dir, "hud_glance_right", cam, rest, -45.0, -4.0)
	if "flat" in views:
		var img := hud.head_up_viewport().get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		var bg := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
		bg.fill(Color(0.03, 0.04, 0.06))
		bg.blend_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ZERO)
		bg.save_png(out_dir.path_join("hud_flat.png"))
	quit(0)


func _view(dir: String, name: String, cam: Camera3D, rest: Transform3D, yaw: float, pitch: float) -> void:
	var b := rest.basis * Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(pitch))
	cam.transform = Transform3D(b, rest.origin)
	await _frames(30)
	var path := dir.path_join(name + ".png")
	root.get_texture().get_image().save_png(path)
	print("saved ", path)


func _put(rover: Rover, at: Vector3, look: Vector3) -> void:
	var d := look - at
	d.y = 0.0
	rover.global_transform = Transform3D(Basis.looking_at(-d.normalized()), at)
	rover.linear_velocity = Vector3.ZERO
	rover.angular_velocity = Vector3.ZERO
	rover.get_node("RoverCondition").settle()


func _frames(n: int) -> void:
	for i in n:
		await process_frame
