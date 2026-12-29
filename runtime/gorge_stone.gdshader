shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, fog_disabled;
#include "res://weather_surface.gdshaderinc"

uniform sampler2D stone_marks : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 shade_tint : source_color = vec3(0.73, 0.83, 0.93);
uniform float daylight = 1.0;
uniform float wetness = 0.0;
uniform bool distant_ridge = false;
varying vec3 world_pos;

void vertex() {
    world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
    if (!FRONT_FACING) { NORMAL = -NORMAL; }
    vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
    vec3 p = world_pos;
    // Continuous bedding through stock material boundaries and between solids.
    // Planar projection alone stretches down the vertical faces; use triplanar.
    float joint = 0.082*p.y + 0.011*p.x + 0.007*p.z + 0.21*sin(p.z*0.034+p.x*0.047);
    float shift = 0.15*sin(p.z*0.043-p.x*0.037) + 0.08*sin(p.x*0.13+p.z*0.072);
    vec3 w = pow(abs(n)+0.001, vec3(3.0));
    w /= dot(w, vec3(1.0));
    vec3 u = vec3(p.x*0.027, joint, p.z*0.027);
    vec3 cuts = texture(stone_marks,u.zy+vec2(shift,0.0)).rgb*w.x;
    cuts += texture(stone_marks,u.xz*0.80+vec2(0.26,0.42)).rgb*w.y;
    cuts += texture(stone_marks,u.xy+vec2(0.19+shift,0.0)).rgb*w.z;
    float meter_per_pixel = max(length(dFdx(p)),length(dFdy(p)));
    float detail = (1.0-smoothstep(0.55,3.4,meter_per_pixel)) * (distant_ridge ? 0.52 : 1.0);
    float macro = 0.50+0.245*sin(p.x*0.028+p.z*0.017+sin(p.y*0.034)*0.66)
                      +0.155*cos(p.z*0.044-p.x*0.057+p.y*0.018);
    float pigment = clamp(0.24+cuts.g*0.52+macro*0.30,0.0,1.0);
    vec3 mineral = mix(vec3(0.31,0.33,0.34),vec3(0.59,0.53,0.44),pigment);
    float seam = smoothstep(0.18,0.76,cuts.r)*detail;
    mineral *= 1.0 - seam*0.28;
    mineral += vec3(0.088,0.068,0.054)*detail*smoothstep(0.60,0.91,cuts.g);
    float slope = clamp(n.y,0.0,1.0);
    float shelf = smoothstep(0.19,0.73,slope);
    float runoff = smoothstep(0.52,0.82,macro*0.62+cuts.b*0.50);
    float low_grass = smoothstep(-35.0,-22.0,p.y);
    float growth = smoothstep(0.32,0.75,shelf*0.56+macro*0.29+cuts.b*0.31+runoff*0.19)*low_grass;
    growth *= mix(0.72,1.0,smoothstep(0.025,0.36,slope));
    if (distant_ridge) { growth = max(growth,0.31+0.31*shelf); }
    vec3 moss = mix(vec3(0.22,0.27,0.16),vec3(0.37,0.43,0.22),clamp(macro+cuts.b*0.38,0.0,1.0));
    vec3 lichen = mix(mineral,moss,0.57);
    vec3 body = mix(mineral,lichen,smoothstep(0.01,0.43,growth));
    body = mix(body,moss,smoothstep(0.24,0.89,growth));
    float flecks = detail*smoothstep(0.61,0.82,cuts.g*0.54+cuts.b*0.46)*(1.0-smoothstep(0.42,0.89,growth));
    body = mix(body,vec3(0.58,0.60,0.44),flecks*0.53);
    // Dark wet stone only up the actual river elevation, not a green bank stripe.
    float flood = (1.0-smoothstep(-35.7,-30.0,p.y))*smoothstep(-39.0,-35.0,p.y);
    body *= 1.0 - flood*0.15 - wetness*0.13*(1.0-0.26*seam);
    body = snow_on_surface(body, p, slope, smoothstep(-32.0,-27.0,p.y));
    ALBEDO = body;
    ROUGHNESS = 1.0;
    EMISSION = body*shade_tint*(0.19+0.22*daylight)*mix(0.78,1.0,shelf);
}

void light() {
    float d = dot(NORMAL,LIGHT);
    // Preserve hard shadow visibility; soften only the cel form-band boundaries.
    float band = 0.13*smoothstep(-0.12,0.07,d)+0.45*smoothstep(0.25,0.44,d)+0.13*smoothstep(0.76,0.86,d);
    DIFFUSE_LIGHT += band*LIGHT_COLOR*ATTENUATION/3.14159265;
}
