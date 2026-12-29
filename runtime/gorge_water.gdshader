shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled;
#include "res://sky_palette.gdshaderinc"

uniform sampler2D river_field : repeat_disable, filter_linear;
uniform sampler2D ripple_marks : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 field_bounds = vec4(-48.0,-944.0,48.0,-44.0);
uniform float river_clock = 0.0;
uniform float daylight = 1.0;
uniform float rain_amount = 0.0;
varying vec3 world_pos;

void vertex() { world_pos = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz; }

void fragment() {
    vec3 p = world_pos;
    vec2 field_uv = (p.xz-vec2(field_bounds.x,field_bounds.w))/vec2(field_bounds.z-field_bounds.x,field_bounds.y-field_bounds.w);
    vec3 bank = texture(river_field,field_uv).rgb;
    float station = -p.z;
    float across = bank.b*2.0-1.0;
    float basin = smoothstep(0.14,0.88,bank.r);
    float meter_per_pixel = max(length(dFdx(p)),length(dFdy(p)));
    float fine = 1.0-smoothstep(0.8,4.0,meter_per_pixel);
    // Advect along the authored channel, not across a flat global XY grid.
    // Negative station speed moves the pattern downstream toward the near bend.
    float flow = station + river_clock*(1.55+rain_amount*0.8);
    vec2 uv_a = vec2(across*0.53+0.12*sin(station*0.041), flow*0.027);
    vec2 uv_b = vec2(across*0.89+flow*0.008, (station+river_clock*2.30)*0.064);
    vec3 a = texture(ripple_marks,uv_a).rgb;
    vec3 b = texture(ripple_marks,uv_b+vec2(0.13,0.27)).rgb;
    float drift = sin(flow*0.75+across*2.8+2.6*a.b);
    float cross_wave = cos(flow*1.18-across*6.8+2.3*b.g);
    vec3 n = normalize(vec3(0.097*(a.g-0.5)+0.045*cross_wave*fine,1.0,0.22*(b.g-0.5)+0.047*drift*fine));
    vec3 eye = normalize(INV_VIEW_MATRIX[3].xyz-p);
    vec3 reflected = reflect(-eye,n);
    vec3 air = sky_air_color(reflected);
    float fresnel = 0.23+0.77*pow(1.0-clamp(dot(n,eye),0.0,1.0),4.1);
    // The narrow gorge reflects dark walls near both shores. Central sky is
    // exposed more at shallow view angles. This is painted directional
    // reflectance, not a secondary scene render or screen-space reflection.
    float centre_lane = smoothstep(0.14,0.87,1.0-abs(across+0.27*sin(station*0.039)+0.19*(a.g-0.5)));
    float wall = mix(0.24,0.88,centre_lane)*mix(0.73,1.0,bank.g);
    vec3 deep = mix(vec3(0.045,0.16,0.20),vec3(0.084,0.32,0.34),daylight);
    vec3 shallows = mix(vec3(0.095,0.19,0.22),vec3(0.26,0.46,0.38),daylight);
    vec3 body = mix(shallows,deep,basin);
    vec3 wall_tint = mix(vec3(0.10,0.24,0.30),vec3(0.30,0.50,0.52),daylight);
    vec3 color = mix(body,mix(wall_tint,air,wall),fresnel*0.77);
    color += vec3(0.075,0.118,0.124)*(a.g-0.5)*mix(0.65,1.0,daylight);
    // Short painted strokes with derivative feathering for the long sightline.
    float wave = a.r * (0.34+0.66*b.g) + 0.27*b.r;
    float feather = clamp(fwidth(wave)*0.48,0.036,0.12);
    float streak = smoothstep(0.14-feather,0.48+feather,wave) * mix(0.19,1.0,centre_lane);
    float fine_streak = smoothstep(0.20,0.61,b.b)*fine*mix(0.4,1.0,centre_lane);
    vec3 ink = mix(vec3(0.20,0.35,0.48),mix(vec3(0.51,0.73,0.77),air,0.36),daylight);
    color = mix(color,ink,(streak*0.70+fine_streak*0.24)*mix(0.50,1.0,daylight));
    float side_band = smoothstep(0.018,0.085,bank.g)*(1.0-smoothstep(0.14,0.53,bank.g));
    float eddy = smoothstep(0.39,0.77,a.g*0.52+b.r*0.58+0.15*drift);
    color = mix(color,ink,side_band*eddy*mix(0.40,0.70,daylight));
    float facing_sun = max(dot(reflected,toward_sun),0.0);
    float sparkle = smoothstep(0.74,0.97,facing_sun)*streak*day_clear;
    color = mix(color,mix(horizon_sun_tint,vec3(1.0,0.91,0.69),0.43),sparkle*0.67);
    ALBEDO = color;
}
