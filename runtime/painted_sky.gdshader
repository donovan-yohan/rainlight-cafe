shader_type sky;
#include "res://sky_palette.gdshaderinc"
uniform float night_clear = 0.0;

float stars(vec3 ray) {
    vec2 coords = vec2(atan(ray.x,-ray.z),asin(clamp(ray.y,-1.0,1.0))) * vec2(192.0,116.0);
    vec2 cell = floor(coords);
    float id = fract(sin(dot(cell,vec2(127.1,311.7))) * 43758.5453);
    vec2 offset = vec2(fract(id*713.41),fract(id*891.31))*0.66+0.17;
    float shape = 1.0-smoothstep(0.045,0.133,length(fract(coords)-offset));
    return shape*step(0.94,id)*smoothstep(.08,.51,ray.y);
}

void sky() {
    vec3 ray = EYEDIR;
    float sun_sin2 = dot(cross(ray, toward_sun), cross(ray, toward_sun));
    float forward = step(0.0, dot(ray, toward_sun));
    float disk = (1.0 - smoothstep(0.000094, 0.000132, sun_sin2)) * forward;
    float aureole = exp(-sun_sin2 * 185.0) * forward * 0.24;
    vec3 light = mix(horizon_sun_tint, vec3(1.0, 0.99, 0.88), 0.76);
    COLOR = mix(sky_air_color(ray), light, (disk + (1.0 - disk) * aureole) * day_clear);
    if (night_clear > 0.01) { COLOR += vec3(.24,.29,.39) * stars(ray) * night_clear; }
}
