shader_type fog;
// Dust hanging low over the ground round the rover (Atmosphere): thickest at the
// bottom of the volume, thinning upward, in slow drifting banks. Lit by the roof light,
// the lamps and the headlights through Godot's volumetric fog.

#include "res://art/environment/noise.gdshaderinc"

uniform float density : hint_range(0.0, 0.2) = 0.02;
uniform vec3 albedo : source_color = vec3(0.86, 0.82, 0.84);
// Metres over which the haze thins upward from the volume's floor.
uniform float falloff = 7.0;
// Size of the drifting banks (m) and how fast the air moves (m/s).
uniform float bank_size = 38.0;
uniform vec2 drift = vec2(1.4, 0.5);
// sb_origin keeps the banks put in the world when the floating origin moves.
global uniform vec2 sb_origin;

void fog() {
	vec3 p = WORLD_POSITION;
	vec2 q = p.xz + sb_origin - drift * TIME;
	float h = UVW.y * SIZE.y;
	float banks = sb_fbm(q / bank_size + vec2(p.y * 0.04, 0.0));
	float wisps = sb_noise(q / (bank_size * 0.25) + vec2(TIME * 0.05));
	float n = smoothstep(0.35, 0.8, banks * 0.75 + wisps * 0.25);
	// Fade out at the volume's sides so its edges never show.
	vec2 e = abs(UVW.xz - 0.5) * 2.0;
	float edge = 1.0 - smoothstep(0.6, 1.0, max(e.x, e.y));
	DENSITY = density * exp(-h / falloff) * mix(0.1, 2.2, n) * edge;
	ALBEDO = albedo;
}
