shader_type sky;
// The planet's roof: a grey shell covering the whole sky, with no sun. Beams radiate
// from the top of every tower, with rings of cross beams around each, and a large lamp
// hangs at every place a beam crosses a ring. Heavier beams run from tower top to tower
// top, and a beam follows the line halfway between neighbouring towers where their
// frames meet. Haze thickens toward the horizon. Each tower's trunk carries on above
// its 3D model up into the roof.
// Beams and rings are laid out in metres on the roof plane (roof_height up), so they
// line up across towers and stay put as the camera moves.
// The tower uniforms are set by the level (scenery.gd) so the sky lines up with the model.

#include "res://art/environment/noise.gdshaderinc"

group_uniforms colours;
uniform vec3 roof_color : source_color = vec3(0.46, 0.44, 0.48);
uniform vec3 roof_shadow_color : source_color = vec3(0.30, 0.28, 0.33);
uniform vec3 haze_color : source_color = vec3(0.66, 0.61, 0.64);
uniform vec3 ground_color : source_color = vec3(0.20, 0.18, 0.21);
uniform float sky_energy = 1.0;
// How quickly the haze gives way to the roof going up.
uniform float haze_height : hint_range(0.01, 1.0) = 0.22;

group_uniforms shell;
uniform vec3 rib_color : source_color = vec3(0.20, 0.19, 0.23);
// Beams radiating from each tower top, and the spacing of the rings round it (m).
uniform float spoke_count = 16.0;
uniform float ring_spacing = 1100.0;
// Beam width on the roof (m). No beams or rings this close to a tower's centre, where
// its trunk flares into the roof.
uniform float rib_width = 64.0;
uniform float hub_radius = 650.0;
// Towers closer together than this are joined by heavier beams (0: no links).
uniform float link_distance = 0.0;
uniform float link_width = 150.0;
// Faint seams between roof panels (m).
uniform float panel_spacing = 275.0;
uniform float panel_strength : hint_range(0.0, 1.0) = 0.25;
uniform float rib_strength : hint_range(0.0, 1.0) = 0.95;
// Beams are deep girders seen from below: their undersides catch the lamps' light, their
// sides fall into shadow at the edges.
uniform vec3 rib_lit_color : source_color = vec3(0.4, 0.38, 0.4);
// Stains and plate-to-plate variation across the roof panels.
uniform float stain_strength : hint_range(0.0, 1.0) = 0.5;
// Roof further than this along the view (m) is mostly lost in the air.
uniform float air_reach = 26000.0;

group_uniforms lamps;
uniform vec3 lamp_color : source_color = vec3(1.0, 0.88, 0.70);
// Radius of each lamp's bright core on the roof (m).
uniform float lamp_size = 40.0;
uniform float lamp_energy = 10.0;
// Soft glow around each lamp, lighting the roof panels near it (m).
uniform float lamp_glow_size = 300.0;
uniform float lamp_glow_strength = 0.55;

// Tower clue (TowerClues): most lamps have failed, but a lit line runs along the beam
// from every tower's hub toward the true tower, whose own frame and links stay lit.
uniform bool clue_lamps = false;
uniform vec2 clue_tower = vec2(0.0);
// Share of the other lamps still burning.
uniform float lamp_alive : hint_range(0.0, 1.0) = 1.0;

group_uniforms light_shafts;
// Light from every roof lamp falls through the haze as a pale shaft that widens and
// fades on its way down. 0 samples turns them off (the Low quality preset).
uniform int shaft_samples : hint_range(0, 8) = 5;
uniform float shaft_energy = 2.0;
// Half-width of a shaft where it leaves the lamp (m), and how much it widens per metre down.
uniform float shaft_width = 45.0;
uniform float shaft_spread = 0.06;
// Metres below the roof over which a shaft fades out.
uniform float shaft_length = 2400.0;

group_uniforms tower;
// World position of the tower's base; matches the 3D model.
uniform vec3 tower_position = vec3(-1500.0, 0.0, 4300.0);
uniform float tower_radius = 220.0;
// Height of the roof where the tower joins it.
uniform float roof_height = 6000.0;
uniform vec3 tower_color : source_color = vec3(0.42, 0.40, 0.45);
uniform vec3 tower_shadow_color : source_color = vec3(0.24, 0.22, 0.27);
uniform vec3 tower_light_color : source_color = vec3(0.75, 0.91, 1.0);
// How much the trunk widens where it fans out into the roof (radians).
uniform float tower_flare = 0.22;
// Other towers in a generated region, drawn as trunks only: (x, z, radius, unused).
uniform int far_tower_count = 0;
// Flare and collar size for the main tower (1 = as tuned for the test track's), and the
// distance at which another tower's are full size (they shrink with distance past it).
uniform float tower_spread = 1.0;
uniform float spread_distance = 4500.0;
uniform vec4 far_towers[7];
uniform float collar_size = 0.16;
// Draw the towers' trunks in the sky. Off where every tower is a 3D model (TowerModel).
uniform bool draw_trunks = true;

