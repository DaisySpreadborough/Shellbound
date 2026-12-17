shader_type spatial;
// Damp tarmac with puddles that mirror the sky and the bollard lights.
// Puddles are placed in world space, so road pieces line up seamlessly.

#include "res://art/environment/noise.gdshaderinc"
#include "res://art/environment/curve.gdshaderinc"

uniform vec3 tar_color : source_color = vec3(0.13, 0.11, 0.14);
uniform vec3 wet_color : source_color = vec3(0.06, 0.05, 0.07);
uniform float dry_roughness = 0.62;
uniform float wet_roughness = 0.04;
// Fraction of the road covered by standing water.
uniform float puddle_amount : hint_range(0.0, 1.0) = 0.38;
uniform float puddle_scale = 0.18;
// Heavy traffic (TowerClues): polished wheel ruts down both lanes, holding water, and
// oil darkening the lane centres. UV.x runs 0..1 across the road.
uniform float ruts : hint_range(0.0, 1.0) = 0.0;
// Drips from the roof ringing out across the puddles.
uniform float ripples : hint_range(0.0, 1.0) = 1.0;
// Inside a freezer: white hoar frost over the ice, polished glassy down the wheel lanes,
// glinting as the eye moves.
uniform float frost : hint_range(0.0, 1.0) = 0.0;
// Inside an oven: cracks in the baked surface glowing orange.
uniform float heat : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Roads are only ever turned about the vertical, so local and world "down" agree.
	VERTEX.y -= sb_curve_drop(world_pos, CAMERA_POSITION_WORLD);
	world_pos.xz += sb_origin;
}

// Rings spreading from drips landing in a grid of cells (one drip a cell at a time):
// the ripples' slope, for the normal.
vec2 drip_slope(vec2 p, float t) {
	vec2 cell = floor(p / 1.6);
	vec2 centre = (cell + 0.25 + 0.5 * vec2(sb_hash(cell), sb_hash(cell + 7.1))) * 1.6;
	float age = fract(t * 0.45 + sb_hash(cell + 2.3));
	vec2 d = p - centre;
	float r = length(d);
	float front = age * 0.75;
	float env = (1.0 - age) * (1.0 - smoothstep(0.0, 0.25, abs(r - front))) * step(r, 0.78);
	float k = cos((r - front) * 40.0) * env;
	return d / max(r, 1e-3) * k;
}

void fragment() {
	vec2 p = world_pos.xz;
	float grain = sb_noise(p * 6.0) * 0.5 + sb_noise(p * 23.0) * 0.5;
	float n = sb_fbm(p * puddle_scale);
	float puddle = smoothstep(1.0 - puddle_amount, 1.0 - puddle_amount + 0.06, n);
	// A damp ring around each puddle.
	float damp = smoothstep(1.0 - puddle_amount - 0.15, 1.0 - puddle_amount, n);
	vec3 c = tar_color * (0.85 + grain * 0.3);
	c = mix(c, wet_color, damp * 0.6 + puddle * 0.4);
	float rough = mix(mix(dry_roughness, 0.25, damp), wet_roughness, puddle);
	if (ruts > 0.0) {
		float u = UV.x;
		float wander = (sb_noise(vec2(p.x + p.y, 0.0) * 0.05) - 0.5) * 0.03;
		float rut = 0.0;
		for (int k = 0; k < 4; k++) {
			float centre = (k < 2 ? 0.25 : 0.75) + (k % 2 == 0 ? -0.14 : 0.14) + wander;
			rut = max(rut, 1.0 - smoothstep(0.02, 0.055, abs(u - centre)));
		}
		rut *= ruts * (0.75 + 0.25 * grain);
		float oil = (1.0 - smoothstep(0.0, 0.08, min(abs(u - 0.25), abs(u - 0.75)))) * ruts;
		c = mix(c, wet_color * 0.7, rut * 0.75);
		c = mix(c, c * 0.6, oil * 0.6 * sb_fbm(p * 0.6));
		rough = mix(rough, wet_roughness * 2.0, rut * 0.8);
	}
	if (ripples > 0.0 && puddle > 0.01) {
		vec2 sl = drip_slope(p, TIME) + drip_slope(p + vec2(0.8, 0.55), TIME + 0.37);
		vec3 n = normalize(vec3(-sl.x * 0.12 * ripples * puddle, 1.0, -sl.y * 0.12 * ripples * puddle));
		NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	}
	if (frost > 0.0) {
		float u = UV.x;
		float lane = 0.0;
		for (int k = 0; k < 4; k++) {
			float centre = (k < 2 ? 0.25 : 0.75) + (k % 2 == 0 ? -0.14 : 0.14);
			lane = max(lane, 1.0 - smoothstep(0.03, 0.09, abs(u - centre)));
		}
		float hoar = smoothstep(0.3, 0.7, sb_fbm(p * 0.5) * 0.7 + grain * 0.3) * (1.0 - lane * 0.85);
		c = mix(c, vec3(0.9, 0.95, 0.98), hoar * frost);
		rough = mix(rough, 0.7, hoar * frost);
		rough = mix(rough, 0.03, lane * frost);
		vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
		float g = sb_hash(floor(p * 45.0) + floor(v.xz * 6.0) * 13.0);
		EMISSION = vec3(0.9, 0.96, 1.0) * step(0.995, g) * 3.0 * hoar * frost;
	}
	if (heat > 0.0) {
		float cr = abs(sb_fbm(p * 0.3) - 0.5);
		float crack = (1.0 - smoothstep(0.0, 0.012, cr)) * smoothstep(0.4, 0.6, sb_fbm(p * 0.05 + 3.0));
		float pulse = 0.65 + 0.35 * sin(TIME * 0.8 + sb_fbm(p * 0.03) * 10.0);
		c = mix(c, c * 0.5, crack);
		EMISSION = vec3(1.0, 0.35, 0.08) * crack * heat * 2.5 * pulse;
	}
	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = mix(0.5, 0.7, puddle);
}
