shader_type spatial;
// Flat test ground: dusty soil with darker damp patches, plus faint 10 m and 100 m
// grid lines so speed still reads clearly.

#include "res://art/environment/noise.gdshaderinc"

uniform vec3 base_color : source_color = vec3(0.30, 0.24, 0.30);
uniform vec3 dark_color : source_color = vec3(0.19, 0.15, 0.20);
uniform vec3 moss_color : source_color = vec3(0.30, 0.27, 0.22);
uniform vec3 minor_color : source_color = vec3(0.40, 0.33, 0.42);
uniform vec3 major_color : source_color = vec3(0.96, 0.64, 0.35);
uniform float minor_spacing = 10.0;
uniform float major_spacing = 100.0;
uniform float grid_strength : hint_range(0.0, 1.0) = 0.45;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid(vec2 p, float spacing) {
	vec2 g = abs(fract(p / spacing - 0.5) - 0.5) / fwidth(p / spacing);
	return 1.0 - clamp(min(g.x, g.y), 0.0, 1.0);
}

void fragment() {
	vec2 p = world_pos.xz;
	float big = sb_fbm(p * 0.012);
	float mid = sb_fbm(p * 0.09);
	float fine = sb_noise(p * 3.0);
	vec3 c = mix(base_color, moss_color, smoothstep(0.45, 0.75, big) * 0.6);
	float damp = smoothstep(0.55, 0.7, mid * 0.6 + big * 0.4);
	c = mix(c, dark_color, damp * 0.8);
	c *= 0.9 + fine * 0.2;
	c = mix(c, minor_color, grid(p, minor_spacing) * 0.8 * grid_strength);
	c = mix(c, major_color, grid(p, major_spacing) * 0.7 * grid_strength);
	ALBEDO = c;
	ROUGHNESS = mix(0.95, 0.35, damp);
}
