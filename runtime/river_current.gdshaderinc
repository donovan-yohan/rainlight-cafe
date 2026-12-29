// Mid-gorge current. All inputs use world meters except the signed lane.
// Two crossing crest families, in finite spatial groups. Time moves crests
// downstream (toward smaller stations); it does not translate the groups.
vec4 river_current(vec2 p, vec2 footprint, float lane, float shore, float clock, float wind) {
    float station = p.y;
    float course = 0.25*sin(station*.041-1.2) + .15*cos(station*.079+.58);
    float inside = 1.0-smoothstep(.25,.94,abs(lane-course));
    float near_rock = smoothstep(.44,2.5,shore);
    float speed = mix(.42,1.05,near_rock) * mix(.88,1.58,wind);
    float x = p.x;
    float warp = 1.09*sin(x*.38+station*.041) + .47*cos(station*.23-x*.71);
    float crossing = .79*cos(x*.47-station*.052) + .59*sin(station*.16+x*.57);
    float phase_a = 1.24*(station+clock*speed) + 1.04*x + warp + 1.36*sin(station*.137+x*.31);
    float phase_b = 2.36*(station+clock*speed*.81) - .65*x + crossing + .61*cos(station*.347-x*.54);
    float group_a = smoothstep(-.10,.87,.60*sin(x*.83-station*.113)+.40*cos(x*.37+station*.241));
    float group_b = smoothstep(.07,.88,.69*cos(x*.54+station*.163)+.31*sin(x*1.08-station*.132));
    // Filter at the projected world footprint, evaluated before branching.
    float fade_a = 1.0-smoothstep(.95,3.12,dot(footprint,vec2(1.32,1.36)));
    float fade_b = 1.0-smoothstep(.78,2.85,dot(footprint,vec2(.92,2.54)));
    float a = sin(phase_a)*group_a*fade_a;
    float b = sin(phase_b)*group_b*fade_b;
    float taper = near_rock*(.37+.63*inside);
    float crease = smoothstep(.50,.91,sin(phase_a))*group_a*fade_a;
    crease = max(crease,.66*smoothstep(.68,.96,sin(phase_b))*group_b*fade_b);
    return vec4((.017*a-.010*b)*taper, (.031*a+.021*b)*taper,
                crease*taper, (.58*a+.42*b)*taper);
}
