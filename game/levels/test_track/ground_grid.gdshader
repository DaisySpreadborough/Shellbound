shader_type spatial;
// Flat test ground: dusty base with 10 m and 100 m grid lines so speed reads clearly.

uniform vec3 base_color : source_color = vec3(0.32, 0.27, 0.33);
uniform vec3 minor_color : source_color = vec3(0.40, 0.34, 0.42);
uniform vec3 major_color : source_color = vec3(0.96, 0.64, 0.35);
uniform float minor_spacing = 10.0;
uniform float major_spacing = 100.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid(vec2 p, float spacing) {
	vec2 g = abs(fract(p / spacing - 0.5) - 0.5) / fwidth(p / spacing);
	return 1.0 - clamp(min(g.x, g.y), 0.0, 1.0);
}

void fragment() {
	vec3 c = base_color;
	c = mix(c, minor_color, grid(world_pos.xz, minor_spacing) * 0.8);
	c = mix(c, major_color, grid(world_pos.xz, major_spacing) * 0.7);
	ALBEDO = c;
	ROUGHNESS = 0.95;
}
