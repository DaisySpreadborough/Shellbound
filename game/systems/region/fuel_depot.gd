class_name FuelDepot
extends Node3D
## A fuel depot off the road in a generated region: a squat tank with a pump and a cyan
## lamp mast. Stop beside the pump and press F (B on a gamepad) to pump fuel into the
## rover until the tank is full or the depot runs dry. Depots never refill: the stock
## lives in the RegionPlan's depot record, so it stays spent when the depot streams out
## and back in.

const CYAN := Color("7fd8f0")
const DRY := Color("ff7a59")

## The plan's record for this depot ({stock, capacity, dry, ...}); changed in place.
var record: Dictionary = {}
var pump_rate_lps := 4.0

var _rover: Rover
var _pumping := false
var _gauge: Label3D
var _lamp: OmniLight3D
var _prompted := false


func _ready() -> void:
	add_to_group(&"depot")
	_build()
	_refresh()


## Litres left in the depot.
func stock() -> float:
	return record.get("stock", 0.0)


func is_dry() -> bool:
	return stock() <= 0.05


## True while a rover is stopped at the pump.
func rover_parked() -> Rover:
	if _rover and _rover.linear_velocity.length() < 1.0:
		return _rover
	return null


## Start or stop pumping into the parked rover. Returns true if pumping started.
func toggle_pump() -> bool:
	if _pumping:
		_pumping = false
		_say("Pump stopped. %s" % _stock_text())
		return false
	if rover_parked() == null:
		return false
	if is_dry():
		_say("This depot is dry.")
		return false
	var fuel := _rover.get_node(^"FuelTank") as FuelTank
	if fuel.litres >= fuel.tuning.capacity_l - 0.05:
		_say("The tank is already full. %s" % _stock_text())
		return false
	_pumping = true
	_say("Pumping…")
	return true


## Move fuel for `delta` seconds (called each physics tick while pumping).
func pump(delta: float) -> float:
	if not _pumping or rover_parked() == null:
		_pumping = false
		return 0.0
	var fuel := _rover.get_node(^"FuelTank") as FuelTank
	var want := minf(pump_rate_lps * delta, stock())
	var got := fuel.refuel(want)
	record.stock = maxf(stock() - got, 0.0)
	if got < want - 1e-4 or is_dry():
		_pumping = false
		_say("%s Tank %.1f L." % ["The depot is dry now." if is_dry() else "The tank is full.", fuel.litres])
	_refresh()
	return got


func _physics_process(delta: float) -> void:
	if _pumping:
		pump(delta)
	elif _rover and not _prompted and rover_parked():
		_prompted = true
		_say("Fuel depot: %s Press F (B on a gamepad) to pump." % _stock_text() if not is_dry() else "Fuel depot: dry. Someone got here first.")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"interact") and rover_parked() and not get_tree().paused:
		toggle_pump()
		get_viewport().set_input_as_handled()


func _stock_text() -> String:
	return "about %d L left." % roundi(stock())


func _say(text: String) -> void:
	var hud := get_tree().get_first_node_in_group(&"hud") as Hud
	if hud:
		hud.show_prompt(text, 5.0)


func _refresh() -> void:
	if _gauge:
		_gauge.text = "FUEL\n%d L" % roundi(stock()) if not is_dry() else "FUEL\nDRY"
		_gauge.modulate = CYAN if not is_dry() else DRY
	if _lamp:
		_lamp.light_color = CYAN if not is_dry() else DRY


func _on_body_entered(body: Node3D) -> void:
	if body is Rover:
		_rover = body
		_prompted = false


func _on_body_exited(body: Node3D) -> void:
	if body == _rover:
		_rover = null
		_pumping = false


func _build() -> void:
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color("4a3f55")
	metal.metallic = 0.5
	metal.roughness = 0.5
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color("2b2330")
	var glow := StandardMaterial3D.new()
	var lit := CYAN if not is_dry() else DRY
	glow.albedo_color = lit
	glow.emission_enabled = true
	glow.emission = lit
	glow.emission_energy_multiplier = 4.0
	# A squat tank on a plinth, with a pump post beside it.
	var tank := CylinderMesh.new()
	tank.top_radius = 2.6
	tank.bottom_radius = 2.6
	tank.height = 6.0
	_solid(tank, Vector3(2.6, 6.0, 2.6), Vector3(-5.0, 3.6, 0.0), Basis(Vector3.FORWARD, PI / 2.0), metal)
	_solid(BoxMesh.new(), Vector3(7.0, 0.6, 4.0), Vector3(-5.0, 0.3, 0.0), Basis.IDENTITY, dark)
	_solid(BoxMesh.new(), Vector3(0.8, 2.0, 0.8), Vector3(-1.2, 1.0, 0.0), Basis.IDENTITY, metal)
	_mesh(BoxMesh.new(), Vector3(0.82, 0.3, 0.82), Vector3(-1.2, 1.7, 0.0), glow)
	# Lamp mast, to spot it from the road.
	var mast := CylinderMesh.new()
	mast.top_radius = 0.18
	mast.bottom_radius = 0.18
	mast.height = 16.0
	_mesh(mast, Vector3.ZERO, Vector3(-8.5, 8.0, 0.0), dark)
	var bulb := SphereMesh.new()
	bulb.radius = 0.55
	bulb.height = 1.1
	_mesh(bulb, Vector3.ZERO, Vector3(-8.5, 16.4, 0.0), glow)
	_lamp = OmniLight3D.new()
	_lamp.light_energy = 2.5
	_lamp.omni_range = 30.0
	_lamp.position = Vector3(-8.5, 16.0, 0.0)
	add_child(_lamp)
	_gauge = Label3D.new()
	_gauge.font_size = 110
	_gauge.pixel_size = 0.012
	_gauge.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_gauge.position = Vector3(-5.0, 8.4, 0.0)
	add_child(_gauge)
	# The pump's reach: stop in here.
	var area := Area3D.new()
	area.name = "Pump"
	area.monitorable = false
	var shape := BoxShape3D.new()
	shape.size = Vector3(10.0, 4.0, 12.0)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(4.0, 2.0, 0.0)
	area.add_child(col)
	add_child(area)
	area.body_entered.connect(_on_body_entered)
	area.body_exited.connect(_on_body_exited)


func _solid(mesh: PrimitiveMesh, size: Vector3, pos: Vector3, basis: Basis, mat: Material) -> void:
	var body := StaticBody3D.new()
	body.transform = Transform3D(basis, pos)
	var shape: Shape3D
	if mesh is CylinderMesh:
		var c := CylinderShape3D.new()
		c.radius = size.x
		c.height = size.y
		shape = c
	else:
		var b := BoxShape3D.new()
		b.size = size
		shape = b
		(mesh as BoxMesh).size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	mesh.material = mat
	var view := MeshInstance3D.new()
	view.mesh = mesh
	body.add_child(view)
	add_child(body)


func _mesh(mesh: PrimitiveMesh, size: Vector3, pos: Vector3, mat: Material) -> void:
	if mesh is BoxMesh:
		mesh.size = size
	mesh.material = mat
	var view := MeshInstance3D.new()
	view.mesh = mesh
	view.position = pos
	add_child(view)