// A beam of half-width `half_w` at distance `d` (m), antialiased for `px` metres a
// pixel, fading as it gets thinner than a pixel.
float beam(float d, float half_w, float px) {
	float m = 1.0 - smoothstep(max(half_w - px, 0.0), half_w + px, abs(d));
	return m * clamp(2.0 * half_w / max(px, 1e-3), 0.12, 1.0);
}

// Distance from p to the segment a-b, and how far along it (m).
vec2 segment(vec2 p, vec2 a, vec2 b) {
	vec2 ab = b - a;
	float len = max(length(ab), 1e-3);
	float t = clamp(dot(p - a, ab) / (len * len), 0.0, 1.0);
	return vec2(length(p - (a + ab * t)), t * len);
}

// Signed offset of x from the nearest multiple of `spacing`.
float periodic(float x, float spacing) {
	return (fract(x / spacing + 0.5) - 0.5) * spacing;
}

// Mask for lines at every 1/count of a periodic coordinate, width in coordinate units.
float line_mask(float coord, float count, float width) {
	float d = abs(fract(coord * count + 0.5) - 0.5) / count;
	float aa = fwidth(coord) * 1.5 + 1e-5;
	return 1.0 - smoothstep(width, width + aa, d);
}

// One tower's trunk, from the horizon up to the roof. Its apparent width follows
// perspective so it lines up with the 3D model's top, then flares into the roof.
// `spread` shrinks the flare and collar for towers much further off than the test
// track's (their angular size is tuned for a tower about 4.5 km away).
vec3 draw_trunk(vec3 col, vec3 dir, vec3 eye, vec2 base, float radius, bool with_collar, float spread) {
	float up = dir.y;
	if (up <= -0.02) {
		return col;
	}
	vec2 rel = base - eye.xz;
	float tower_dist = max(length(rel), 1.0);
	vec2 to_tower = rel / tower_dist;
	vec3 hub = normalize(vec3(rel.x, roof_height - eye.y, rel.y));
	float hub_angle = acos(clamp(dot(dir, hub), -1.0, 1.0));
	vec3 side = normalize(vec3(-to_tower.y, 0.0, to_tower.x));
	float across = asin(clamp(dot(dir, side), -1.0, 1.0));
	float facing = dot(normalize(dir.xz + 1e-5), to_tower);
	float elev = asin(clamp(dir.y, -1.0, 1.0));
	float hub_elev = asin(hub.y);
	float half_w = atan(radius * cos(elev) / tower_dist);
	float t = clamp(1.0 - (hub_elev - elev) / 0.35, 0.0, 1.0);
	half_w += tower_flare * spread * t * t * t;
	float inside = (1.0 - smoothstep(half_w * 0.97, half_w, abs(across)))
			* step(0.0, facing) * step(elev, hub_elev);
	if (inside > 0.0) {
		float u = across / half_w;  // -1..1 across the trunk
		// Lit from the lamps above: brightest facing us, darker toward the edges.
		vec3 trunk = mix(tower_shadow_color, tower_color, sqrt(max(1.0 - u * u, 0.0)));
		float seams = line_mask(u * 0.5 + 0.5, 6.0, 0.004);
		float rings = line_mask(elev, 6.0, 0.0012) * (1.0 - t);
		trunk = mix(trunk, tower_light_color * 1.2, max(seams * 0.25, rings * 0.4));
		// Thicker haze low down, where we look through more air.
		trunk = mix(trunk, haze_color, mix(0.5, 0.15, smoothstep(0.0, 0.6, elev)));
		col = mix(col, trunk, inside);
	}
	// A dark collar where the trunk spreads into the roof.
	float collar = 1.0 - smoothstep(collar_size * spread * 0.85, collar_size * spread, hub_angle);
	if (with_collar) {
		col = mix(col, tower_shadow_color, collar * 0.8 * step(0.0, up));
	} else {
		col = mix(col, tower_shadow_color, collar * 0.6 * step(0.0, up));
	}
	return col;
}

