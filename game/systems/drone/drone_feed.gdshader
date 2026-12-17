shader_type canvas_item;
// The drone's view as a small camcorder's video feed: soft, slightly washed-out colour,
// grain, faint scanlines, colour fringing toward the edges, a dark lens vignette and the
// odd line of tracking wobble. `static_amount` washes it out to noise (launch, landing).

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float static_amount : hint_range(0.0, 1.0) = 0.0;
uniform float grain : hint_range(0.0, 0.3) = 0.07;
uniform float scanlines : hint_range(0.0, 0.5) = 0.12;
uniform float fringe : hint_range(0.0, 0.01) = 0.0025;
uniform float vignette : hint_range(0.0, 2.0) = 0.9;
uniform float saturation : hint_range(0.0, 1.5) = 0.72;
uniform vec3 tint = vec3(1.02, 1.0, 0.94);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float t = TIME;
	// A band of tracking wobble that drifts down the picture now and then.
	float band_y = fract(t * 0.07);
	float band = smoothstep(0.035, 0.0, abs(uv.y - band_y)) * step(0.55, fract(t * 0.13));
	uv.x += band * (hash(vec2(floor(uv.y * 240.0), floor(t * 30.0))) - 0.5) * 0.012;
	uv.x += static_amount * (hash(vec2(floor(uv.y * 120.0), floor(t * 24.0))) - 0.5) * 0.05;

	// Colour fringing, stronger toward the edges like a cheap lens.
	vec2 off = (uv - 0.5) * fringe * 2.0;
	vec3 col;
	col.r = texture(screen_tex, uv + off).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - off).b;

	// Washed-out video colour: lifted blacks, softer contrast, less saturation, warm tint.
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(luma), col, saturation);
	col = col * 0.9 + 0.045;
	col *= tint;

	// Scanlines locked to the screen's pixel rows.
	float line = 0.5 + 0.5 * sin(FRAGCOORD.y * 3.14159);
	col *= 1.0 - scanlines * line;

	// Grain, re-rolled every video frame (about 30 a second).
	float n = hash(floor(FRAGCOORD.xy * 0.5) + floor(t * 30.0) * 17.31);
	col += (n - 0.5) * grain;
	col = mix(col, vec3(n), static_amount * 0.85);

	// Lens vignette.
	vec2 v = (SCREEN_UV - 0.5) * vec2(1.0, 0.8);
	col *= clamp(1.0 - dot(v, v) * vignette * 1.6, 0.0, 1.0);

	COLOR = vec4(col, 1.0);
}
