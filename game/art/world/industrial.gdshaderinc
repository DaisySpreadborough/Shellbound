// Every textured surface of the world's props: containers, sheds, tanks, halls, gantry
// robots, rails, shelters. Bends with the planet like the ground (curve.gdshaderinc).
//
// Textures tile in metres, not in the mesh's own units: a unit box stretched to a 200 m
// shed wall gets the same texel size as a container modelled at full size. So the
// models need no UV unwrap, and one MultiMesh of unit boxes can be any size.
//
// surface:
//   0 paint     tint x paint variation, flaking to rust where the wear mask says
//   1 cladding  trapezoid steel sheet, tinted
//   2 textured  base_tex (RGB colour, A roughness) x tint, with base_normal
// On top of any of them: grime, streaks running down from the top edge, dirt splashed
// up from the ground, panel seams, and baked occlusion from the vertex colour (red).
// A MultiMesh with custom data gives each instance its own tint (rgb) and wear (a).


#include "res://art/environment/curve.gdshaderinc"
#include "res://art/environment/noise.gdshaderinc"

uniform int surface : hint_range(0, 2) = 0;
// Bend with the planet in the shader. Off for props that RegionWorld sinks as whole
// nodes (shelters, depots, towers), which would otherwise drop twice.
uniform bool bend = true;
uniform vec3 tint : source_color = vec3(0.6);
// Take tint and wear from each MultiMesh instance's custom data.
uniform bool instance_tint = false;
uniform float tex_size = 4.0; // metres per texture repeat
uniform float roughness_scale = 1.0;
uniform float metallic : hint_range(0.0, 1.0) = 0.3;
uniform float normal_strength : hint_range(0.0, 3.0) = 1.0;

uniform sampler2D base_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wear_tex : hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wear_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cladding_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cladding_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D streak_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D grime_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

// Paint: how much has flaked off (0..1; an instance's wear adds to it).
uniform float wear : hint_range(0.0, 1.0) = 0.35;
// Grime over everything, and dark streaks down from the top edge.
uniform vec3 grime_color : source_color = vec3(0.2, 0.17, 0.15);
uniform float grime_amount : hint_range(0.0, 1.0) = 0.3;
uniform vec3 streak_color : source_color = vec3(0.24, 0.16, 0.11);
uniform float streak_amount : hint_range(0.0, 1.0) = 0.5;
uniform float streak_length = 12.0; // metres the streaks run down
// Damp: the streaks are wet runs that shine in the lamp light, rust bleeds down from the
// flaking paint, and water stands in puddles on flat tops.
uniform float wetness : hint_range(0.0, 1.0) = 0.6;
uniform vec3 rust_bleed_color : source_color = vec3(0.36, 0.17, 0.08);
// The mesh's own top and bottom (in its units, before instance scale): streaks start
// at the top, dirt climbs from the bottom.
uniform float obj_top = 0.5;
uniform float obj_bottom = -0.5;
uniform float dirt_height = 2.5;
uniform vec3 dirt_color : source_color = vec3(0.22, 0.18, 0.17);
// Panel seams every so many metres (0 = none): sideways along walls, and up them.
uniform float seam_across = 0.0;
uniform float seam_up = 0.0;
// Corrugation drawn into the normal on vertical faces (0 = none): its pitch in metres,
// for far containers whose mesh is a plain box.
uniform float corrugate = 0.0;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.0;
// Glow (lit strips, warning lamps), multiplied by the base colour's brightness mask.
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
// Heating coils: the glow pulses in bands along the element (0 = steady).
uniform float emission_bands = 0.0;

#ifdef SKY_FOG
// Haze the way the sky hazes the roof (by how far the view looks above the horizon),
// plus thin air by distance, in place of the environment's fog, so a tower kilometres
// away fades into the roof and the haze exactly as the sky around it does.
uniform vec3 sky_haze_color : source_color = vec3(0.66, 0.61, 0.64);
uniform float sky_haze_height = 0.22;
uniform float haze_reach = 2500.0;
uniform float air_density = 0.00006;
#endif

