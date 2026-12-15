// Small value-noise helpers shared by the environment shaders.

float sb_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float sb_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(sb_hash(i), sb_hash(i + vec2(1.0, 0.0)), u.x),
			mix(sb_hash(i + vec2(0.0, 1.0)), sb_hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float sb_fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * sb_noise(p);
		p = p * 2.07 + vec2(3.1, 7.7);
		a *= 0.5;
	}
	return v;
}