// The roof lamp nearest a point on the roof plane: its position (xy) and whether it
// still burns (z), the same layout the roof draws (spokes and rings round each tower;
// the lamps on tower-to-tower links are left out). w is 0 where there is no lamp.
vec4 nearest_lamp(vec2 q, vec2 towers[8], int count) {
	int home = 0;
	float d1 = 1e20;
	for (int i = 0; i < count; i++) {
		float d = distance(q, towers[i]);
		if (d < d1) {
			d1 = d;
			home = i;
		}
	}
	vec2 c = towers[home];
	float turn = 0.0;
	float best = 1e20;
	for (int i = 0; i < count; i++) {
		float d = distance(c, towers[i]);
		if (i != home && d < best) {
			best = d;
			turn = atan(towers[i].y - c.y, towers[i].x - c.x);
		}
	}
	vec2 rel = q - c;
	float spoke_gap = TAU / spoke_count;
	float spoke = round((atan(rel.y, rel.x) - turn) / spoke_gap);
	float ring = max(round(length(rel) / ring_spacing), 1.0);
	float r = ring * ring_spacing;
	if (r < hub_radius * 1.6) {
		return vec4(0.0);
	}
	float ang = spoke * spoke_gap + turn;
	vec2 at = c + vec2(cos(ang), sin(ang)) * r;
	float alive = 1.0;
	if (clue_lamps) {
		vec2 to_clue = clue_tower - c;
		float clue_spoke = round((atan(to_clue.y, to_clue.x) - turn) / spoke_gap);
		bool home_is_clue = length(to_clue) < 1.0;
		bool on_line = abs(mod(spoke - clue_spoke + spoke_count * 0.5, spoke_count) - spoke_count * 0.5) < 0.5;
		// The same hash the roof uses (its spoke there is unwrapped the same way).
		alive = (home_is_clue || on_line) ? 1.0 : step(sb_hash(vec2(spoke, ring) + vec2(turn * 37.0, length(to_clue) * 0.0013)), lamp_alive);
	}
	return vec4(at, alive, 1.0);
}

// Light scattered toward the eye by the shafts under the lamps near this ray. Candidate
// lamps are the nearest ones to points stepped back along the ray from where it meets
// the roof, closer together than the lamps, so no lamp near the ray is missed; each
// shaft is then measured where the ray passes closest to its axis. Shallow rays only
// reach the tops of the shafts within those steps, and fade smoothly where they stop.
float light_shafts(vec3 eye, vec3 dir, vec2 towers[8], int count) {
	const float STEP = 450.0;  // m along the ground between candidate points
	float total = 0.0;
	vec2 seen[16];
	int n_seen = 0;
	vec2 dh = dir.xz;
	float hl2 = max(dot(dh, dh), 1e-6);
	float hl = sqrt(hl2);
	float up = max(dir.y, 1e-4);
	float t_roof = (roof_height - eye.y) / up;
	int n = min(shaft_samples * 2, 16);
	float reach = min(float(n) * STEP * up / hl, shaft_length * 2.5);
	for (int k = 0; k < n; k++) {
		float t_k = t_roof - (float(k) + 0.25) * STEP / hl;
		if (t_k < 0.0) {
			break;
		}
		vec4 lamp = nearest_lamp(eye.xz + dh * t_k, towers, count);
		if (lamp.w < 0.5 || lamp.z < 0.5) {
			continue;
		}
		bool dup = false;
		for (int j = 0; j < n_seen; j++) {
			dup = dup || distance(seen[j], lamp.xy) < 1.0;
		}
		if (dup) {
			continue;
		}
		seen[n_seen] = lamp.xy;
		n_seen++;
		// Where the ray passes closest to the shaft's axis (no higher than the roof).
		float t = clamp(dot(lamp.xy - eye.xz, dh) / hl2, 0.0, t_roof);
		float d = distance(eye.xz + dh * t, lamp.xy);
		float below = max(roof_height - (eye.y + dir.y * t), 0.0);
		// Kept narrower than half the lamp spacing, so a lamp left out contributes nothing.
		float w = min(shaft_width + below * shaft_spread, 240.0);
		float core = exp(-(d * d) / (w * w));
		float fade = exp(-below / shaft_length) * (1.0 - smoothstep(reach * 0.5, reach, below));
		// Thicker air further off washes the shafts into the haze.
		float air = exp(-t / (air_reach * 0.6));
		total += core * fade * air * sqrt(shaft_width / w);
	}
	return total;
}

