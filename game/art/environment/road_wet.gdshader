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

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Roads are only ever turned about the vertical, so local and world "down" agree.
	VERTEX.y -= sb_curve_drop(world_pos, CAMERA_POSITION_WORLD);
	world_pos.xz += sb_origin;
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
	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = mix(0.5, 0.7, puddle);
}
