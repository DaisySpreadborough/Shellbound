shader_type spatial;
// Generated ground (RegionWorld chunks): dusty soil with darker damp patches and mossy
// hollows, rougher and darker in broken country near the towers. Curves with the planet.

#include "res://art/environment/noise.gdshaderinc"
#include "res://art/environment/curve.gdshaderinc"

uniform vec3 base_color : source_color = vec3(0.30, 0.24, 0.30);
uniform vec3 dark_color : source_color = vec3(0.19, 0.15, 0.20);
uniform vec3 moss_color : source_color = vec3(0.30, 0.27, 0.22);
uniform vec3 rough_color : source_color = vec3(0.23, 0.20, 0.25);
// 0 on open land, 1 in rough country (set per chunk).
uniform float roughness_mix : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_pos;
varying float slope_up;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	slope_up = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
	VERTEX.y -= sb_curve_drop(world_pos, CAMERA_POSITION_WORLD);
	world_pos.xz += sb_origin;
}

void fragment() {
	vec2 p = world_pos.xz;
	float big = sb_fbm(p * 0.012);
	float mid = sb_fbm(p * 0.09);
	float fine = sb_noise(p * 3.0);
	vec3 c = mix(base_color, moss_color, smoothstep(0.45, 0.75, big) * 0.6);
	float damp = smoothstep(0.55, 0.7, mid * 0.6 + big * 0.4);
	c = mix(c, dark_color, damp * 0.8);
	c = mix(c, rough_color, roughness_mix * (0.6 + 0.4 * sb_noise(p * 0.4)));
	c *= 0.9 + fine * 0.2;
	// Steeper ground is darker, so the hills read in the flat roof light.
	c *= mix(0.7, 1.0, smoothstep(0.75, 0.98, slope_up));
	ALBEDO = c;
	ROUGHNESS = mix(0.95, 0.35, damp * (1.0 - roughness_mix * 0.6));
}
