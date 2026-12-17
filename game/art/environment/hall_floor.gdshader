shader_type spatial;
// The floors of the giant halls (RegionWorld chunks inside an IndustrialHall).
// Freezer: frost-white ice, rough and sparkling, with clear glassy patches that mirror
//   the strip lights and a web of cracks.
// Oven: dark steel plates, heat-tinted straw and blue, their seams glowing and slowly
//   pulsing orange.
// World-space patterns, so chunks line up. Curves with the planet.

#include "res://art/environment/noise.gdshaderinc"
#include "res://art/environment/curve.gdshaderinc"

uniform bool oven = false;
uniform vec3 frost_color : source_color = vec3(0.86, 0.92, 0.96);
uniform vec3 ice_color : source_color = vec3(0.42, 0.62, 0.74);
uniform float sparkle = 3.0;
uniform vec3 plate_color : source_color = vec3(0.17, 0.14, 0.13);
uniform vec3 seam_glow : source_color = vec3(1.0, 0.36, 0.08);
uniform float glow_energy = 3.0;
uniform float plate_size = 9.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y -= sb_curve_drop(world_pos, CAMERA_POSITION_WORLD);
	world_pos.xz += sb_origin;
}

// Distance to the nearest crack in a web of irregular cells (m), and the cell's id.
vec2 cracks(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	float id = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = vec2(sb_hash(i + g), sb_hash(i + g + 19.7));
			float d = length(g + o - f);
			if (d < d1) {
				d2 = d1;
				d1 = d;
				id = sb_hash(i + g + 3.3);
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	return vec2(d2 - d1, id);
}

void fragment() {
	vec2 p = world_pos.xz;
	float big = sb_fbm(p * 0.02);
	float mid = sb_fbm(p * 0.15 + 4.0);
	if (!oven) {
		// Clear ice where the frost has been worn or melted away.
		float clear = smoothstep(0.5, 0.62, big * 0.6 + mid * 0.4);
		vec2 cr = cracks(p * 0.12);
		float crack = (1.0 - smoothstep(0.0, 0.03, cr.x)) * clear;
		vec3 c = mix(frost_color * (0.92 + 0.1 * sb_noise(p * 4.0)), ice_color * (0.8 + 0.3 * cr.y), clear);
		c = mix(c, ice_color * 0.55, crack * 0.6);
		ALBEDO = c;
		ROUGHNESS = mix(0.55, 0.03, clear);
		SPECULAR = mix(0.4, 0.75, clear);
		// Frost crystals glint as the eye moves.
		vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
		float g = sb_hash(floor(p * 40.0) + floor(v.xz * 6.0) * 13.0);
		EMISSION = frost_color * step(0.996, g) * sparkle * (1.0 - clear);
	} else {
		vec2 cell = floor(p / plate_size);
		vec2 f = abs(fract(p / plate_size) - 0.5) * plate_size;  // m from the plate's middle
		float edge = plate_size * 0.5 - max(f.x, f.y);           // m to the nearest seam
		float seam = 1.0 - smoothstep(0.02, 0.07, edge);
		float id = sb_hash(cell);
		// Temper colours where the plates have run hottest.
		float temper = sb_fbm(p * 0.05 + id * 3.0);
		vec3 c = plate_color * (0.8 + 0.4 * id);
		c = mix(c, vec3(0.32, 0.25, 0.14), smoothstep(0.45, 0.7, temper) * 0.6);
		c = mix(c, vec3(0.12, 0.13, 0.2), smoothstep(0.62, 0.8, temper) * 0.5);
		c *= 0.85 + 0.3 * sb_noise(p * 3.0);
		ALBEDO = c * (1.0 - seam * 0.7);
		ROUGHNESS = mix(0.45, 0.75, sb_noise(p * 0.8));
		METALLIC = 0.6;
		// The seams glow, brighter in slow waves that roll across the floor.
		float pulse = 0.6 + 0.4 * sin(TIME * 0.7 + big * 12.0);
		float hot = smoothstep(0.45, 0.8, big + 0.25 * id);
		EMISSION = seam_glow * glow_energy * (seam * hot * pulse + hot * 0.03);
	}
}
