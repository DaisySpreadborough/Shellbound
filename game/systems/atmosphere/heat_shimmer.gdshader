shader_type spatial;
// Heat haze over the whole view (Atmosphere, in an oven): the scene behind the cab
// glass wobbles as hot air rises, more the further off it is, so the cab stays sharp.
// Drawn as a full-screen quad.
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;

#include "res://art/environment/noise.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float strength : hint_range(0.0, 1.0) = 0.0;
// Screen-space wobble at full strength (fraction of the screen height).
uniform float amplitude = 0.006;
uniform vec3 tint : source_color = vec3(1.0, 0.82, 0.68);

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float depth = texture(depth_tex, uv).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(uv * 2.0 - 1.0, depth, 1.0);
	float dist = -view.z / view.w;
	float far = smoothstep(6.0, 45.0, dist);
	vec2 a = vec2(uv.x * 9.0, uv.y * 5.0 + TIME * 1.6);
	vec2 off = vec2(sb_noise(a) - 0.5, sb_noise(a + vec2(17.3, TIME * 0.7)) - 0.5);
	off += 0.5 * vec2(sb_noise(a * 2.7 + 4.0) - 0.5, sb_noise(a * 2.3 - 9.0) - 0.5);
	vec2 duv = uv + off * amplitude * strength * far * vec2(VIEWPORT_SIZE.y / VIEWPORT_SIZE.x, 1.0) * 2.0;
	vec3 c = textureLod(screen_tex, duv, 0.0).rgb;
	c *= mix(vec3(1.0), tint, strength * far * 0.35);
	ALBEDO = c;
}
