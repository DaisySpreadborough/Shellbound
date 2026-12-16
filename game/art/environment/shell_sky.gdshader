shader_type sky;
// The planet's roof: a grey shell covering the whole sky, with no sun. Its ribs
// radiate from where the tower meets the roof, with rings around that point, and
// a large lamp hangs at every place a rib crosses a ring. Haze thickens toward
// the horizon. The tower's trunk carries on above its 3D model up into the roof.
// The tower uniforms are set by the level (scenery.gd) so the sky lines up with the model.

group_uniforms colours;
uniform vec3 roof_color : source_color = vec3(0.46, 0.44, 0.48);
uniform vec3 roof_shadow_color : source_color = vec3(0.30, 0.28, 0.33);
uniform vec3 haze_color : source_color = vec3(0.66, 0.61, 0.64);
uniform vec3 ground_color : source_color = vec3(0.20, 0.18, 0.21);
uniform float sky_energy = 1.0;
// How quickly the haze gives way to the roof going up.
uniform float haze_height : hint_range(0.01, 1.0) = 0.22;

group_uniforms shell;
uniform vec3 rib_color : source_color = vec3(0.20, 0.19, 0.23);
uniform float spoke_count = 14.0;
uniform float ring_count = 9.0;
uniform float rib_width = 0.0025;
uniform float panel_count = 30.0;
uniform float panel_strength : hint_range(0.0, 1.0) = 0.25;
uniform float rib_strength : hint_range(0.0, 1.0) = 0.8;

group_uniforms lamps;
uniform vec3 lamp_color : source_color = vec3(1.0, 0.88, 0.70);
// Angular radius of each lamp's bright core, in radians.
uniform float lamp_size = 0.008;
uniform float lamp_energy = 14.0;
// Soft glow around each lamp, lighting the roof panels near it.
uniform float lamp_glow_size = 0.06;
uniform float lamp_glow_strength = 0.7;

group_uniforms tower;
// World position of the tower's base; matches the 3D model.
uniform vec3 tower_position = vec3(-1500.0, 0.0, 4300.0);
uniform float tower_radius = 220.0;
// Height of the roof where the tower joins it.
uniform float roof_height = 6000.0;
uniform vec3 tower_color : source_color = vec3(0.42, 0.40, 0.45);
uniform vec3 tower_shadow_color : source_color = vec3(0.24, 0.22, 0.27);
uniform vec3 tower_light_color : source_color = vec3(0.75, 0.91, 1.0);
// How much the trunk widens where it fans out into the roof (radians).
uniform float tower_flare = 0.22;
// Other towers in a generated region, drawn as trunks only: (x, z, radius, unused).
uniform int far_tower_count = 0;
// Flare and collar size for the main tower (1 = as tuned for the test track's), and the
// distance at which another tower's are full size (they shrink with distance past it).
uniform float tower_spread = 1.0;
uniform float spread_distance = 4500.0;
uniform vec4 far_towers[7];
uniform float collar_size = 0.16;

// Mask for lines at every 1/count of a periodic coordinate, width in coordinate units.
float line_mask(float coord, float count, float width) {
	float d = abs(fract(coord * count + 0.5) - 0.5) / count;
	float aa = fwidth(coord) * 1.5 + 1e-5;
	return 1.0 - smoothstep(width, width + aa, d);
}

