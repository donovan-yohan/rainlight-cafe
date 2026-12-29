// Local to the cliff reflection in front of the bridge, in world meters.
float river_bend_weight(float station) {
    return smoothstep(206.0,241.0,station)*(1.0-smoothstep(341.0,382.0,station));
}
