class_name TowerSite
extends Node3D
## One tower in a generated region, close enough to need real geometry: the TowerModel,
## a collider round its foundation, and the ramp gate at the end of the road from its
## base shelter. Only the true tower's ramp is open: driving into it wins the run (a
## GoalZone). The others are sealed, or buried under fallen roof. From afar nothing says
## which is which; up close the gate shows it (TowerClues): the tower's mark over the
## lintel, lamps lit or dead, the cable trays ending at a junction cabinet on the true one.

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
## The tower's TowerMarks symbol, "open" / "sealed" / "collapsed", and whether cable
## trays run up the ramp road to it.
var mark := 0
var ramp_state := "sealed"
var cabled := false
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
	_build_clues(gate, metal)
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


## The tower's mark on a board over the gate, the pylon lamps, and what blocks a false
## ramp or powers the true one.
func _build_clues(gate: Node3D, metal: Material) -> void:
	var lit := ramp_state == "open"
	var board := MeshInstance3D.new()
	board.name = "MarkBoard"
	var bm := BoxMesh.new()
	bm.size = Vector3(7.0, 7.0, 0.5)
	bm.material = metal
	board.mesh = bm
	board.position = Vector3(0.0, 22.5, 0.0)
	gate.add_child(board)
	var plate := TowerMarks.plate(mark, 6.0, AMBER if lit else Color(0.75, 0.7, 0.62), 2.0 if lit else 0.0)
	plate.name = "Mark"
	plate.position = Vector3(0.0, 22.5, -0.27)
	plate.rotation.y = PI  # faces the road, like the sign
	gate.add_child(plate)
	for x: float in [-9.0, 9.0]:
		var head := MeshInstance3D.new()
		head.name = "Lamp"
		var hm := BoxMesh.new()
		hm.size = Vector3(1.4, 0.7, 1.0)
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.9, 0.95, 1.0) if lit else Color(0.12, 0.11, 0.13)
		if lit:
			m.emission_enabled = true
			m.emission = Color(0.8, 0.9, 1.0)
			m.emission_energy_multiplier = 6.0
		hm.material = m
		head.mesh = hm
		head.position = Vector3(x, 15.0, -1.2)
		gate.add_child(head)
		if lit:
			var light := OmniLight3D.new()
			light.light_color = Color(0.8, 0.9, 1.0)
			light.light_energy = 3.0
			light.omni_range = 40.0
			light.position = Vector3(x, 14.0, -2.5)
			gate.add_child(light)
	if ramp_state == "collapsed":
		var rubble := MeshInstance3D.new()
		rubble.name = "Rubble"
		rubble.mesh = PropLibrary.mesh("ClueRubble", {bend = false})
		# Spilling forward through the gate, over the bar.
		rubble.position = Vector3(0.0, 0.0, 9.0)
		rubble.rotation.y = 0.4
		rubble.scale = Vector3(1.4, 1.6, 1.4)
		gate.add_child(rubble)
		var body := StaticBody3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = 12.0
		shape.height = 10.0
		var col := CollisionShape3D.new()
		col.shape = shape
		col.position = Vector3(0.0, 5.0, 9.0)
		body.add_child(col)
		gate.add_child(body)
	if cabled:
		var box := MeshInstance3D.new()
		box.name = "Junction"
		box.mesh = PropLibrary.mesh("ClueJunction", {bend = false})
		box.position = Vector3(5.6, 0.0, 1.8)
		gate.add_child(box)
