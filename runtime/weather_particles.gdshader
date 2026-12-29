shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never, blend_mix;

uniform bool autumn_leaf = false;
uniform float daylight = 1.0;
uniform float gust = 0.25;
uniform float phase = 0.0;
varying float opacity;
varying float variety;
varying vec3 particle_world;

void vertex() {
    vec4 seed = INSTANCE_CUSTOM;
    variety = seed.a;
    float leaf = autumn_leaf ? 1.0 : 0.0;
    float fall = fract(seed.r + phase * mix(0.112, 0.078, leaf) * mix(0.72, 1.28, seed.a));
    float z = -mix(2.0, 33.0, pow(seed.b, 1.45));
    float side = fract(seed.g + phase * (0.012 + 0.155 * gust));
    float x = (side - 0.5) * (5.0 - z * 0.78) + sin(phase * 2.1 + seed.r * 42.0) * (0.23 + gust * 0.52);
    float y = mix(5.8, -5.4 + z * 0.095, fall);
    // Feather the volume boundaries so recycling is not visible.
    opacity = smoothstep(0.0, 0.12, fall) * (1.0 - smoothstep(0.86, 1.0, fall));
    opacity *= smoothstep(0.0, 0.09, side) * (1.0 - smoothstep(0.91, 1.0, side));
    vec3 center = (MODEL_MATRIX * vec4(x, y, z, 1.0)).xyz;
    particle_world = center;
    float roll = phase * mix(2.6, 3.8, seed.a) + seed.b * 42.0;
    mat2 spin = mat2(vec2(cos(roll), sin(roll)), vec2(-sin(roll), cos(roll)));
    float scale = autumn_leaf ? mix(0.070, 0.20, seed.a) : mix(0.024, 0.114, pow(seed.a, 2.1));
    vec2 card = VERTEX.xy * scale;
    card.x *= autumn_leaf ? 0.22 + 0.78 * abs(sin(roll * 0.62)) : 1.0;
    vec4 view = VIEW_MATRIX * vec4(center, 1.0);
    view.xy += spin * card;
    POSITION = PROJECTION_MATRIX * view;
}

void fragment() {
    // The prototype's camera-side shelter ends at world Z=-4 in the imported scene.
    // Clip close flakes behind the exposed balcony line; nearer café stays dry.
    if (particle_world.z > -4.0) { discard; }
    vec2 p = UV * 2.0 - 1.0;
    float shape = 1.0 - smoothstep(0.36, 0.99, length(p));
    vec3 day = vec3(0.86, 0.92, 0.95);
    vec3 night = vec3(0.38, 0.51, 0.68);
    if (autumn_leaf) {
        float a = atan(p.x, -p.y - 0.12);
        float lobe = 0.65 + 0.12 * cos(a * 5.0) + 0.085 * cos(a * 10.0);
        float blade = 1.0 - smoothstep(lobe - 0.06, lobe, length(p + vec2(0.0, 0.12)));
        float stem = (1.0 - smoothstep(0.035, 0.07, abs(p.x))) * step(0.29,p.y) * (1.0-smoothstep(0.80,0.96,p.y));
        shape = max(blade, stem);
        day = mix(vec3(0.64,0.19,0.052), vec3(0.92,0.59,0.13), variety);
        night = day * vec3(0.39,0.45,0.61);
    }
    if (shape * opacity < 0.035) { discard; }
    ALBEDO = mix(night, day, daylight);
    ALPHA = shape * opacity * (autumn_leaf ? 0.96 : mix(0.58, 0.87, variety));
}
