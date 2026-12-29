// Godot world metres; x is right bank and -z is river station.
// Affect only the inhabited dry shelf, not the reach at water elevation.
float terrace_night_reach(vec3 p) {
    return smoothstep(104.0, 145.0, -p.z) * (1.0 - smoothstep(273.0, 336.0, -p.z))
         * smoothstep(12.0, 21.0, p.x) * smoothstep(-19.0, -5.0, p.y);
}

vec3 terrace_night_rock(vec3 n) {
    // Open valley-facing facets and shelves catch more of the sky than
    // steep rear-facing cuts. No texture frequency in this lighting band.
    float exposed = dot(n, vec3(-0.79, 0.54, 0.29));
    float band = 0.016 + 0.062 * smoothstep(0.20, 0.61, exposed)
                       + 0.028 * smoothstep(0.67, 0.91, exposed);
    return vec3(0.49, 0.66, 0.86) * band;
}

vec3 terrace_night_architecture(vec3 n, int role) {
    float exposed = smoothstep(0.05, 0.80, dot(n, vec3(-0.74, 0.47, 0.48)));
    float upper = smoothstep(-0.12, 0.50, n.y);
    // Under-eaves and recesses stay dark; retain original material pigment.
    if (role == 4) { return vec3(0.039, 0.063, 0.087) * upper * mix(0.35, 1.0, exposed); }
    if (role == 5) { return vec3(0.060, 0.055, 0.051) * mix(0.30, 1.0, max(upper, exposed)); }
    if (role == 3) { return vec3(0.122, 0.082, 0.050) * mix(0.18, 1.0, exposed); }
    return vec3(0.088, 0.058, 0.033) * mix(0.12, 1.0, max(upper, exposed));
}
