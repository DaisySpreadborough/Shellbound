shader_type sky;
// Sunset sky under the planet's shell: violet zenith, warm horizon, a low sun,
// drifting cloud bands, and the shell's ribs and glass panels arching overhead.
// The tower's trunk carries on above its 3D model all the way up into the roof,
// and the shell's ribs branch out from where it meets the roof.
// The sun's position comes from the scene's first DirectionalLight3D. The tower
// uniforms are set by the level (scenery.gd) so the sky lines up with the model.

group_uniforms colours;
uniform vec3 zenith_color : source_color = vec3(0.20, 0.13, 0.30);
uniform vec3 horizon_color : source_color = vec3(0.95, 0.55, 0.48);
uniform vec3 sun_side_color : source_color = vec3(1.0, 0.62, 0.32);
uniform vec3 ground_color : source_color = vec3(0.20, 0.13, 0.18);
uniform vec3 sun_color : source_color = vec3(1.0, 0.86, 0.62);
uniform float sky_energy = 1.0;
uniform float horizon_sharpness = 3.0;

group_uniforms sun;
uniform float sun_disc_deg = 1.6;
uniform float sun_glow_power = 10.0;
uniform float sun_glow_strength = 0.55;
uniform float sun_disc_energy = 8.0;

group_uniforms clouds;
uniform vec3 cloud_lit_color : source_color = vec3(1.0, 0.70, 0.52);
uniform vec3 cloud_shadow_color : source_color = vec3(0.48, 0.33, 0.50);
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_scale = 1.6;
uniform vec2 cloud_drift = vec2(0.004, 0.002);

group_uniforms shell;
uniform vec3 rib_color : source_color = vec3(0.42, 0.30, 0.46);
uniform vec3 rib_rim_color : source_color = vec3(1.0, 0.78, 0.55);
// Ribs radiating from the tower's top, and rings around it.
uniform float spoke_count = 14.0;
uniform float ring_count = 9.0;
uniform float rib_width = 0.0025;
uniform float panel_count = 30.0;
uniform float panel_strength : hint_range(0.0, 1.0) = 0.12;
uniform float rib_strength : hint_range(0.0, 1.0) = 0.55;
// Ribs fade out this close to the horizon, where the haze swallows them.
uniform float shell_horizon_fade = 0.3;

group_uniforms tower;
// World position of the tower's base; matches the 3D model.
uniform vec3 tower_position = vec3(-1500.0, 0.0, 4300.0);
uniform float tower_radius = 220.0;
// Height of the roof where the tower joins it.
uniform float roof_height = 6000.0;
uniform vec3 tower_color : source_color = vec3(0.50, 0.36, 0.48);
uniform vec3 tower_shadow_color : source_color = vec3(0.30, 0.21, 0.32);
uniform vec3 tower_light_color : source_color = vec3(0.75, 0.91, 1.0);
// How much the trunk widens where it fans out into the roof (radians).
uniform float tower_flare = 0.22;
uniform float collar_size = 0.16;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * noise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

// Distance (in the line's own units) to the nearest grid line of a periodic coordinate.
float line_mask(float coord, float count, float width) {
	float d = abs(fract(coord * count + 0.5) - 0.5) / count;
	float aa = fwidth(coord) * 1.5 + 1e-5;
	return 1.0 - smoothstep(width, width + aa, d);
}

