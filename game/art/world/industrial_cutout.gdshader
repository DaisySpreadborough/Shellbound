shader_type spatial;
// The world's props with holes in them (perforated walkways, gratings): base_tex's alpha
// cuts the surface. See industrial.gdshaderinc.
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;
#define CUTOUT
#include "res://art/world/industrial.gdshaderinc"
