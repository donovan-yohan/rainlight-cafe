// Only the upstream approach before the arches, with room for the
// previous river-bend finish and no change to the pool beyond the bridge.
float reflected_reach_weight(float station) {
    return smoothstep(298.0,338.0,station)*(1.0-smoothstep(393.0,414.0,station));
}
