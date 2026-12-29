// Bounded middle reach. The bridge finish starts at 345 m and owns its own light.
float middle_packet_weight(float station) {
    return smoothstep(149.0,177.0,station)*(1.0-smoothstep(313.0,345.0,station));
}

vec3 packet_seed(vec2 id) {
    // Small cell indices, no lookup. The randomized properties belong to
    // the moving cell, not to screen coordinates or the frame number.
    vec3 v = fract(vec3(id.x,id.y,id.x+id.y)*vec3(.1031,.11369,.13787));
    v += dot(v,v.yzx+19.19);
    return fract((v.xxy+v.yzz)*v.zyx);
}

float packet_crest(vec2 q, vec2 pixel, vec2 size, vec2 offset, float skew) {
    vec2 grid = q/size+offset;
    vec3 seed = packet_seed(floor(grid)+offset*13.0);
    vec2 local = fract(grid) - vec2(mix(.40,.60,seed.x),mix(.27,.73,seed.y));
    float width = mix(.12,.36,seed.z);
    float height = mix(.039,.108,seed.x);
    float across = abs(local.x)/width;
    float tapered_height = height * mix(1.0,.12,smoothstep(.05,.96,across));
    float curve = local.y-local.x*(skew+mix(-.12,.12,seed.z))-(local.x*local.x-.017)*mix(-.88,.88,seed.y);
    vec2 cell_pixel = pixel/size;
    float narrow = max(.005,(cell_pixel.y+abs(skew)*cell_pixel.x)*.50);
    float length_fade = 1.0-smoothstep(.29,1.0,across);
    float ridge = 1.0-smoothstep(max(0.0,tapered_height*.24-narrow),tapered_height+narrow,abs(curve));
    // Zero support at cell borders even when a pixel's footprint is wide.
    vec2 edge = min(fract(grid),1.0-fract(grid));
    float border = smoothstep(0.0,.065,min(edge.x,edge.y));
    float antialias = 1.0-smoothstep(height*.69,height*2.9,narrow);
    float break_up = .77+.23*sin(local.x*15.0+local.y*8.0+seed.z*6.0);
    return ridge*length_fade*border*antialias*smoothstep(.09,.77,seed.y)*break_up;
}

// Cool paint marks and warmer sparks share advected packets, but the
// strongest direct light is admitted only by the sharper family.
vec2 middle_packets(vec2 p, vec2 pixel, float lane, float shore, float clock, float wind) {
    float wet = smoothstep(.72,3.2,shore);
    float speed = mix(.90,1.76,wind)*mix(.68,1.0,wet);
    vec2 flow = vec2(p.x + .85*sin(p.y*.043), p.y + clock*speed + .36*p.x);
    float broad = packet_crest(flow,pixel,vec2(7.1,8.8),vec2(.29,.47),.11);
    float short_crest = packet_crest(flow+vec2(.70,-.24*clock),pixel,vec2(4.9,12.7),vec2(.73,.18),-.13);
    float thread = .18*sin(p.y*.064-.62)+.12*cos(p.y*.025);
    float lane_energy = .40+.60*(1.0-smoothstep(.21,.85,abs(lane-thread)));
    float group = .47+.53*smoothstep(-.60,.74,.61*sin(p.y*.108-p.x*.23)+.39*cos(p.x*.64+p.y*.19));
    return vec2(max(broad,short_crest*.72)*wet, max(broad*.65,short_crest)*wet*lane_energy*group);
}
