shader_type spatial;
// Cabin windows: clear glass with dust that builds up toward the edges and the
// bottom, smears and fine scratches from a CC0 grime map, and (on the windscreen)
// the two arcs the wipers keep cleaner. RoverCabin drives `dust` and `wiped`.

render_mode blend_mix, cull_disabled, depth_draw_never, specular_schlick_ggx;

uniform vec2 size = vec2(1.8, 0.8);          // glass size in metres
uniform sampler2D grime_tex : hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float dust : hint_range(0.0, 1.5) = 0.6;   // how dirty the glass is overall
uniform bool has_wipers = false;
uniform float wiped : hint_range(0.0, 1.0) = 0.75; // how clean the wiper arcs are
// Wiper pivots in glass space (metres from the centre, +y up) and their sweep.
uniform vec2 pivot_a = vec2(0.48, -0.33);
uniform vec2 pivot_b = vec2(-0.35, -0.33);
uniform vec2 sweep_a = vec2(-48.0, 62.0); // degrees from +y, positive toward -x
uniform vec2 sweep_b = vec2(-52.0, 58.0);
uniform float blade_in = 0.08;
uniform float blade_out = 0.62;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int i = 0; i < 5; i++) { v += a * vnoise(p); p *= 2.03; a *= 0.5; }
	return v;
}

float arc(vec2 p, vec2 pivot, vec2 sweep) {
	vec2 d = p - pivot;
	float r = length(d);
	float ang = degrees(atan(-d.x, d.y));
	float radial = smoothstep(blade_in - 0.02, blade_in + 0.03, r) * smoothstep(blade_out + 0.03, blade_out - 0.03, r);
	float angular = smoothstep(sweep.x - 4.0, sweep.x + 2.0, ang) * smoothstep(sweep.y + 4.0, sweep.y - 2.0, ang);
	return radial * angular;
}

void fragment() {
	vec2 p = vec2(UV.x - 0.5, 0.5 - UV.y) * size;
	float edge = smoothstep(0.22, 0.0, min(size.x * 0.5 - abs(p.x), size.y * 0.5 - abs(p.y)));
	float bottom = smoothstep(0.1, -size.y * 0.5, p.y);
	vec4 grime = texture(grime_tex, p * 0.9);
	float d = fbm(p * 6.0) * (0.3 + 0.7 * max(edge, bottom * 0.85)) + grime.r * 0.35;
	d *= dust;
	if (has_wipers) {
		float a = max(arc(p, pivot_a, sweep_a), arc(p, pivot_b, sweep_b));
		d *= 1.0 - wiped * 0.85 * a;
		// The blade's edge leaves a thin line of dirt at the end of its arc.
		float rim = max(arc(p, pivot_a, sweep_a), arc(p, pivot_b, sweep_b));
		d += (rim * (1.0 - rim)) * 0.5 * dust * wiped;
	}
	float speck = step(0.985, hash(floor(p * 260.0))) * 0.5;
	ALBEDO = mix(vec3(0.55, 0.58, 0.6), vec3(0.6, 0.52, 0.43), clamp(d, 0.0, 1.0));
	ALPHA = clamp(0.04 + d * 0.3 + speck * 0.25 * dust + grime.g * 0.08, 0.0, 0.6);
	ROUGHNESS = mix(0.03, 0.6, clamp(d + grime.g * 0.4, 0.0, 1.0));
	METALLIC = 0.0;
	SPECULAR = 0.6;
}
