// Visible reach beside the café, ending before the bridge-approach finish.
float quiet_water_weight(float station) {
    return smoothstep(145.0,157.0,station)*(1.0-smoothstep(223.0,244.0,station));
}

// A broad, slightly meandering current runs between quiet pockets. The
// occupancy pattern depends on the reach; individual crests travel through it.
vec2 quiet_water_crests(vec2 p, vec2 footprint, float lane, float clock, float wind) {
    float axis = .22*sin((p.y-155.0)*.051)-.13+.08*sin(p.y*.131);
    float jet = 1.0-smoothstep(.16,.74,abs(lane-axis));
    float groups = .22+.78*smoothstep(-.23,.83,.70*cos((p.y-179.0)*.146+p.x*.52)
                         +.30*sin((p.y-175.0)*.287-p.x*.38));
    float speed = mix(.88,1.60,wind);
    vec2 flow = vec2(p.x + .83*sin(p.y*.10), p.y + speed*clock + .63*sin(p.x*.55));
    float primary = packet_crest(flow,footprint,vec2(7.2,10.3),vec2(.58,.39),.18);
    float split = packet_crest(flow+vec2(.48,-.27*clock),footprint,vec2(4.8,12.3),vec2(.23,.79),-.09);
    float ribbon = max(primary,.76*split)*groups*(.37+.63*jet);
    float flash = max(primary*.84,split)*(.66+.34*groups)*(.68+.32*jet);
    return vec2(ribbon,flash);
}
