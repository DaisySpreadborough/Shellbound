shader_type sky;
// Sunset sky under the planet's shell: violet zenith, warm horizon, a low sun,
// drifting cloud bands, and the shell's ribs and glass panels arching overhead.
// The sun's position comes from the scene's first DirectionalLight3D.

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
uniform float rib_count = 7.0;
uniform float rib_width = 0.0025;
uniform float panel_count = 26.0;
uniform float panel_strength : hint_range(0.0, 1.0) = 0.12;
uniform float rib_strength : hint_range(0.0, 1.0) = 0.55;
// Ribs fade out this close to the horizon, where the haze swallows them.
uniform float shell_horizon_fade = 0.3;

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

	// Clouds: a flat layer projected from above.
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

	// The shell: ribs are great circles meeting at two poles on the horizon, plus a
	// fainter panel grid between them. Skip this in the radiance pass, it only adds noise there.
	if (up > 0.0 && !AT_CUBEMAP_PASS) {
		vec3 axis = normalize(vec3(1.0, 0.0, 0.35));
		float along = asin(clamp(dot(dir, axis), -1.0, 1.0)) / PI + 0.5;  // 0..1 between the poles
		vec3 side = normalize(cross(axis, vec3(0.0, 1.0, 0.0)));
		float around = atan(dot(dir, side), dir.y) / PI + 0.5;
		float fade = smoothstep(0.0, shell_horizon_fade, up);
		float ribs = max(line_mask(along, rib_count, rib_width), line_mask(around, rib_count * 0.5, rib_width * 0.6));
		float panels = max(line_mask(along, panel_count, 0.0015), line_mask(around, panel_count * 0.5, 0.0015));
		vec3 rib = mix(rib_color, rib_rim_color, pow(max(sun_dot, 0.0), 3.0) * 0.8);
		col = mix(col, col * 0.75 + rib_rim_color * 0.08, panels * panel_strength * fade);
		col = mix(col, rib, ribs * rib_strength * fade);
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