varying vec3 mpos;      // object-space position in metres (instance scale applied)
varying vec3 onrm;      // object-space normal
varying vec3 mscale;
varying vec4 inst;

void vertex() {
	mscale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	mpos = VERTEX * mscale;
	onrm = NORMAL;
	inst = instance_tint ? INSTANCE_CUSTOM : vec4(1.0, 1.0, 1.0, 0.0);
	if (bend) {
		vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		VERTEX.y -= sb_curve_drop(w, CAMERA_POSITION_WORLD);
	}
}

vec3 tri_w(vec3 n) {
	vec3 w = pow(abs(n), vec3(6.0));
	return w / (w.x + w.y + w.z);
}

#define TRI(tex, p, w) (texture(tex, (p).zy) * (w).x + texture(tex, (p).xz) * (w).y + texture(tex, (p).xy) * (w).z)

// Whiteout-blended triplanar normal map, in object space.
#define TRI_N(tex, p, n, w, s) tri_normal(texture(tex, (p).zy).xyz, texture(tex, (p).xz).xyz, texture(tex, (p).xy).xyz, n, w, s)

vec3 tri_normal(vec3 tx, vec3 ty, vec3 tz, vec3 n, vec3 w, float s) {
	tx = tx * 2.0 - 1.0; ty = ty * 2.0 - 1.0; tz = tz * 2.0 - 1.0;
	tx.xy *= s; ty.xy *= s; tz.xy *= s;
	tx = vec3(tx.xy + n.zy, abs(tx.z) * n.x);
	ty = vec3(ty.xy + n.xz, abs(ty.z) * n.y);
	tz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
	return normalize(tx.zyx * w.x + ty.xzy * w.y + tz.xyz * w.z);
}

float seam(float x, float every) {
	if (every <= 0.0) {
		return 0.0;
	}
	float f = abs(fract(x / every + 0.5) - 0.5) * every; // metres to nearest seam
	float aa = fwidth(x) * 1.2 + 0.01;
	return 1.0 - smoothstep(0.04, 0.04 + aa, f);
}

