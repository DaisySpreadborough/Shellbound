shader_type spatial;
// The towers (art/blender/tower.py): the industrial surfaces with the sky's own haze in
// place of the environment's fog. See industrial.gdshaderinc.
render_mode diffuse_burley, specular_schlick_ggx;
#define SKY_FOG
#include "res://art/world/industrial.gdshaderinc"
