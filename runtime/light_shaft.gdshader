shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 shaft_color : source_color = vec3(1.0, 0.70, 0.40);
uniform float strength = 0.0;
void fragment() {
    float depth = texture(depth_texture, SCREEN_UV).r;
    // GL Compatibility uses the OpenGL [-1,1] depth NDC. This project does
    // not silently reuse this reconstruction in Forward+/Mobile.
    vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth * 2.0 - 1.0);
    vec4 scene_view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
    float scene_distance = -scene_view.z / scene_view.w;
    float shaft_distance = -VERTEX.z;
    float depth_fade = clamp((scene_distance - shaft_distance) / 1.8, 0.0, 1.0);
    float cross_fade = pow(max(0.0, sin(UV.x * 3.14159265)), 2.0);
    float end_fade = smoothstep(0.0, 0.18, UV.y) * (1.0 - smoothstep(0.65, 1.0, UV.y));
    ALBEDO = shaft_color;
    ALPHA = strength * cross_fade * end_fade * depth_fade;
}