// One tower's trunk, from the horizon up to the roof. Its apparent width follows
// perspective so it lines up with the 3D model's top, then flares into the roof.
// `spread` shrinks the flare and collar for towers much further off than the test
// track's (their angular size is tuned for a tower about 4.5 km away).
vec3 draw_trunk(vec3 col, vec3 dir, vec3 eye, vec2 base, float radius, bool with_collar, float spread) {
	float up = dir.y;
	if (up <= -0.02) {
		return col;
	}
	vec2 rel = base - eye.xz;
	float tower_dist = max(length(rel), 1.0);
	vec2 to_tower = rel / tower_dist;
	vec3 hub = normalize(vec3(rel.x, roof_height - eye.y, rel.y));
	float hub_angle = acos(clamp(dot(dir, hub), -1.0, 1.0));
	vec3 side = normalize(vec3(-to_tower.y, 0.0, to_tower.x));
	float across = asin(clamp(dot(dir, side), -1.0, 1.0));
	float facing = dot(normalize(dir.xz + 1e-5), to_tower);
	float elev = asin(clamp(dir.y, -1.0, 1.0));
	float hub_elev = asin(hub.y);
	float half_w = atan(radius * cos(elev) / tower_dist);
	float t = clamp(1.0 - (hub_elev - elev) / 0.35, 0.0, 1.0);
	half_w += tower_flare * spread * t * t * t;
	float inside = (1.0 - smoothstep(half_w * 0.97, half_w, abs(across)))
			* step(0.0, facing) * step(elev, hub_elev);
	if (inside > 0.0) {
		float u = across / half_w;  // -1..1 across the trunk
		// Lit from the lamps above: brightest facing us, darker toward the edges.
		vec3 trunk = mix(tower_shadow_color, tower_color, sqrt(max(1.0 - u * u, 0.0)));
		float seams = line_mask(u * 0.5 + 0.5, 6.0, 0.004);
		float rings = line_mask(elev, 6.0, 0.0012) * (1.0 - t);
		trunk = mix(trunk, tower_light_color * 1.2, max(seams * 0.25, rings * 0.4));
		// Thicker haze low down, where we look through more air.
		trunk = mix(trunk, haze_color, mix(0.5, 0.15, smoothstep(0.0, 0.6, elev)));
		col = mix(col, trunk, inside);
	}
	// A dark collar where the trunk spreads into the roof.
	float collar = 1.0 - smoothstep(collar_size * spread * 0.85, collar_size * spread, hub_angle);
	if (with_collar) {
		col = mix(col, tower_shadow_color, collar * 0.8 * step(0.0, up));
	} else {
		col = mix(col, tower_shadow_color, collar * 0.6 * step(0.0, up));
	}
	return col;
}

void sky() {
	vec3 dir = EYEDIR;
	float up = dir.y;

	// The roof frame is centred on the point where the tower meets the roof.
	vec2 rel = tower_position.xz - POSITION.xz;
	float tower_dist = max(length(rel), 1.0);
	vec2 to_tower = rel / tower_dist;
	vec3 hub = normalize(vec3(rel.x, roof_height - POSITION.y, rel.y));
	float hub_angle = acos(clamp(dot(dir, hub), -1.0, 1.0));
	vec3 ha = normalize(cross(hub, vec3(0.0, 1.0, 0.0)));
	vec3 hb = cross(ha, hub);
	float around = atan(dot(dir, ha), dot(dir, hb)) / TAU + 0.5;
	float ring = hub_angle / PI;

	// How much haze lies between us and the roof in this direction.
	float haze = 1.0 - smoothstep(0.0, haze_height, max(up, 0.0));
	vec3 col = roof_color;

	if (up > 0.0 && !AT_CUBEMAP_PASS) {
		// Panels, darker in their middles, between faint seams.
		float seams = max(line_mask(around, panel_count * 2.0, 0.0006 / max(sin(hub_angle), 0.05)),
				line_mask(ring, panel_count, 0.0012));
		col = mix(col, roof_shadow_color, seams * panel_strength);
		// Ribs.
		float spokes = line_mask(around, spoke_count, rib_width * 0.5 / max(sin(hub_angle), 0.05));
		spokes *= smoothstep(collar_size * tower_spread, collar_size * tower_spread * 1.6, hub_angle);
		float ribs = max(spokes, line_mask(ring, ring_count, rib_width));
		col = mix(col, rib_color, ribs * rib_strength);
		// Lamps where spokes cross rings.
		float ka = around * spoke_count;
		float da = (ka - round(ka)) / spoke_count * TAU * sin(hub_angle);
		float kr = ring * ring_count;
		float dr = (kr - round(kr)) / ring_count * PI;
		float d = length(vec2(da, dr));
		float real = step(0.5, round(kr)) * step(collar_size * tower_spread * 1.4, hub_angle);
		float core = 1.0 - smoothstep(lamp_size * 0.8, lamp_size, d);
		float glow = exp(-d / lamp_glow_size) * lamp_glow_strength;
		col += lamp_color * (core * lamp_energy + glow) * real;
	} else if (up > 0.0) {
		// Radiance pass: the lamps' average light, so the scene's ambient feels lit from above.
		col = mix(roof_color, lamp_color, 0.25);
	}

	col = mix(col, haze_color, haze);

	// The tower's trunk, from the horizon up to the roof, then any other towers.
	col = draw_trunk(col, dir, POSITION, tower_position.xz, tower_radius, true, tower_spread);
	for (int i = 0; i < min(far_tower_count, 7); i++) {
		float d = length(far_towers[i].xy - POSITION.xz);
		col = draw_trunk(col, dir, POSITION, far_towers[i].xy, far_towers[i].z, false,
				clamp(spread_distance / d, 0.05, 1.0));
	}

	// Dark ground below the horizon.
	if (up < 0.0) {
		col = mix(haze_color, ground_color, smoothstep(0.0, 0.25, -up));
	}

	COLOR = col * sky_energy;
}
