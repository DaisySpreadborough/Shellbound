shader_type spatial;
// Plain lit or glowing parts for generated roadside props (reflector posts) that curve
// with the planet like the ground beneath them.

#include "res://art/environment/curve.gdshaderinc"

uniform vec3 albedo : source_color = vec3(0.17, 0.14, 0.19);
uniform vec3 emission : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform float roughness = 0.6;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y -= sb_curve_drop(w, CAMERA_POSITION_WORLD);
}

void fragment() {
	ALBEDO = albedo;
	ROUGHNESS = roughness;
	EMISSION = emission * emission_energy;
}
