// Anchored pigment coverage, not tessellation or a physical accumulation simulation.
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;

vec3 snow_on_surface(vec3 base, vec3 p, float upward, float shelter) {
    if (snow_cover <= 0.0 || shelter <= 0.0) { return base; }
    float drift = 0.5 + 0.25*sin(p.x*0.63+p.z*0.68+sin(p.z*0.22))
                      + 0.17*sin(p.x*1.8-p.z*1.15)*sin(p.z*1.95+p.x*0.91);
    float holds = smoothstep(0.30, 0.83, upward);
    float amount = smoothstep(0.44, 0.73, holds * (0.74 + drift*0.30) + snow_cover*0.43 - 0.24);
    vec3 snow = mix(vec3(0.67,0.77,0.86), vec3(0.91,0.94,0.94), drift);
    return mix(base, snow, amount * shelter * min(snow_cover*1.65,1.0));
}
