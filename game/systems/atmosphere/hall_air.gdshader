shader_type fog;
// The air inside a giant hall (IndustrialHall), a box the size of the hall.
// Freezer: cold mist pooled on the ice, rolling slowly, thin frozen haze above.
// Oven: hot haze, thick and glowing near the heating elements under the roof and over
// the plates, rising and flickering.

#include "res://art/environment/noise.gdshaderinc"

uniform bool oven = false;
uniform float density : hint_range(0.0, 0.3) = 0.03;
uniform vec3 albedo : source_color = vec3(0.85, 0.93, 1.0);
uniform vec3 glow : source_color = vec3(1.0, 0.42, 0.12);
uniform float glow_energy = 0.0;
// Metres of thick mist on the floor.
uniform float floor_layer = 3.5;
global uniform vec2 sb_origin;

void fog() {
	vec3 p = WORLD_POSITION;
	vec2 q = p.xz + sb_origin;
	float h = UVW.y * SIZE.y;
	float top = SIZE.y - h;
	vec2 e = abs(UVW.xz - 0.5) * 2.0;
	float edge = 1.0 - smoothstep(0.92, 1.0, max(e.x, e.y));
	if (oven) {
		// Heat rises: the noise climbs with time, and the air is thickest under the coils.
		float n = sb_fbm(vec2(q.x, q.y) * 0.03 + vec2(0.0, -TIME * 0.12) + vec2(h * 0.05, 0.0));
		float swirl = sb_noise(vec2(q.x * 0.08 + h * 0.06, q.y * 0.08 - TIME * 0.4));
		float under_coils = exp(-top / 14.0);
		float over_plate = exp(-h / floor_layer);
		float d = 0.35 + 0.9 * n + 0.6 * swirl;
		DENSITY = density * d * (0.5 + under_coils * 1.6 + over_plate * 1.2) * edge;
		ALBEDO = albedo;
		float flicker = 0.75 + 0.25 * sb_noise(vec2(q.x * 0.02, TIME * 0.9 + q.y * 0.02));
		EMISSION = glow * glow_energy * (under_coils * 1.2 + over_plate * 0.8 + 0.15) * flicker * swirl;
	} else {
		// Cold air rolls along the floor in slow, heavy banks.
		vec2 roll = vec2(TIME * 0.6, TIME * 0.25);
		float banks = sb_fbm(q * 0.025 + roll * 0.02);
		float curl = sb_noise(q * 0.12 + vec2(sin(TIME * 0.2 + q.y * 0.01), TIME * 0.1));
		float mist = exp(-h / floor_layer) * smoothstep(0.2, 0.8, banks * 0.7 + curl * 0.3);
		DENSITY = density * (0.25 + mist * 6.0) * edge;
		ALBEDO = albedo;
	}
}
