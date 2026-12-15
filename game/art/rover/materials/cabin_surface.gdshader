shader_type spatial;
// Every opaque surface of the rover cabin: paint, plastic, rubber, metal, leather,
// fabric, floor plate. Textures tile in object space (triplanar), so the model needs
// no UV unwrap. The mesh's vertex colour carries two baked masks from Blender:
//   red   ambient occlusion: grime and shadow in corners
// Paint wear comes from a packed mask (R worn-through, G roughness, B variation),
// pushed toward the edges: the bevels are smooth-shaded, so where the normal turns
// fast across the screen relative to the surface, we're on an edge.

render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 tint : source_color = vec3(0.3);
uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_albedo_tex = true;
uniform bool use_rough_tex = true;
uniform bool use_normal_tex = true;
uniform float tex_scale = 2.0; // repeats per metre
uniform float roughness : hint_range(0.0, 1.0) = 0.6;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;

// Worn paint: where it chips, bare metal shows.
uniform bool painted = false;
uniform sampler2D wear_tex : hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 bare_color : source_color = vec3(0.52, 0.52, 0.54);
uniform float wear_amount : hint_range(0.0, 1.0) = 0.35;
uniform float edge_wear : hint_range(0.0, 2.0) = 0.8;

// Grime and baked occlusion.
uniform sampler2D grime_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 grime_color : source_color = vec3(0.23, 0.2, 0.17);
uniform float grime_amount : hint_range(0.0, 1.0) = 0.35;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.85;

varying vec3 obj_pos;
varying vec3 obj_normal;

void vertex() {
	obj_pos = VERTEX;
	obj_normal = NORMAL;
}

vec3 tri_weights(vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	return w / (w.x + w.y + w.z);
}

// A macro, not a function: Godot won't pass samplers with different hints to one function.
#define TRI(tex, p, w) (texture(tex, (p).zy) * (w).x + texture(tex, (p).xz) * (w).y + texture(tex, (p).xy) * (w).z)

// Whiteout-blended triplanar normal map, returned in object space.
vec3 tri_normal(vec3 p, vec3 n, vec3 w) {
	vec3 tx = texture(normal_tex, p.zy).xyz * 2.0 - 1.0;
	vec3 ty = texture(normal_tex, p.xz).xyz * 2.0 - 1.0;
	vec3 tz = texture(normal_tex, p.xy).xyz * 2.0 - 1.0;
	tx.xy *= normal_strength; ty.xy *= normal_strength; tz.xy *= normal_strength;
	tx = vec3(tx.xy + n.zy, abs(tx.z) * n.x);
	ty = vec3(ty.xy + n.xz, abs(ty.z) * n.y);
	tz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
	return normalize(tx.zyx * w.x + ty.xzy * w.y + tz.xyz * w.z);
}

void fragment() {
	vec3 n = normalize(obj_normal);
	vec3 w = tri_weights(n);
	vec3 p = obj_pos * tex_scale;
	float ao = mix(1.0, COLOR.r, ao_strength);
	vec3 dn = fwidth(n);
	vec3 dp = fwidth(obj_pos);
	float curvature = length(dn) / max(length(dp), 1e-5); // ~1/radius, per metre
	float convex = smoothstep(8.0, 40.0, curvature);

	vec3 base = tint;
	if (use_albedo_tex) {
		base *= TRI(albedo_tex, p, w).rgb;
	}
	float rough = roughness;
	if (use_rough_tex) {
		rough *= TRI(rough_tex, p, w).r * 1.25;
	}
	float metal = metallic;

	if (painted) {
		vec4 mask = TRI(wear_tex, p, w);
		base *= 0.82 + 0.36 * mask.b;
		rough = mix(rough, mask.g, 0.5);
		// Chips: the texture's own wear, pushed toward the convex edges.
		float worn = mask.r * wear_amount + convex * edge_wear * (0.45 + 0.55 * mask.r);
		float chip = smoothstep(0.42, 0.55, worn);
		base = mix(base, bare_color * (0.75 + 0.25 * mask.b), chip);
		metal = mix(metal, 0.9, chip);
		rough = mix(rough, 0.38, chip);
	}

	// Grime collects where light doesn't reach and along the bottom of things.
	float g = TRI(grime_tex, obj_pos * 0.8, w).r;
	float crevice = clamp((1.0 - COLOR.r) * 1.6 + (1.0 - n.y) * 0.1, 0.0, 1.0);
	float grime = clamp(grime_amount * (g * 0.7 + crevice), 0.0, 1.0);
	base = mix(base, base * grime_color * 2.2, grime);
	rough = mix(rough, 0.95, grime * 0.6);

	ALBEDO = base * mix(1.0, ao, 0.5);
	ROUGHNESS = clamp(rough, 0.04, 1.0);
	METALLIC = metal;
	AO = ao;
	AO_LIGHT_AFFECT = 0.25;

	if (use_normal_tex) {
		vec3 nn = tri_normal(p, n, w);
		NORMAL = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(nn, 0.0))).xyz);
	}
}
