shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, fog_disabled;
#include "res://weather_surface.gdshaderinc"
uniform float autumn_weight = 0.0;
uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// No source_color annotation. RG is already Godot WORLD Y-up, not tangent space.
uniform sampler2D field_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 base_color : source_color = vec4(1.0);
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);
uniform bool repeat_uv = true;
uniform bool alpha_cutout = false;
uniform float alpha_cutoff = 0.5;
uniform vec3 sky_tint : source_color = vec3(0.45,0.61,0.70);
uniform float sky_strength = 0.32;
uniform float nature_clock = 0.0;
uniform float motion_radius = 0.0;
uniform bool motion_enabled = true;
uniform bool far_patch = false;
uniform bool blend_gorge_ground = false;
uniform int diagnostic = 0;
varying vec3 world_pos;
vec3 oct_decode(vec2 rg) {
    vec2 f = rg * 2.0 - 1.0;
    vec3 n = vec3(f.x, f.y, 1.0 - abs(f.x) - abs(f.y));
    float t = clamp(-n.z, 0.0, 1.0);
    n.xy += mix(vec2(t), vec2(-t), greaterThanEqual(n.xy, vec2(0.0)));
    return normalize(n);
}
void vertex() {
    world_pos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
    if (motion_enabled && !far_patch && motion_radius > 0.0) {
        float bend = clamp(COLOR.r,0.0,1.0);
        float wave = 0.7*sin(nature_clock*0.55+world_pos.x*0.015+COLOR.g*6.2831853);
        wave += 0.3*sin(nature_clock*1.4+COLOR.g*9.0)*clamp(COLOR.b,0.0,1.0);
        vec3 drift = vec3(0.83,0.0,0.55)*wave*motion_radius*bend;
        VERTEX += inverse(mat3(MODEL_MATRIX))*drift;
        world_pos += drift;
    }
}
void fragment() {
    vec2 uv = UV*uv_scale+uv_offset;
    if (!repeat_uv) {
        vec2 edge = 0.5/vec2(textureSize(field_map,0));
        uv = clamp(uv,edge,vec2(1.0)-edge);
    }
    vec4 color = texture(albedo_map,uv)*base_color;
    if (alpha_cutout && color.a < alpha_cutoff) { discard; }
    vec4 field = texture(field_map,uv);
    vec3 n = oct_decode(field.rg);
    // Far movement changes highlights subtly, never mountain positions/coverage.
    if (motion_enabled) {
        float wave = sin(nature_clock*0.45+world_pos.x*0.022+world_pos.z*0.017);
        n = normalize(n+vec3(0.018*wave,0.0,0.012*wave)*field.a);
    }
    NORMAL = normalize((VIEW_MATRIX*vec4(n,0.0)).xyz);
    ALBEDO = color.rgb * mix(0.77,1.0,field.b) * mix(0.88,1.04,field.a);
    if (blend_gorge_ground) {
        // Crown highlights stay leafy; low/low-density canopy transitions
        // toward the olive shelves instead of a nearly black opaque skirt.
        float lower = (1.0-smoothstep(0.05,0.62,field.a))*(1.0-smoothstep(0.48,0.94,field.b));
        float bed = 0.5+0.26*sin(world_pos.x*0.028+world_pos.z*0.017+sin(world_pos.y*0.034)*0.66);
        ALBEDO = mix(ALBEDO,mix(vec3(0.23,0.27,0.17),vec3(0.35,0.40,0.24),bed),lower*0.42);
    }
    float group = 0.5 + 0.5*sin(world_pos.x*.052 + world_pos.z*.032);
    ALBEDO = mix(ALBEDO, vec3(ALBEDO.g*1.21,ALBEDO.g*0.78,ALBEDO.b*0.66), autumn_weight*group*field.b*0.64);
    ALBEDO = snow_on_surface(ALBEDO,world_pos,n.y,0.63);
    ROUGHNESS = 1.0;
    EMISSION = ALBEDO*sky_tint*sky_strength*mix(0.70,1.0,clamp(n.y*0.5+0.5,0.0,1.0));
    if (diagnostic == 1) { ALBEDO=vec3(0.0); EMISSION=n*0.5+0.5; }
    if (diagnostic == 2) { ALBEDO=vec3(0.0); EMISSION=color.rgb; }
    if (diagnostic == 3) { ALBEDO=vec3(0.0); EMISSION=vec3(field.b,field.a,0.0); }
}
void light() {
    if (diagnostic == 0) {
        float d = dot(NORMAL,LIGHT);
        // Three crown-light bands retain cel form edges. The low band is broad
        // canopy bounce, not a black terrain-facing side wall. Shadow-map edges
        // stay sharp but cannot turn the connected envelope into hanging curtains.
        float band = 0.28 + 0.16*step(0.12,d) + 0.32*step(0.48,d) + 0.10*step(0.82,d);
        float canopy_visibility = 0.46 + 0.54*ATTENUATION;
        DIFFUSE_LIGHT += band*LIGHT_COLOR*canopy_visibility/3.14159265;
    }
}
