shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled;
#include "res://sky_palette.gdshaderinc"
uniform sampler2D river_field : repeat_disable, filter_linear;
uniform sampler2D river_reaches : repeat_disable, filter_linear_mipmap_anisotropic;
uniform float river_clock = 0.0;
uniform float daylight = 1.0;
uniform float rain_amount = 0.0;
varying vec3 world_pos;
void vertex() { world_pos = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz; }
vec2 reach_uv(float lane, float station) { return vec2((lane+1.12)/2.24,(station-34.0)/990.0); }
void fragment() {
    vec3 p=world_pos;
    vec3 bed=texture(river_field,vec2((p.x+48.0)/96.0,(-p.z-44.0)/900.0)).rgb;
    float lane=bed.b*2.0-1.0;
    float station=-p.z;
    float interior=smoothstep(0.14,0.78,bed.g);
    float bend=0.038*sin(station*0.044+lane*2.1);
    // A slow bounded drift keeps the unique marks inside their authored reaches.
    // It is quasi-periodic motion, not a fluid simulation or a wrapping tile.
    float current=river_clock*(1.0+rain_amount*.45);
    float transport=5.2*sin(current*.096)+1.2*sin(current*.233);
    float wave_a=transport*mix(.45,1.48,interior);
    float wave_b=1.3*sin(current*.148)+transport*.54;
    vec3 fixed_field=texture(river_reaches,reach_uv(lane,station)).rgb;
    vec3 main_flow=texture(river_reaches,reach_uv(lane+bend,station+wave_a)).rgb;
    vec3 bank_flow=texture(river_reaches,reach_uv(lane-.65*bend,station+wave_b)).rgb;
    float metres_per_pixel=max(length(dFdx(p)),length(dFdy(p)));
    float detail=1.0-smoothstep(1.15,6.0,metres_per_pixel);
    vec3 n=normalize(vec3((bank_flow.g-.14)*.095+detail*.029*sin(station*.31+wave_b+lane*9.4),1.0,
                          -.036+main_flow.r*.13+(.5-fixed_field.b)*.022));
    vec3 eye=normalize(INV_VIEW_MATRIX[3].xyz-p);
    vec3 ray=reflect(-eye,n);
    vec3 sky=sky_air_color(ray);
    float fresnel=pow(1.0-clamp(dot(eye,n),0.0,1.0),3.2);
    float channel=smoothstep(.19,.89,bed.r);
    vec3 shelf=mix(vec3(.078,.139,.158),vec3(.289,.401,.322),daylight);
    vec3 pool=mix(vec3(.037,.113,.15),vec3(.087,.265,.280),daylight);
    vec3 body=mix(shelf,pool,channel);
    vec3 walls=mix(vec3(.085,.145,.206),vec3(.248,.346,.321),daylight);
    vec3 reflectance=mix(walls,sky,smoothstep(.06,.76,fixed_field.b)*(.65+.35*interior));
    vec3 color=mix(body,reflectance,.24+.62*fresnel);
    float rough_bed=1.0-smoothstep(.0,.7,bed.r);
    color*=1.0-(.11+.11*rough_bed)*(1.0-smoothstep(.035,.22,bed.g));
    float shoulder=clamp(fwidth(main_flow.r)*.34,.026,.12);
    float stroke=smoothstep(.34-shoulder,.78+shoulder,main_flow.r)*(.44+.56*interior)*(.35+.65*detail);
    float eddy=smoothstep(.14,.65,bank_flow.g)*mix(.80,.32,interior)*(.26+.74*detail);
    vec3 ink=mix(vec3(.16,.26,.34),mix(vec3(.42,.65,.65),sky,.52),daylight);
    color=mix(color,ink,clamp(stroke*.85+eddy*.72,0.0,.83));
    float golden=(1.0-smoothstep(.26,.64,toward_sun.y))*day_clear;
    float aligned=pow(max(dot(ray,toward_sun),0.0),12.0);
    float long_glow=golden*aligned*smoothstep(.38,.81,fixed_field.b);
    color=mix(color,mix(horizon_sun_tint,vec3(.99,.90,.69),.48),long_glow*(.13+.64*stroke));
    ALBEDO=color;
}
