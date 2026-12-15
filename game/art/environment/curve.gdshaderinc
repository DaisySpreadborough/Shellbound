// The planet's curvature and the floating origin, shared by world shaders.
// The level sets both globals (RegionWorld); elsewhere they stay 0 and nothing changes.
// Godot can't simulate a 2,440 km sphere, so the world is flat and each vertex is pulled
// down by distance^2 / (2 * radius) from the camera: the ground falls away over the
// horizon (about 3.1 km from the cab) and far towers lose their feet.

global uniform float sb_curve_radius;
// Where the world's origin sits on the map (wrapped), so patterns don't jump when the
// floating origin moves.
global uniform vec2 sb_origin;

// How far below the flat world a point appears, seen from `cam`.
float sb_curve_drop(vec3 world, vec3 cam) {
	if (sb_curve_radius <= 0.0) {
		return 0.0;
	}
	vec2 d = world.xz - cam.xz;
	return dot(d, d) / (2.0 * sb_curve_radius);
}
