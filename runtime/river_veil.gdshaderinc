// Bounded low-air blend at opaque endpoints, in Godot world meters.
float river_veil_weight(vec3 world, float rain) {
    float station = -world.z;
    float span = smoothstep(125.0,174.0,station)*(1.0-smoothstep(365.0,416.0,station));
    float channel = 1.0-smoothstep(12.0,26.0,abs(world.x-10.0));
    float floor_air = 1.0-smoothstep(-35.0,-30.4,world.y);
    float wet = smoothstep(.12,.98,rain);
    return .82*span*channel*floor_air*wet;
}
