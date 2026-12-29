shader_type spatial;
render_mode cull_disabled, ambient_light_disabled;
#include "res://weather_surface.gdshaderinc"
#include "res://night_terraces.gdshaderinc"
uniform float terrace_night_fill = 0.0;
uniform float surface_wetness = 0.0;
uniform float autumn_weight = 0.0;
varying vec3 weather_position;

// COLOR is an authored wind data channel, never a surface colour.
uniform vec4 base_color : source_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform vec3 shadow_tint : source_color = vec3(0.40, 0.56, 0.63);
uniform float ambient_strength = 0.34;
uniform int material_role = 0;
uniform int authored_finish = 0;
uniform vec3 sky_bounce : source_color = vec3(0.10,0.15,0.18);
uniform float cloud_response = 0.0;
uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D glow_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_glow_map = false;
uniform bool glow_add = false;
uniform bool has_albedo_map = false;
uniform bool has_roughness_map = false;
uniform bool repeat_uv = true;
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);
uniform float surface_roughness = 1.0;
uniform vec4 roughness_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform bool alpha_cutout = false;
uniform float alpha_cutoff : hint_range(0.0, 1.0) = 0.5;
uniform float highlight_strength = 0.0;
uniform vec3 glow_color : source_color = vec3(0.0);
uniform float glow_strength = 0.0;
uniform bool wind_metadata = false;
uniform float wind_strength : hint_range(0.0, 1.0) = 0.0;
uniform float wind_clock = 0.0;
// Sum of absolute amplitudes is <= 0.14m horizontal, <= 0.025m vertical.
// This vertex path also runs for Godot's shadow pass. No fragment-only motion.
void vertex() {
    weather_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    if (wind_metadata && wind_strength > 0.0) {
        vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
        float bend = clamp(COLOR.r, 0.0, 1.0);
        float phase = COLOR.g * 6.28318530718;
        float flutter = clamp(COLOR.b, 0.0, 1.0) * bend;
        float gust = sin(wind_clock * 0.83 + world.x * 0.035 + world.z * 0.028);
        float branch = sin(wind_clock * 1.51 + phase);
        float leaf = sin(wind_clock * 5.7 + phase * 1.7);
        vec3 drift = vec3(0.83, 0.0, 0.55) * (0.075 * gust * bend + 0.035 * branch * bend);
        drift += vec3(0.55, 0.0, -0.83) * (0.030 * leaf * flutter);
        drift.y = 0.025 * sin(wind_clock * 2.1 + phase) * flutter;
        // Convert a world displacement, not positions, through the full inverse basis.
        VERTEX += inverse(mat3(MODEL_MATRIX)) * drift * wind_strength;
    }
}
// Hard alpha test in the opaque pipeline. No ALPHA output / sorted blending.
// The same discard participates in visible, depth and directional shadow passes.
void fragment() {
    vec2 surface_uv = UV * uv_scale + uv_offset;
    vec2 albedo_uv = surface_uv;
    vec2 rough_uv = surface_uv;
    if (!repeat_uv) {
        vec2 albedo_edge = 0.5 / vec2(textureSize(albedo_map, 0));
        vec2 rough_edge = 0.5 / vec2(textureSize(roughness_map, 0));
        albedo_uv = clamp(albedo_uv, albedo_edge, vec2(1.0) - albedo_edge);
        rough_uv = clamp(rough_uv, rough_edge, vec2(1.0) - rough_edge);
    }
    vec4 texel = has_albedo_map ? texture(albedo_map, albedo_uv) : vec4(1.0);
    if (alpha_cutout && texel.a * base_color.a < alpha_cutoff) { discard; }
    ALBEDO = base_color.rgb * texel.rgb;
    float mapped_roughness = has_roughness_map ? dot(texture(roughness_map, rough_uv), roughness_channel) : 1.0;
    ROUGHNESS = clamp(surface_roughness * mapped_roughness, 0.0, 1.0);
    METALLIC = 0.0;
    // An orientation-dependent, modest bounce floor, not near-unit self-lighting.
    // Authored canopy normals are retained. COLOR remains exclusively wind data.
    vec3 world_normal = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
    if (material_role == 7 && authored_finish != 2 && authored_finish != 4 && autumn_weight > 0.0) {
        float group = 0.5 + 0.5*sin(weather_position.x*.29 + weather_position.z*.19);
        ALBEDO = mix(ALBEDO, vec3(ALBEDO.g*1.24,ALBEDO.g*0.75,ALBEDO.b*0.57), group*autumn_weight*.62);
    }
    if (surface_wetness > 0.0 && material_role != 11) {
        ALBEDO *= 1.0 - surface_wetness * (material_role == 3 ? 0.08 : 0.19);
    }
    if (authored_finish == 5) {
        if (material_role == 1) { ALBEDO *= vec3(1.13,.98,.81); }
        if (material_role == 3) { ALBEDO *= vec3(1.19,1.12,1.05); }
        if (material_role == 4) { ALBEDO *= vec3(.86,.92,1.0)*(1.0-.14*surface_wetness); }
    } else if (authored_finish == 6) {
        if (material_role == 1) { ALBEDO *= vec3(.99,.92,.79); }
        if (material_role == 3) { ALBEDO *= vec3(1.32,1.21,1.07); }
        if (material_role == 4) { ALBEDO *= vec3(.78,.96,.91)*(1.0-.14*surface_wetness); }
    }
    if (material_role == 4 || material_role == 5 || material_role == 6 || material_role == 7) {
        float shelter = smoothstep(4.2, 5.7, -weather_position.z);
        if (material_role == 7) { shelter *= 0.48; }
        if ((authored_finish == 5 || authored_finish == 6) && material_role == 4) {
            shelter *= mix(.53,.96,smoothstep(-.41,.47,sin(weather_position.x*3.05-weather_position.z*.78)));
        }
        ALBEDO = snow_on_surface(ALBEDO, weather_position, world_normal.y, shelter);
    }
    float hemisphere = mix(0.68, 1.0, smoothstep(-0.35, 0.65, world_normal.y));
    vec3 role_shade = vec3(1.0);
    if (material_role == 1 || material_role == 2) { role_shade = vec3(1.04, 0.91, 0.78); }
    if (material_role == 3) { role_shade = vec3(1.04, 1.01, 0.97); }
    if (material_role == 4) { role_shade = vec3(0.87, 0.91, 1.02); }
    if (material_role == 5) { role_shade = vec3(0.84, 0.95, 1.04); }
    if (material_role == 6 || material_role == 7) { role_shade = vec3(0.81, 1.02, 0.72); }
    if (material_role == 8) { role_shade = vec3(0.76, 0.84, 0.96); }
    if (material_role == 10) { role_shade = vec3(0.70, 0.93, 1.05); }
    vec3 glow = glow_color;
    if (has_glow_map) {
        vec2 glow_uv = surface_uv;
        if (!repeat_uv) {
            vec2 edge = 0.5 / vec2(textureSize(glow_map, 0));
            glow_uv = clamp(glow_uv, edge, vec2(1.0) - edge);
        }
        vec3 glow_texel = texture(glow_map, glow_uv).rgb;
        glow = glow_add ? glow_color + glow_texel : glow_color * glow_texel;
    }
    vec3 bounded_sky = sky_bounce * mix(0.025,0.085,clamp(world_normal.y*0.5+0.5,0.0,1.0));
    vec3 fill = role_shade * (shadow_tint * ambient_strength * hemisphere + bounded_sky);
    if (authored_finish == 1) {
        // Warm stoneware beneath the reflected sky, not an achromatic plastic base.
        fill += vec3(0.25,0.21,0.175)*ambient_strength*mix(0.81,1.0,hemisphere);
    } else if (authored_finish == 2) {
        // Bright autumn pigment can still be read from underneath the crown.
        fill = (vec3(0.53,0.42,0.29)*ambient_strength + bounded_sky)*mix(0.90,1.0,hemisphere);
    } else if (authored_finish == 3) {
        // Retained warm pigment on dress stone and cedar in the deep gorge.
        // This is diffuse fill; direct cast-edge attenuation is unchanged.
        fill += vec3(0.62,0.45,0.29)*ambient_strength*hemisphere;
    } else if (authored_finish == 4) {
        // Dry maple pigment in shaded catches; time-of-day still owns fill.
        fill += vec3(.84,.63,.41)*ambient_strength*hemisphere;
    } else if (authored_finish == 5) {
        vec3 local_fill = material_role == 1 ? vec3(.44,.27,.14) : vec3(.16,.153,.145);
        if (material_role == 3) { local_fill = vec3(.62,.52,.40); }
        fill += local_fill * ambient_strength * hemisphere;
    } else if (authored_finish == 6) {
        vec3 local_fill = material_role == 1 ? vec3(.36,.25,.17) : vec3(.29,.29,.256);
        if (material_role == 3) { local_fill = vec3(.75,.63,.49); }
        fill += local_fill * ambient_strength * hemisphere;
    }
    if (terrace_night_fill > 0.0) {
        fill += terrace_night_fill * terrace_night_reach(weather_position) * terrace_night_architecture(world_normal, material_role);
    }
    EMISSION = ALBEDO * fill + glow * glow_strength;
    if (!FRONT_FACING && material_role != 7) { NORMAL = -NORMAL; }
}
void light() {
    float facing = dot(NORMAL, LIGHT);
    // Roles change band placement and light/shade balance, not just roughness.
    float middle = 0.45;
    float low = 0.12;
    float body = 0.65;
    float high = 0.12;
    if (material_role == 1 || material_role == 2) { middle = 0.53; low = 0.10; high = 0.06; }
    if (material_role == 3) { middle = 0.36; body = 0.74; high = 0.04; }
    if (material_role == 4) { middle = 0.50; low = 0.08; high = 0.08; }
    if (material_role == 5) { middle = 0.57; low = 0.08; body = 0.60; high = 0.16; }
    if (material_role == 6) { middle = 0.38; low = 0.15; high = 0.02; }
    if (material_role == 7) { middle = 0.32; low = 0.18; body = 0.64; high = 0.03; }
    if (material_role == 8) { middle = 0.62; low = 0.07; body = 0.48; high = 0.20; }
    if (material_role == 9) { middle = 0.42; low = 0.12; body = 0.70; high = 0.06; }
    if (material_role == 10) { middle = 0.67; low = 0.07; body = 0.50; high = 0.14; }
    float bands = low * step(0.05, facing) + body * step(middle, facing) + high * step(0.86, facing);
    // Foliage's small graphic back-light is shadow-attenuated, not emissive glow.
    if (material_role == 7) { bands += 0.12 * step(0.35, -facing); }
    if (authored_finish == 1) {
        // Widen form bands on porcelain but keep the same sharp cast-shadow mask.
        bands = 0.105*smoothstep(-0.22,0.09,facing)+0.60*smoothstep(0.18,0.62,facing)+0.052*smoothstep(0.72,0.96,facing);
    } else if (authored_finish == 2) {
        // Leaf pigment responds to real backlight, not a solid unlit decal.
        bands = 0.18+0.29*smoothstep(-0.23,0.16,facing)+0.25*smoothstep(0.27,0.67,facing);
        bands += 0.32*smoothstep(0.11,0.83,-facing);
    }
    // Authored practical emission already supplies the luminous surface.
    // A full matte response on top bleaches the amber shade in daylight.
    float surface_response = (material_role == 11 ? 0.4 : 1.0) * mix(1.0,0.92,cloud_response);
    DIFFUSE_LIGHT += surface_response * bands * LIGHT_COLOR * ATTENUATION / 3.14159265359;
    float threshold = mix(0.965, 0.997, ROUGHNESS);
    float glint = step(threshold, max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0));
    if (authored_finish == 1) {
        float h = max(dot(NORMAL,normalize(LIGHT+VIEW)),0.0);
        glint = smoothstep(0.82,0.997,h)*0.63;
    }
    SPECULAR_LIGHT += highlight_strength * (1.0 - 0.65 * ROUGHNESS) * glint * LIGHT_COLOR * ATTENUATION / 3.14159265359;
}
