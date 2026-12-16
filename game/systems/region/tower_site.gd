class_name TowerSite
extends Node3D
## One tower in a generated region, close enough to need real geometry: the TowerModel,
## a collider round its foundation, and the ramp gate at the end of the road from its
## base shelter. Only the true tower's ramp is open: driving into it wins the run (a
## GoalZone). The others are sealed. Nothing on the outside says which is which.

const AMBER := Color("f4a259")

var tower_name := "Tower"
var radius_m := 220.0
var model_height_m := 1500.0
## The roof's height, for the trunk to match the sky's.
var roof_height_m := 6000.0
## The sky's turn for this tower (TowerModel.turn_toward), so its piers meet the beams.
var turn := 0.0
var is_true := false
## Where the ramp gate stands, relative to the tower's base, and which way it faces out.
var ramp_offset := Vector3.ZERO
## The gate's GoalZone on the true tower (null on the others).
var goal: GoalZone


func _ready() -> void:
	add_to_group(&"tower")
	var model := TowerModel.build(radius_m, model_height_m, hash(tower_name) & 0xffff, roof_height_m, null, turn)
	add_child(model)
	# The foundation is solid: a squat cylinder inside the dome.
	var body := StaticBody3D.new()
	body.name = "Foundation"
	var shape := CylinderShape3D.new()
	shape.radius = TowerModel.dome_radius(radius_m) * 0.96
	shape.height = radius_m * 1.2
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)
	_build_gate()


func _build_gate() -> void:
	var gate := Node3D.new()
	gate.name = "Ramp"
	var out := Vector3(ramp_offset.x, 0.0, ramp_offset.z).normalized()
	gate.transform = Transform3D(Basis.looking_at(out, Vector3.UP), ramp_offset)
	add_child(gate)
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color("3a3046")
	metal.metallic = 0.5
	# Two pylons either side of the ramp mouth, and a lintel with the tower's name.
	for x: float in [-9.0, 9.0]:
		var p := MeshInstance3D.new()
		var m := BoxMesh.new()
		m.size = Vector3(2.0, 14.0, 2.0)
		m.material = metal
		p.mesh = m
		p.position = Vector3(x, 7.0, 0.0)
		gate.add_child(p)
	var lintel := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(20.0, 1.6, 2.0)
	lm.material = metal
	lintel.mesh = lm
	lintel.position = Vector3(0.0, 14.0, 0.0)
	gate.add_child(lintel)
	var sign := Label3D.new()
	sign.font_size = 150
	sign.pixel_size = 0.014
	sign.modulate = AMBER
	sign.position = Vector3(0.0, 16.4, 0.0)
	sign.rotation.y = PI  # readable from the road side
	gate.add_child(sign)
	if is_true:
		sign.text = "%s\nRAMP OPEN" % tower_name.to_upper()
		goal = GoalZone.new()
		goal.title = "The way up"
		goal.label = "%s ramp" % tower_name
		goal.radius = 8.0
		goal.beacon_height = 30.0
		goal.position = Vector3(0.0, 0.0, 6.0)
		gate.add_child(goal)
	else:
		sign.text = "%s\nRAMP SEALED" % tower_name.to_upper()
		var stripe := StandardMaterial3D.new()
		stripe.albedo_color = AMBER
		stripe.emission_enabled = true
		stripe.emission = AMBER
		stripe.emission_energy_multiplier = 1.5
		var bar := StaticBody3D.new()
		bar.position = Vector3(0.0, 2.5, 0.0)
		var bs := BoxShape3D.new()
		bs.size = Vector3(18.0, 5.0, 1.0)
		var bc := CollisionShape3D.new()
		bc.shape = bs
		bar.add_child(bc)
		var bv := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = bs.size
		bm.material = stripe
		bv.mesh = bm
		bar.add_child(bv)
		gate.add_child(bar)
