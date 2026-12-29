shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never;
uniform float phase = 0.0;
uniform float gust = 0.4;
uniform float intensity = 0.0;
uniform float daylight = 1.0;
uniform vec3 daylight_drop : source_color = vec3(.70,.83,.91);
uniform vec3 night_drop : source_color = vec3(.34,.50,.70);
uniform vec2 tier_visibility = vec2(1.0);
varying float opacity;
void vertex() {
    float far_tier = step(.5, INSTANCE_CUSTOM.a);
    float span = mix(10.8,22.0,far_tier);
    // Quantized cycles per 120 seconds preserve the seed on clock wrap.
    float cycles = floor(mix(58.0,36.0,far_tier) + 21.0*INSTANCE_CUSTOM.g);
    float age = fract(phase*(cycles/120.0) + INSTANCE_CUSTOM.r);
    float fall = age * span;
    float lean = .041 + gust*.132 + (INSTANCE_CUSTOM.b-.5)*.032;
    float wander = sin(age*6.2831853+INSTANCE_CUSTOM.b*6.2831853)*.082;
    vec3 movement = vec3(lean,-1.0,-.010);
    vec3 center = vec3((fall-span*.52)*lean + wander, mix(5.8,11.8,far_tier)-fall, -fall*.010);
    vec3 eye = (inverse(MODEL_MATRIX) * vec4(INV_VIEW_MATRIX[3].xyz,1.0)).xyz;
    vec3 side = normalize(cross(movement, eye-center));
    float length_m = mix(.22,.37,far_tier)*mix(.68,1.21,INSTANCE_CUSTOM.g)*mix(.94,1.19,intensity);
    float width_m = mix(.025,.039,far_tier)*mix(.74,1.16,INSTANCE_CUSTOM.b);
    VERTEX = center + side*VERTEX.x*width_m - movement*VERTEX.y*length_m;
    float life = smoothstep(.0,.10,age)*(1.0-smoothstep(.90,1.0,age));
    opacity = life*mix(.66,.38,far_tier)*mix(.57,1.0,INSTANCE_CUSTOM.b)*mix(.87,1.0,intensity)*mix(.56,1.0,daylight);
    opacity *= mix(tier_visibility.x,tier_visibility.y,far_tier);
}
void fragment() {
    // A denser leading bead and soft trailing tip. Depth testing stays in
    // the ordinary renderer; this does not sample screen color or depth.
    float body = smoothstep(0.0,.28,UV.y)*(1.0-smoothstep(.83,1.0,UV.y));
    float taper = mix(.24,.49,smoothstep(.03,.64,UV.y));
    float edge = 1.0-smoothstep(taper*.48,taper,abs(UV.x-.5));
    ALBEDO = mix(night_drop,daylight_drop,daylight);
    ALPHA = opacity*edge*body;
}