void sky() {
	vec3 dir = EYEDIR;
	float up = dir.y;

	// Every tower: the main one, then the others.
	vec2 towers[8];
	towers[0] = tower_position.xz;
	int count = 1 + min(far_tower_count, 7);
	for (int i = 1; i < 8; i++) {
		towers[i] = i < count ? far_towers[i - 1].xy : vec2(0.0);
	}

	// How much haze lies between us and the roof in this direction.
	float haze = 1.0 - smoothstep(0.0, haze_height, max(up, 0.0));
	vec3 col = roof_color;
	float shafts = 0.0;

	if (up > 0.0 && !AT_CUBEMAP_PASS) {
		// Where this ray meets the roof, and how many metres one pixel covers there.
		vec2 p = POSITION.xz + dir.xz * ((roof_height - POSITION.y) / max(up, 1e-4));
		vec2 dp = fwidth(p);
		float px = max(dp.x, dp.y);
		// The tower whose frame this part of the roof hangs from, and the next nearest.
		int home = 0;
		float d1 = 1e20;
		float d2 = 1e20;
		for (int i = 0; i < count; i++) {
			float d = distance(p, towers[i]);
			if (d < d1) {
				d2 = d1;
				d1 = d;
				home = i;
			} else if (d < d2) {
				d2 = d;
			}
		}
		vec2 c = towers[home];
		// Turn the frame so one beam points at the nearest other tower.
		float turn = 0.0;
		float best = 1e20;
		for (int i = 0; i < count; i++) {
			float d = distance(c, towers[i]);
			if (i != home && d < best) {
				best = d;
				turn = atan(towers[i].y - c.y, towers[i].x - c.x);
			}
		}
		vec2 rel = p - c;
		float r = max(length(rel), 1e-3);
		float spoke_gap = TAU / spoke_count;
		float a = atan(rel.y, rel.x) - turn;
		float da = (fract(a / spoke_gap + 0.5) - 0.5) * spoke_gap * r;
		float dr = periodic(r, ring_spacing);
		float out_of_hub = smoothstep(hub_radius, hub_radius * 1.3, r);

		// Panels: plate-to-plate shade and long stains, between faint seams. Detail fades
		// where a pixel covers more roof than the pattern.
		float pa = (fract(a / (spoke_gap * 0.25) + 0.5) - 0.5) * spoke_gap * 0.25 * r;
		float seams = max(beam(pa, 3.0, px), beam(periodic(r, panel_spacing), 3.0, px));
		col = mix(col, roof_shadow_color, seams * panel_strength * out_of_hub);
		vec2 cell = vec2(floor(a / (spoke_gap * 0.25)), floor(r / panel_spacing));
		float plate = sb_hash(cell + vec2(home * 17, 3.0));
		float stain = sb_fbm(p / 1400.0) * 0.7 + sb_fbm(p / 380.0 + 9.0) * 0.3;
		float fine = clamp(400.0 / max(px, 1.0), 0.0, 1.0);
		col *= mix(1.0, 0.82 + 0.3 * plate, fine * 0.7);
		col = mix(col, roof_shadow_color * 0.8, smoothstep(0.45, 0.8, stain) * stain_strength);

		// Beams: spokes and rings round this tower, the seam where two frames meet, and
		// the heavy beams from tower to tower.
		float ribs = max(beam(da, rib_width * 0.5, px), beam(dr, rib_width * 0.5, px)) * out_of_hub;
		// Across the nearest beam: 0 on its centre line, 1 at its edge.
		float across_beam = min(abs(da), abs(dr)) / (rib_width * 0.5);
		if (count > 1) {
			ribs = max(ribs, beam((d2 - d1) * 0.5, rib_width * 0.5, px));
			across_beam = min(across_beam, abs(d2 - d1) * 0.5 / (rib_width * 0.5));
		}
		float lamp_d = r > ring_spacing * 0.5 ? length(vec2(da, dr)) : 1e20;
		// Whether the nearest lamp still burns.
		float alive = 1.0;
		if (clue_lamps) {
			float spoke = round(a / spoke_gap);
			float ring = round(r / ring_spacing);
			vec2 to_clue = clue_tower - c;
			float clue_spoke = round((atan(to_clue.y, to_clue.x) - turn) / spoke_gap);
			bool home_is_clue = length(to_clue) < 1.0;
			bool on_line = abs(mod(spoke - clue_spoke + spoke_count * 0.5, spoke_count) - spoke_count * 0.5) < 0.5;
			alive = (home_is_clue || on_line) ? 1.0 : step(sb_hash(vec2(spoke, ring) + vec2(turn * 37.0, length(to_clue) * 0.0013)), lamp_alive);
		}
		for (int i = 0; i < count; i++) {
			for (int j = i + 1; j < count; j++) {
				if (distance(towers[i], towers[j]) < link_distance) {
					vec2 s = segment(p, towers[i], towers[j]);
					ribs = max(ribs, beam(s.x, link_width * 0.5, px) * smoothstep(hub_radius * 0.6, hub_radius, min(distance(p, towers[i]), distance(p, towers[j]))));
					across_beam = min(across_beam, s.x / (link_width * 0.5));
					// Lamps along the links too.
					float link_d = length(vec2(s.x, periodic(s.y, ring_spacing)));
					if (link_d < lamp_d) {
						lamp_d = link_d;
						if (clue_lamps) {
							bool powered = distance(towers[i], clue_tower) < 1.0 || distance(towers[j], clue_tower) < 1.0;
							// Hashed by things that don't move with the floating origin or
							// change as another tower becomes the main one.
							float len = distance(towers[i], towers[j]);
							vec2 id = vec2(len * 0.0017, round(min(s.y, len - s.y) / ring_spacing));
							alive = powered ? 1.0 : step(sb_hash(id), lamp_alive);
						}
					}
				}
			}
		}
		// Lamps where beams cross rings.
		float lit = smoothstep(hub_radius * 1.2, hub_radius * 1.6, r);
		float near_lamp = exp(-lamp_d / (lamp_glow_size * 1.6)) * mix(0.15, 1.0, alive);
		// The beam's underside, lit by the lamps along it, its shadowed sides at the
		// edges, and a dark seam down the middle where two flanges meet.
		vec3 underside = mix(rib_color, rib_lit_color, 0.35 + 0.65 * near_lamp * lit);
		float edge = smoothstep(0.55, 0.95, across_beam);
		vec3 girder = mix(underside, rib_color * 0.7, edge);
		girder *= 1.0 - 0.25 * beam(across_beam * rib_width * 0.5, 2.5, px);
		col = mix(col, girder, ribs * rib_strength);

		// Far off, where a pixel covers more roof than a lamp, lamps fade rather than smear
		// into streaks. Each lamp is a dark housing round a bright core.
		float housing = (1.0 - smoothstep(lamp_size * 1.5, lamp_size * 1.8 + px, lamp_d)) * clamp(3.0 * lamp_size / max(px, 1e-3), 0.0, 1.0);
		col = mix(col, rib_color * 0.5, housing * lit * 0.8);
		float core = (1.0 - smoothstep(lamp_size * 0.8, lamp_size + px, lamp_d)) * clamp(2.0 * lamp_size / max(px, 1e-3), 0.0, 1.0);
		float glow = exp(-lamp_d / lamp_glow_size) * lamp_glow_strength * clamp(lamp_glow_size / max(px, 1e-3), 0.0, 1.0);
		// Pools of light the lamps throw up onto the panels round them.
		float pool = exp(-lamp_d / (lamp_glow_size * 2.5)) * 0.35 * (1.0 - ribs);
		// A dead lamp keeps a faint ember in its core.
		col += lamp_color * (core * lamp_energy + glow + pool * roof_color) * lit * mix(0.015, 1.0, alive);

		// The air between us and the roof: far roof fades into the haze.
		float along = (roof_height - POSITION.y) / max(up, 1e-4);
		col = mix(col, haze_color, (1.0 - exp(-along / air_reach)) * 0.85);
		// The lamps' light falling through the air below the roof, over the haze.
		if (shaft_samples > 0) {
			shafts = light_shafts(POSITION, dir, towers, count);
		}
	} else if (up > 0.0) {
		// Radiance pass: the lamps' average light, so the scene's ambient feels lit from above.
		col = mix(roof_color, lamp_color, 0.25);
	}

	col = mix(col, haze_color, haze);
	// The shafts hang in the air in front of the haze.
	col += lamp_color * shaft_energy * shafts;

	// The tower's trunk, from the horizon up to the roof, then any other towers.
	if (draw_trunks) {
		col = draw_trunk(col, dir, POSITION, tower_position.xz, tower_radius, true, tower_spread);
		for (int i = 0; i < min(far_tower_count, 7); i++) {
			float d = length(far_towers[i].xy - POSITION.xz);
			col = draw_trunk(col, dir, POSITION, far_towers[i].xy, far_towers[i].z, false,
					clamp(spread_distance / d, 0.05, 1.0));
		}
	}

	// Dark ground below the horizon.
	if (up < 0.0) {
		col = mix(haze_color, ground_color, smoothstep(0.0, 0.25, -up));
	}

	COLOR = col * sky_energy;
}
