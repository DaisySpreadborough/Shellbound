shader_type spatial;
// A tower's 3D trunk, shaded exactly as the sky (shell_sky.gdshader, draw_trunk) paints
// the rest of the trunk above it, so there is no line where the model ends and the sky
// takes over. Both work from the view direction alone: the trunk is brightest facing the
// viewer, with lit seams and rings at fixed angles, and hazier near the horizon. Fog is
// left off here and the sky's share of it added by hand, as the sky gets it.
// Low down, where the 3D model is close enough to read as a building, real panel joints
// and window bands in metres fade in on top; they're gone well below the model's top.
render_mode unshaded, fog_disabled, cull_back;

uniform vec3 tower_color : source_color = vec3(0.42, 0.40, 0.45);
uniform vec3 tower_shadow_color : source_color = vec3(0.24, 0.22, 0.27);
uniform vec3 tower_light_color : source_color = vec3(0.75, 0.91, 1.0);
uniform vec3 haze_color : source_color = vec3(0.66, 0.61, 0.64);
uniform float sky_energy = 1.0;
uniform float roof_height = 6000.0;
uniform float tower_flare = 0.22;
uniform float spread_distance = 4500.0;
// The share of the environment's fog the sky gets (Environment.fog_sky_affect).
uniform vec3 fog_color : source_color = vec3(0.56, 0.52, 0.56);
uniform float fog_sky_affect = 0.0;
// Building detail: gone by this height (m above the base).
uniform float detail_top = 700.0;
uniform float panel_height = 36.0;
// The mesh's origin height above the tower's base (the trunk mesh is centred).
uniform float base_offset = 0.0;

varying vec3 wpos;
varying float lrad;
varying float ly;
varying float angle;

float line_mask(float coord, float count, float width) {
	float d = abs(fract(coord * count + 0.5) - 0.5) / count;
	float aa = fwidth(coord) * 1.5 + 1e-5;
	return 1.0 - smoothstep(width, width + aa, d);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	lrad = length(VERTEX.xz);
	ly = VERTEX.y + base_offset;
	angle = atan(VERTEX.z, VERTEX.x);
}

void fragment() {
	vec3 eye = CAMERA_POSITION_WORLD;
	vec3 dir = normalize(wpos - eye);
	vec3 base = MODEL_MATRIX[3].xyz;
	vec2 rel = base.xz - eye.xz;
	float dist = max(length(rel), 1.0);
	vec2 to_tower = rel / dist;
	vec3 side = normalize(vec3(-to_tower.y, 0.0, to_tower.x));
	float across = asin(clamp(dot(dir, side), -1.0, 1.0));
	float elev = asin(clamp(dir.y, -1.0, 1.0));
	vec3 hub = normalize(vec3(rel.x, roof_height - eye.y, rel.y));
	float hub_elev = asin(hub.y);
	float spread = clamp(spread_distance / dist, 0.05, 1.0);
	float half_w = atan(lrad * cos(elev) / dist);
	float t = clamp(1.0 - (hub_elev - elev) / 0.35, 0.0, 1.0);
	half_w += tower_flare * spread * t * t * t;
	float u = clamp(across / half_w, -1.0, 1.0);

	vec3 trunk = mix(tower_shadow_color, tower_color, sqrt(max(1.0 - u * u, 0.0)));
	float seams = line_mask(u * 0.5 + 0.5, 6.0, 0.004);
	float rings = line_mask(elev, 6.0, 0.0012) * (1.0 - t);
	trunk = mix(trunk, tower_light_color * 1.2, max(seams * 0.25, rings * 0.4));

	// Building detail low down: panel joints, ribs and lit window bands in metres.
	float near = 1.0 - smoothstep(detail_top * 0.45, detail_top, ly);
	if (near > 0.0) {
		float joints = line_mask(ly / panel_height, 1.0, 0.02);
		float ribs = line_mask(angle / 6.2832, 48.0, 0.0025);
		float band = line_mask(ly / 180.0, 1.0, 0.012);
		trunk *= 1.0 - (joints * 0.25 + ribs * 0.3) * near;
		trunk = mix(trunk, tower_light_color * 1.4, band * 0.6 * near);
	}

	// Thicker haze low down, where we look through more air (as the sky does).
	trunk = mix(trunk, haze_color, mix(0.5, 0.15, smoothstep(0.0, 0.6, elev)));
	vec3 col = trunk * sky_energy;
	col = mix(col, fog_color, fog_sky_affect);
	ALBEDO = col;
}