void sky() {
	vec3 dir = EYEDIR;
	vec3 sun_dir = LIGHT0_ENABLED ? LIGHT0_DIRECTION : normalize(vec3(0.3, 0.2, 1.0));
	float up = dir.y;
	float sun_dot = dot(dir, sun_dir);
	float sun_side = pow(max(dot(normalize(dir.xz + 1e-4), normalize(sun_dir.xz + 1e-4)), 0.0), 2.0);

	// Base gradient: warm at the horizon, warmer toward the sun, violet overhead.
	float h = clamp(up, 0.0, 1.0);
	vec3 horizon = mix(horizon_color, sun_side_color, sun_side * 0.8);
	vec3 col = mix(horizon, zenith_color, pow(h, 1.0 / horizon_sharpness));

	// The shell's frame is centred on the point where the tower meets the roof.
	vec2 rel = tower_position.xz - POSITION.xz;
	float tower_dist = max(length(rel), 1.0);
	vec2 to_tower = rel / tower_dist;
	vec3 hub = normalize(vec3(rel.x, roof_height - POSITION.y, rel.y));
	float hub_angle = acos(clamp(dot(dir, hub), -1.0, 1.0));

	// Ribs: spokes out from the hub and rings around it, plus a fainter panel grid.
	// Skipped in the radiance pass, where it only adds noise.
	if (up > 0.0 && !AT_CUBEMAP_PASS) {
		vec3 ha = normalize(cross(hub, vec3(0.0, 1.0, 0.0)));
		vec3 hb = cross(ha, hub);
		float around = atan(dot(dir, ha), dot(dir, hb)) / TAU + 0.5;
		float ring = hub_angle / PI;
		float fade = smoothstep(0.0, shell_horizon_fade, up);
		float spokes = line_mask(around, spoke_count, rib_width * 0.5 / max(sin(hub_angle), 0.05));
		spokes *= smoothstep(collar_size, collar_size * 1.6, hub_angle);
		float ribs = max(spokes, line_mask(ring, ring_count, rib_width));
		float panels = max(line_mask(around, panel_count * 2.0, 0.0006 / max(sin(hub_angle), 0.05)),
				line_mask(ring, panel_count, 0.0012));
		vec3 rib = mix(rib_color, rib_rim_color, pow(max(sun_dot, 0.0), 3.0) * 0.8);
		col = mix(col, col * 0.75 + rib_rim_color * 0.08, panels * panel_strength * fade);
		col = mix(col, rib, ribs * rib_strength * fade);
	}

	// The tower's trunk, from the horizon up to the roof. Its apparent width follows
	// perspective so it lines up with the 3D model's top, then flares into the roof.
	if (up > -0.02) {
		vec3 side = normalize(vec3(-to_tower.y, 0.0, to_tower.x));
		float across = asin(clamp(dot(dir, side), -1.0, 1.0));
		float facing = dot(normalize(dir.xz + 1e-5), to_tower);
		float elev = asin(clamp(dir.y, -1.0, 1.0));
		float hub_elev = asin(hub.y);
		float half_w = atan(tower_radius * cos(elev) / tower_dist);
		float t = clamp(1.0 - (hub_elev - elev) / 0.35, 0.0, 1.0);
		half_w += tower_flare * t * t * t;
		float inside = (1.0 - smoothstep(half_w * 0.97, half_w, abs(across)))
				* step(0.0, facing) * step(elev, hub_elev);
		if (inside > 0.0) {
			float u = across / half_w;  // -1..1 across the trunk
			// Light from the sun's side, darker on the far side.
			float lit = clamp(0.5 + 0.5 * u * sign(dot(sun_dir, side)), 0.0, 1.0);
			vec3 trunk = mix(tower_shadow_color, tower_color, lit);
			// Lit seams running up the trunk and rings of windows.
			float seams = line_mask(u * 0.5 + 0.5, 6.0, 0.004);
			float rings = line_mask(elev, 6.0, 0.0012) * (1.0 - t);
			trunk = mix(trunk, tower_light_color * 1.2, max(seams * 0.25, rings * 0.4));
			// Thicker haze low down, where we look through more air.
			float haze = mix(0.45, 0.15, smoothstep(0.0, 0.6, elev));
			col = mix(col, mix(trunk, col, haze), inside);
		}
		// A dark collar where the trunk spreads into the roof.
		float collar = 1.0 - smoothstep(collar_size * 0.85, collar_size, hub_angle);
		col = mix(col, mix(tower_shadow_color, col, 0.2), collar * step(0.0, up));
	}

	// Clouds: a flat layer projected from above, drifting in front of the trunk.
	if (up > 0.0) {
		vec2 uv = dir.xz / (up + 0.12) * cloud_scale + TIME * cloud_drift;
		float n = fbm(uv);
		float c = smoothstep(1.0 - cloud_coverage, 1.0 - cloud_coverage + 0.35, n);
		c *= smoothstep(0.0, 0.25, up);
		float lit = clamp(0.35 + 0.65 * (sun_dot * 0.5 + 0.5) + (n - 0.5), 0.0, 1.0);
		vec3 cloud = mix(cloud_shadow_color, cloud_lit_color, lit);
		cloud += sun_color * pow(max(sun_dot, 0.0), 12.0) * 0.6;
		col = mix(col, cloud, c * 0.85);
	}

	// Below the horizon: dark ground, hazed toward the horizon.
	if (up < 0.0) {
		col = mix(horizon, ground_color, smoothstep(0.0, 0.25, -up));
	}

	// Sun glow and disc.
	float glow = pow(max(sun_dot, 0.0), sun_glow_power) * sun_glow_strength
			+ pow(max(sun_dot, 0.0), sun_glow_power * 12.0) * sun_glow_strength * 2.0;
	col += sun_color * glow * mix(0.35, 1.0, sun_side);
	float disc = smoothstep(cos(radians(sun_disc_deg)), cos(radians(sun_disc_deg * 0.85)), sun_dot);
	col += sun_color * disc * sun_disc_energy;

	COLOR = col * sky_energy;
}
