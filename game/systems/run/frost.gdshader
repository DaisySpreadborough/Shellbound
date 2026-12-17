shader_type canvas_item;
// Frost closing in from the edges of the windscreen as the cabin goes cold, with the
// light dimming as the air runs out. amount: 0 = warm, 1 = gone.

uniform float amount : hint_range(0.0, 1.0) = 0.0;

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

void fragment() {
	vec2 uv = UV;
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec2 c = (uv - 0.5) * vec2(aspect, 1.0);
	float edge = length(c) / length(vec2(aspect, 1.0) * 0.5);
	float n = noise(uv * vec2(aspect, 1.0) * 14.0) * 0.6 + noise(uv * vec2(aspect, 1.0) * 55.0) * 0.4;
	// The frost line moves in from the corners as amount grows.
	float reach = 1.05 - amount * 0.75;
	float frost = smoothstep(reach - 0.12, reach + 0.05, edge + (n - 0.5) * 0.35);
	vec3 ice = vec3(0.82, 0.9, 0.97);
	float dim = smoothstep(0.55, 1.0, amount) * 0.65;
	float a = clamp(frost * (0.35 + 0.5 * amount), 0.0, 0.92);
	vec3 col = mix(vec3(0.0), ice * (0.8 + 0.2 * n), a / max(a + dim, 0.001));
	COLOR = vec4(col, clamp(a + dim * (1.0 - a), 0.0, 1.0));
}
