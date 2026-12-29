// World-space reach around the bridge at station 420 m. Smooth joins
// leave the stronger middle current and the terminal shore independent.
float bridge_water_weight(float station) {
    return smoothstep(345.0,396.0,station) * (1.0-smoothstep(483.0,551.0,station));
}

float bridge_low_air_weight(vec3 world) {
    return bridge_water_weight(-world.z) * (1.0-smoothstep(9.0,20.0,abs(world.x-10.0))) *
           (1.0-smoothstep(-32.0,-16.0,world.y));
}
