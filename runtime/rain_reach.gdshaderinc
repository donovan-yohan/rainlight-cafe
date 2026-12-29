// Low-air density relief ahead of the bridge, in Godot world meters.
// These are opaque scene endpoints, not screen coordinates or a fog volume.
float rain_reach_weight(vec3 world, float rain, float snow) {
    float station = -world.z;
    float span = smoothstep(320.0,343.0,station)*(1.0-smoothstep(359.0,394.0,station));
    float axis = 9.7 + .036*(station-349.0) + .78*sin((station-349.0)*.079);
    float channel = 1.0-smoothstep(4.7,8.4,abs(world.x-axis));
    float low = 1.0-smoothstep(-33.8,-26.5,world.y);
    float wet = smoothstep(.012,.27,rain+.78*snow);
    return span*channel*low*wet;
}
