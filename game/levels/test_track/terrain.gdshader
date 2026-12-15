shader_type spatial;
// Test terrain: dusty flats, rock on slopes, faint 10 m grid for judging speed and grade.

uniform vec3 dust : source_color = vec3(0.36, 0.29, 0.34);
uniform vec3 rock : source_color = vec3(0.27, 0.22, 0.29);
uniform vec3 grid_color : source_color = vec3(0.45, 0.37, 0.47);

#include "res://art/environment/noise.gdshaderinc"

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float grid(vec2 p, float spacing) {
	vec2 g = abs(fract(p / spacing - 0.5) - 0.5) / fwidth(p / spacing);
	return 1.0 - clamp(min(g.x, g.y), 0.0, 1.0);
}

void fragment() {
	float steep = smoothstep(0.92, 0.8, world_normal.y);
	vec2 p = world_pos.xz;
	vec3 c = mix(dust, rock, steep);
	c *= 0.82 + sb_fbm(p * 0.08) * 0.3 + sb_noise(p * 4.0) * 0.08;
	// Hollows stay damp.
	float damp = smoothstep(0.6, 0.75, sb_fbm(p * 0.05 + 4.0)) * (1.0 - steep);
	c = mix(c, c * 0.6, damp);
	c = mix(c, grid_color, grid(p, 10.0) * 0.3);
	ALBEDO = c;
	ROUGHNESS = mix(0.95, 0.4, damp);
}
