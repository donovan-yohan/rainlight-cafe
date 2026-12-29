// One angular palette for visible sky and the limit of aerial perspective.
uniform vec3 zenith_tint : source_color = vec3(0.20, 0.48, 0.69);
uniform vec3 horizon_tint : source_color = vec3(0.71, 0.84, 0.85);
uniform vec3 horizon_sun_tint : source_color = vec3(0.94, 0.85, 0.65);
uniform vec3 toward_sun = vec3(0.0, 0.81, -0.58);
uniform float day_clear = 0.92;

vec3 sky_air_color(vec3 ray) {
    float elevation = max(ray.y, 0.0);
    float zenith = smoothstep(0.08, 0.84, elevation);
    float alignment = max(dot(ray, toward_sun), 0.0);
    float sunward = pow(alignment, 20.0) * (1.0 - smoothstep(0.24, 0.81, elevation));
    vec3 pale = mix(horizon_tint, horizon_sun_tint, sunward * day_clear * 0.78);
    return mix(pale, zenith_tint, zenith);
}
