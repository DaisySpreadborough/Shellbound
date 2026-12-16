class_name TowerModel
extends RefCounted
## A tower that holds up the roof, modelled ground to roof (art/blender/tower.py): domed
## foundation and buttresses, a plated trunk with sixteen piers, ring girders, lit window
## bands and service platforms, flaring at the top into the roof, where its piers become
## the sky's sixteen roof beams. A crown of thin spires stands round the foundation.
## Visual only. Used by the test track's scenery, by each tower near the rover in a
## generated region (TowerSite) and, as the light far model, for every other tower.
## Shaded with the sky's own haze (art/world/tower.gdshader) so it fades into the roof.

## The model is built for this trunk radius and roof height; build() scales it.
const MODEL_RADIUS := 220.0
const MODEL_ROOF := 6000.0
## The near model shows within this distance of the camera, the far one beyond it.
const SWAP_M := 5000.0


## The foundation's radius for a trunk of radius r (the dome's footprint).
static func dome_radius(r: float) -> float:
	return r * 3.2


## A new "Tower" node, its base at the origin. `crown_seed` varies the spires. `roof_h`
## is the roof's height (the sky's roof_height). `turn` is the sky's turn for this tower
## (radians from +X toward +Z to its nearest neighbour), so the piers meet the roof's
## beams. `far` builds the light model, shown only beyond SWAP_M; the near one only
## within it. `_h` and `_env` are unused (the model always reaches the roof, and hazes
## itself as the sky does).
static func build(r: float, _h: float, crown_seed := 3, roof_h := MODEL_ROOF, _env: Environment = null,
		turn := 0.0, far := false) -> Node3D:
	var tower := Node3D.new()
	tower.name = "TowerFar" if far else "Tower"
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = PropLibrary.mesh("TowerFar" if far else "TowerNear", {bend = false, sky_fog = true})
	body.scale = Vector3(r / MODEL_RADIUS, roof_h / MODEL_ROOF, r / MODEL_RADIUS)
	body.rotation.y = -turn
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.extra_cull_margin = 200.0
	if far:
		body.visibility_range_begin = SWAP_M
	else:
		body.visibility_range_end = SWAP_M
	tower.add_child(body)
	if far:
		return tower

	# A crown of thinner spires around the foundation.
	var metal := PropLibrary.material("t_pier", {bend = false, sky_fog = true, obj_top = 1.0, obj_bottom = -1.0})
	var rng := RandomNumberGenerator.new()
	rng.seed = crown_seed
	for i in 11:
		var a := TAU * i / 11.0 + rng.randf_range(-0.2, 0.2)
		var d := rng.randf_range(1.8, 3.0) * r
		var sh := rng.randf_range(0.25, 0.6) * 1500.0 * roof_h / MODEL_ROOF
		var s := CylinderMesh.new()
		s.bottom_radius = rng.randf_range(14.0, 26.0)
		s.top_radius = 1.0
		s.height = sh
		s.radial_segments = 8
		s.material = metal
		var m := MeshInstance3D.new()
		m.mesh = s
		m.position = Vector3(sin(a) * d, r * 0.4 + sh / 2.0, cos(a) * d)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visibility_range_end = SWAP_M
		tower.add_child(m)
	return tower


## The sky's turn for a tower at `at` among `others` (map or world x,z): the angle to the
## nearest other tower, 0 when there's none.
static func turn_toward(at: Vector2, others: Array) -> float:
	var best := INF
	var turn := 0.0
	for o: Vector2 in others:
		var d := at.distance_to(o)
		if d > 1.0 and d < best:
			best = d
			turn = atan2(o.y - at.y, o.x - at.x)
	return turn