void fragment() {
	vec3 n = normalize(onrm);
	vec3 w = tri_w(n);
	vec3 p = mpos / tex_size;
	vec3 col = tint * inst.rgb;
	float rough = 0.6;
	float metal = metallic;
	vec3 nn = n;
	// Along a vertical face: the horizontal coordinate across it.
	float across = abs(n.x) > abs(n.z) ? mpos.z : mpos.x;

	if (surface == 0) {
		vec4 m = TRI(wear_tex, p, w);
		col *= 0.8 + 0.4 * m.b;
		rough = mix(0.45, 0.75, m.g);
		// Flakes grow from the mask's rust patches, more near the bottom and on worn boxes.
		float lo = clamp(1.0 - (mpos.y - obj_bottom * mscale.y) / 6.0, 0.0, 1.0);
		float flake = smoothstep(0.62, 0.7, m.r + (wear + inst.a * 0.4) * 0.55 + lo * 0.15 - 0.35);
		vec3 rust = TRI(rust_tex, p * 1.7, w).rgb;
		col = mix(col, rust, flake);
		rough = mix(rough, 0.9, flake);
		// Rust washed down the paint below the flakes: the mask stretched tall, so each
		// patch trails a run beneath it.
		float run_src = texture(wear_tex, vec2(across / tex_size, (mpos.y + 0.7) / (tex_size * 7.0))).r;
		float bleed = smoothstep(0.55, 0.85, run_src + (wear + inst.a * 0.4) * 0.3) * (1.0 - flake) * step(abs(n.y), 0.5);
		col = mix(col, rust_bleed_color, bleed * 0.45 * wetness);
		metal = mix(metal, 0.1, flake);
		nn = TRI_N(wear_normal, p, n, w, normal_strength);
	} else if (surface == 1) {
		vec4 c = TRI(cladding_tex, p, w);
		col *= 0.65 + 0.5 * c.r;
		rough = mix(0.35, 0.8, c.g) * 1.1;
		nn = TRI_N(cladding_normal, p, n, w, normal_strength);
	} else {
		vec4 c = TRI(base_tex, p, w);
		col *= c.rgb;
#ifdef CUTOUT
		rough = 0.5;
		ALPHA = c.a;
		ALPHA_SCISSOR_THRESHOLD = 0.5;
#else
		rough = c.a;
#endif
		nn = TRI_N(base_normal, p, n, w, normal_strength);
	}

	if (corrugate > 0.0 && abs(n.y) < 0.5) {
		// Trapezoid ribs running up the face.
		float s = across / corrugate;
		float slope = cos(s * 6.2832) * 0.55;
		vec3 t = abs(n.x) > abs(n.z) ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
		nn = normalize(nn + t * slope);
		col *= 0.92 + 0.08 * sin(s * 6.2832);
	}

	// Panel seams.
	float from_bottom = mpos.y - obj_bottom * mscale.y;
	float sm = max(seam(across, seam_across), seam(from_bottom, seam_up)) * step(abs(n.y), 0.5);
	col *= 1.0 - sm * 0.45;

	// Big, slow variation so huge surfaces don't tile.
	vec3 wp = mpos + vec3(inst.a * 731.0, 0.0, inst.a * 377.0);
	float macro = sb_fbm(wp.xz * 0.013 + wp.y * 0.02);
	col *= 0.85 + 0.3 * macro;

	// Grime, streaks from the top edge, dirt from the ground.
	float g = TRI(grime_tex, mpos * 0.11, w).r;
	col = mix(col, col * grime_color * 2.4, clamp(grime_amount * (g * 0.8 + 0.2), 0.0, 1.0));
	if (abs(n.y) < 0.6) {
		float below = (obj_top * mscale.y - mpos.y) / streak_length;
		float st = texture(streak_tex, vec2(across / (streak_length * 0.9) + inst.a * 3.0, clamp(below, 0.02, 0.98))).r;
		st *= 1.0 - smoothstep(0.7, 1.0, below);
		col = mix(col, streak_color, st * streak_amount);
		rough = mix(rough, 0.9, st * streak_amount * 0.5);
		// Fresh runs are still wet: darker and glossy.
		float wet_run = smoothstep(0.35, 0.8, st) * wetness;
		col *= 1.0 - wet_run * 0.25;
		rough = mix(rough, 0.12, wet_run * 0.8);
	} else if (n.y > 0.6) {
		// Water standing on flat tops.
		float pool = smoothstep(0.55, 0.6, sb_fbm(mpos.xz * 0.35 + inst.a * 11.0)) * wetness;
		col = mix(col, col * 0.45, pool);
		rough = mix(rough, 0.03, pool);
		metal = mix(metal, 0.0, pool);
	}
	float dirt = (1.0 - smoothstep(0.0, dirt_height, from_bottom + g * dirt_height * 0.6)) * step(n.y, 0.5);
	col = mix(col, dirt_color, dirt * 0.75);

	float ao = mix(1.0, COLOR.r, ao_strength);
	ALBEDO = col * mix(1.0, ao, 0.6);
	ROUGHNESS = clamp(rough * roughness_scale, 0.05, 1.0);
	METALLIC = metal;
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;
	NORMAL = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(nn / (mscale * mscale), 0.0))).xyz);
#ifdef SKY_FOG
	vec3 wv = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
	float fd = length(wv);
	float fup = wv.y / max(fd, 1e-3);
	float fh = 1.0 - smoothstep(0.0, sky_haze_height, max(fup, 0.0));
	float famt = max(fh * (1.0 - exp(-fd / haze_reach)), 1.0 - exp(-fd * air_density));
	FOG = vec4(sky_haze_color, clamp(famt, 0.0, 0.97));
#endif
	float glow = emission_bands > 0.0 ? 0.55 + 0.45 * sin(across / emission_bands * 6.2832) : 1.0;
	EMISSION = emission_color * emission_energy * glow;
}
