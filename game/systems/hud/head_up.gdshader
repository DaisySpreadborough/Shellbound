shader_type spatial;
// The windscreen head-up display: the HUD's SubViewport projected onto the inside of the
// glass. Additive light, so it reads as a projection rather than a sticker: a faint
// second image from the glass's outer face, fine scan lines, a slight shimmer, and it
// fades out when the driver's head turns away from it (outside the projector's eyebox).
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D hud_texture : source_color, filter_linear_mipmap, hint_default_transparent;
uniform float brightness = 1.5;
// The ghost from the glass's outer face: how strong, and how far it sits (UV).
uniform float ghost = 0.16;
uniform vec2 ghost_offset = vec2(0.0, 0.007);
uniform float scan_lines = 0.08;
uniform float line_count = 380.0;
// Within this many degrees of where the driver is looking the image is whole; it fades
// out over 15 more, so a glance to the side (Q/E) leaves it behind.
uniform float eyebox_deg = 44.0;
// 0..1: dims the image (it fades in when the cabin view starts).
uniform float fade = 1.0;

void fragment() {
	vec4 c = texture(hud_texture, UV);
	vec4 g = texture(hud_texture, UV + ghost_offset);
	vec3 col = c.rgb * c.a + g.rgb * g.a * ghost;
	float lines = 1.0 - scan_lines * (0.5 + 0.5 * sin(UV.y * line_count * 6.28318));
	float shimmer = 0.965 + 0.035 * sin(TIME * 47.0 + UV.y * 9.0);
	// VIEW points from this fragment to the eye in view space; its z is the cosine of the
	// angle between the look direction and this point.
	float eye = smoothstep(cos(radians(eyebox_deg + 15.0)), cos(radians(eyebox_deg)), normalize(VIEW).z);
	ALBEDO = col * brightness * lines * shimmer * eye * fade;
	ALPHA = 1.0;
}
