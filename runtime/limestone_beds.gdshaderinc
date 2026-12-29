// Dry-wall pigment only. Bedding axes are in world metres; Godot -Z is
// downstream station. The paint does not rotate the normal or change shadows.
float limestone_reach(vec3 p) {
    float s = -p.z;
    return smoothstep(157.0,184.0,s)*(1.0-smoothstep(268.0,295.0,s))
        * smoothstep(-6.0,5.5,p.y)*(1.0-smoothstep(60.0,73.0,p.y))
        * smoothstep(12.0,20.0,p.x)*(1.0-smoothstep(53.0,68.0,p.x));
}

float limestone_mark(float d, float inside, float outside, float footprint) {
    return 1.0-smoothstep(max(0.0,inside-footprint),outside+footprint,abs(d));
}

vec4 limestone_beds(vec3 p, float slope, vec3 pigment, float pixel_m, float wet) {
    float s = -p.z - 219.0;
    // Irregularly spaced, a little warped but never tiled. Not every seam is
    // exposed the full distance; soft edges are in metres, not atlas UVs.
    float h = p.y + s*.128 - (p.x-32.0)*.205;
    float long_fold = 1.24*sin(s*.063 + .21*sin(s*.119));
    float warp = long_fold + .29*sin(s*.39 + p.x*.11) + .16*sin(s*.81-p.x*.44);
    float bed_h = h + warp;
    float grain = .54*sin(s*.195+p.x*.37+p.y*.125)+.46*sin(s*.107-p.x*.63+p.y*.229);
    float rain_run = .55*sin(s*.48+p.x*.30+p.y*.06) + .45*sin(s*.24-p.x*.53-p.y*.09);
    float block = smoothstep(-.48,.63, grain*.65 + rain_run*.28);

    float f = min(pixel_m*.62,1.45);
    float show_fines = 1.0-smoothstep(.60,2.5,pixel_m);
    float lower = smoothstep(-39.0,-31.0,s)*(1.0-smoothstep(14.0,28.0,s));
    float middle = smoothstep(-19.0,-7.0,s)*(1.0-smoothstep(40.0,55.0,s));
    float upper = smoothstep(-3.0,7.0,s)*(1.0-smoothstep(43.0,60.0,s));
    float brow = smoothstep(12.0,21.0,s)*(1.0-smoothstep(41.0,63.0,s));
    float light_bed = max(max(limestone_mark(bed_h-7.8,1.55,4.35,f)*lower,
                              limestone_mark(bed_h-25.2,1.25,3.67,f)*middle),
                          max(limestone_mark(bed_h-43.4,1.94,4.85,f)*upper,
                              limestone_mark(bed_h-60.6,.98,3.22,f)*brow));
    // Prefer fractured runs with quiet gaps over a continuous painted stripe.
    float exposure = .52*sin(s*.295+p.x*.41) + .33*sin(s*.195-p.x*.21) + .15*sin(bed_h*.72+p.x*.83);
    light_bed *= mix(.32,1.0,smoothstep(-.41,.39,exposure));
    float seams = max(max(limestone_mark(bed_h-11.5,.05,.89,f)*lower,
                          limestone_mark(bed_h-28.7,.04,.78,f)*middle),
                      max(limestone_mark(bed_h-49.2,.06,.94,f)*upper,
                          limestone_mark(bed_h-63.0,.09,.75,f)*brow));
    seams *= mix(.35,1.0,smoothstep(-.21,.76,rain_run+grain*.26));
    float runoff = smoothstep(.27,.90,rain_run)*smoothstep(.51,.90,block);
    float stain = (1.0-smoothstep(.10,.46,slope))*runoff;
    vec3 rock = mix(vec3(.38,.405,.407),vec3(.55,.516,.46),block);
    rock = mix(rock,vec3(.69,.600,.49),light_bed*.79);
    // Carry the actual atlas detail, but reduce its low-frequency wash. Most
    // visible contrast comes from weathered beds and the real opaque lighting.
    float atlas = dot(pigment,vec3(.25,.56,.19));
    rock *= clamp(.81+.43*atlas,.86,1.15);
    rock *= (1.0-seams*(.24+.12*wet)*show_fines)*(1.0-stain*(.10+.15*wet));

    // Tilt and a broad local catchment shape are both required. Do not
    // color steep runoff green or pretend up-facing faces are all turf.
    float basin = smoothstep(.52,.87,slope)*smoothstep(.18,.84,grain+light_bed*.57);
    vec3 sediment = mix(vec3(.255,.276,.179),vec3(.42,.402,.272),block);
    rock = mix(rock,sediment,basin*.74)*(1.0-.14*wet);
    float holds = mix(.43, .98, smoothstep(.26,.80,slope)*(.57+block*.43));
    return vec4(rock,holds);
}
