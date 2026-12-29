// Open-water run before the bridge; neither shore contact nor the arch reach
// is part of this finish. Stations and distances are world meters.
float rolling_water_weight(float station, float bank_distance) {
    return smoothstep(144.0,161.0,station) * (1.0-smoothstep(296.0,324.0,station))
           * smoothstep(1.35,3.75,bank_distance);
}

// One rounded crest and wider lee shoulder share a finite moving footprint.
// Fade at each cell edge before a new seed can change the shape.
vec2 rolling_patch(vec2 world, vec2 footprint, vec2 size, vec2 offset, float tilt) {
    vec2 grid = world/size+offset;
    vec2 local = fract(grid);
    vec3 seed = packet_seed(floor(grid)+offset*29.0);
    vec2 q = local-vec2(mix(.37,.62,seed.x),mix(.35,.62,seed.y));
    float width = mix(.13,.43,seed.z);
    float tip = smoothstep(.20,1.0,abs(q.x)/width);
    float curve = q.y-q.x*(tilt+mix(-.23,.17,seed.y))-q.x*q.x*mix(-.70,.88,seed.x);
    float height = mix(.048,.137,seed.x)*(1.0-.77*tip);
    float pixel = max(.006, (1.18*footprint.y+.70*footprint.x)/size.y*.48);
    float crest = 1.0-smoothstep(.13*height,max(.16*height,height+pixel),abs(curve));
    float lee = 1.0-smoothstep(.18*height,height*1.53+pixel,abs(curve+.79*height));
    vec2 border = min(local,1.0-local);
    float mass = (1.0-tip)*smoothstep(0.0,.11,min(border.x,border.y))
                 *(1.0-smoothstep(height*.55,height*1.83,pixel))*smoothstep(.12,.62,seed.y);
    return vec2(crest,lee*(1.0-.72*crest))*mass;
}

// A meandering lane with intermittent transverse crest/lee pairs.
// The phases advance downstream (toward lower station); the banks are fixed.
// Use the incoming footprint instead of derivatives inside the material branch.
vec3 rolling_water_shapes(vec2 p, vec2 footprint, float lane, float clock, float wind) {
    float bend = .24*sin((p.y-156.0)*.063)-.10+.05*cos(p.y*.16);
    float thread = 1.0-smoothstep(.18,.76,abs(lane-bend));
    float lengthwise = clock*mix(1.10,2.05,wind);
    vec2 flow = vec2(p.x+1.03*sin(p.y*.112),p.y+lengthwise+.74*sin(p.x*.39+p.y*.076));
    vec2 long_patch = rolling_patch(flow,footprint,vec2(10.0,13.3),vec2(.23,.57),.19);
    vec2 short_patch = rolling_patch(flow+vec2(1.17,-.19*lengthwise),footprint,vec2(7.1,9.7),vec2(.64,.21),-.14);
    float bed = .55+.45*smoothstep(-.56,.58,sin(p.y*.147+p.x*.35)+.20*sin(p.y*.31));
    vec2 rolls = max(long_patch,short_patch*.71)*(.38+.62*thread)*bed;
    return vec3(rolls,thread*bed);
}
