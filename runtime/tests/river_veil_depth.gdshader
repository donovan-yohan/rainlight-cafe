shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never, depth_test_disabled;
#include "res://river_veil.gdshaderinc"
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform float rain_amount;
uniform bool white = false;

void vertex() { POSITION=vec4(VERTEX.xy,1.0,1.0); }
void fragment() {
    float depth = texture(scene_depth,SCREEN_UV).r;
    if (depth <= 0.0) { discard; }
    vec4 view_h = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.0-1.0,depth*2.0-1.0,1.0);
    vec3 view = view_h.xyz/view_h.w;
    vec3 world = (INV_VIEW_MATRIX*vec4(view,1.0)).xyz;
    if (-view.z <= 45.0 || river_veil_weight(world,rain_amount) <= 0.0) { discard; }
    ALBEDO = vec3(float(white));
    ALPHA = 1.0;
}
