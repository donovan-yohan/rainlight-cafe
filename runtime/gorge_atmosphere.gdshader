shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never, depth_test_disabled;
#include "res://sky_palette.gdshaderinc"
#include "res://bridge_water.gdshaderinc"
#include "res://rain_reach.gdshaderinc"
#include "res://river_veil.gdshaderinc"
uniform sampler2D scene_color : hint_screen_texture, repeat_disable, filter_nearest;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D cached_noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D cloud_banks : repeat_disable, filter_linear;
uniform float nature_clock = 0.0;
uniform float cloud_amount = 0.12;
uniform float rain_amount = 0.0;
uniform float wind_level = 0.30;
uniform float falling_snow = 0.0;
uniform float lightning = 0.0;
uniform float daylight = 1.0;
uniform vec3 sun_tint : source_color = vec3(1.0,0.92,0.75);
uniform vec3 cloud_lit : source_color = vec3(0.97,0.97,0.94);
uniform vec3 cloud_shade : source_color = vec3(0.55,0.69,0.82);
uniform bool atmosphere_enabled = true;
uniform bool clouds_enabled = true;
uniform bool channel_mist_enabled = true;
uniform bool backreach_air_enabled = true;
uniform bool bridge_low_air_enabled = true;
uniform bool rain_reach_enabled = true;
uniform bool storm_channel_enabled = true;
uniform bool river_veil_enabled = true;
uniform bool bridge_basin_enabled = true;
uniform bool bridge_tail_enabled = true;
// Twelve finite analytic corridors; no additional texture fetch or pass.
uniform vec4 shaft_corridors[12];
uniform float shaft_radius = 6.0;
uniform float shaft_length = 160.0;
uniform float shaft_strength = 0.22;
uniform float gorge_level = -25.0;

vec3 authored_bank(vec2 uv, float tile) {
    // The fitted lobe surface supplies the silhouette and form values.
    // Brush variation rides on the bank instead of crawling across the sky.
    float brush = texture(cached_noise, uv*vec2(4.4,3.1)+tile*0.37).r-0.5;
    vec3 field = texture(cloud_banks, vec2((uv.x + tile) / 3.0, uv.y)).rgb;
    field.g += brush*0.12*field.r;
    return field;
}

vec3 cloud_fields(vec3 ray) {
    // Projected banks have different angular sizes and drift rates, not the
    // same billboard scaled down. Each occupies a disjoint elevation band.
    vec2 p = vec2(atan(ray.x,-ray.z), asin(clamp(ray.y,-1.0,1.0)));
    float rate = 0.007 + wind_level*0.024;
    float drift = sin(nature_clock*rate)*0.060;
    vec2 uv = vec2(0.5) + (vec2(p.x, -p.y) - vec2(0.095 + drift, -0.608)) / vec2(0.356,0.178);
    if (all(greaterThan(uv,vec2(0.0))) && all(lessThan(uv,vec2(1.0)))) {
        return authored_bank(uv,0.0);
    }
    uv = vec2(0.5) + (vec2(p.x, -p.y) - vec2(-0.104 + sin(nature_clock*rate*.72)*.049, -0.447)) / vec2(0.334,0.136);
    if (all(greaterThan(uv,vec2(0.0))) && all(lessThan(uv,vec2(1.0)))) {
        return authored_bank(uv,1.0);
    }
    uv = vec2(0.5) + (vec2(p.x, -p.y) - vec2(0.133 + sin(nature_clock*rate*.43)*.035, -0.353)) / vec2(0.285,0.051);
    if (all(greaterThan(uv,vec2(0.0))) && all(lessThan(uv,vec2(1.0)))) {
        return authored_bank(uv,2.0);
    }
    return vec3(0.0);
}

float bridge_basin_weight(vec3 world, float rain) {
    float station = -world.z;
    float reach = smoothstep(255.0,385.0,station)*(1.0-smoothstep(463.0,585.0,station));
    float basin = 1.0-smoothstep(17.0,39.0,abs(world.x-10.0));
    float low_bank = 1.0-smoothstep(-19.0,4.0,world.y);
    return reach*basin*low_bank*smoothstep(.30,.94,rain);
}

float bridge_tail_weight(vec3 world) {
    float station = -world.z;
    float reach = smoothstep(424.0,474.0,station)*(1.0-smoothstep(528.0,575.0,station));
    float channel = 1.0-smoothstep(7.0,18.0,abs(world.x-10.0));
    float floor_air = 1.0-smoothstep(-34.0,-27.0,world.y);
    return reach*channel*floor_air;
}

void vertex() { POSITION=vec4(VERTEX.xy,1.0,1.0); }
void fragment() {
    float depth = texture(scene_depth,SCREEN_UV).r;
    // Native Compatibility is OpenGL NDC [-1,1], with Godot reverse Z.
    vec4 view_h = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.0-1.0,depth*2.0-1.0,1.0);
    vec3 view = view_h.xyz/view_h.w;
    vec3 world = (INV_VIEW_MATRIX*vec4(view,1.0)).xyz;
    vec3 eye = INV_VIEW_MATRIX[3].xyz;
    vec3 ray = normalize(world-eye);
    float distance_m = min(max(-view.z,0.0),1800.0);
    // Reverse-Z clears to zero. An arbitrary 1e-5 cutoff mistakes real
    // >1.4 km ridge pixels for sky with the imported 0.05..2000 m camera.
    bool sky = depth <= 0.0;
    // Leave the original framebuffer untouched in clean air. Even a nominal
    // screen-colour pass-through can quantize colour on GL Compatibility.
    if (!sky && distance_m <= 45.0) { discard; }
    if (sky && (!clouds_enabled || cloud_amount <= 0.001)) { discard; }
    vec3 result = texture(scene_color,SCREEN_UV).rgb;
    // Clouds affect only observable sky; animated uniforms never rebuild sky radiance.
    if (sky) {
        vec3 field = cloud_fields(ray);
        float shade = clamp(field.g/max(field.r,0.01),0.0,1.0);
        float forms = mix(shade, smoothstep(.25,.72,shade),.58);
        vec3 paint = mix(cloud_lit,cloud_shade,forms);
        float rim = field.b/max(field.r,0.01);
        float facing = .42+.58*pow(max(0.0,dot(ray,toward_sun)),3.0);
        paint += sun_tint * rim * facing * .095 * daylight * (1.0-rain_amount);
        // Broad overlapping stratiform masses; heavy-cloud keeps open cuts,
        // overcast closes them without amplifying fine-grained patch noise.
        vec2 ang = vec2(atan(ray.x,-ray.z), asin(clamp(ray.y,-1.0,1.0)));
        vec2 drift = vec2(nature_clock*(0.0007 + wind_level*0.0028), nature_clock*.00024);
        vec2 uv = vec2(ang.x*.83+ang.y*.15,ang.y*1.85+ang.x*.23)-drift;
        float broad = texture(cached_noise,uv+vec2(0.37,0.05)).r;
        float rag = texture(cached_noise,uv*vec2(2.6,1.74)+vec2(0.18,0.61)-drift*.38).r;
        float layer = broad*.89 + rag*.11;
        float gap = mix(.71,.36,smoothstep(.26,.80,cloud_amount));
        float mass = smoothstep(gap-.09,gap+.12,layer);
        float closed = smoothstep(.71,.86,cloud_amount);
        float deck = mix(mass*smoothstep(.19,.60,cloud_amount),.95+.05*mass,closed);
        float horizon = 1.0-smoothstep(.10,.61,ang.y);
        float ceiling_light = smoothstep(.16,.82,layer*mix(.75,.38,closed)+horizon*.36+closed*.13);
        vec3 slab = mix(cloud_shade,cloud_lit,ceiling_light);
        float far_bank = 1.0-smoothstep(.31,.43,ang.y);
        paint = mix(paint,sky_air_color(ray),far_bank*.27);
        result = mix(result,paint,field.r * mix(.73,.98,daylight) * (1.0-deck*.88));
        result = mix(result,slab,deck*.96);
        float storm_center = pow(max(dot(ray,normalize(vec3(0.11,0.31,-1.0))),0.0),16.0);
        result += vec3(.19,.23,.30) * lightning * storm_center * deck;
    }
    if (atmosphere_enabled && !sky && distance_m > 45.0) {
        float clean_foreground = smoothstep(45.0,110.0,distance_m);
        float far_layer = smoothstep(135.0,1550.0,distance_m);
        float low = 1.0-smoothstep(gorge_level-20.0,gorge_level+85.0,world.y);
        vec2 mist_uv = world.xz*0.0022+vec2(nature_clock*(-0.00035-wind_level*.0013),-nature_clock*0.00025);
        float mist_a = texture(cached_noise,mist_uv).r;
        float mist_b = texture(cached_noise,mist_uv*2.3+vec2(0.4,nature_clock*0.0004)).r;
        float mist = smoothstep(0.25,0.72,mist_a*0.75+mist_b*0.25);
        float low_sun = smoothstep(0.04,0.16,toward_sun.y)*(1.0-smoothstep(0.26,0.52,toward_sun.y));
        float alignment = max(dot(ray,toward_sun),0.0);
        float sunlit_valley = pow(alignment,23.0)*low_sun*day_clear;
        float valley_height = 1.0-smoothstep(gorge_level+30.0,gorge_level+155.0,world.y);
        float haze = clean_foreground*(0.055+0.80*far_layer+low*mist*(0.14+cloud_amount*0.22));
        haze += sunlit_valley*valley_height*smoothstep(90.0,520.0,distance_m)*0.26;
        float winter_visibility = falling_snow*(0.28+0.44*wind_level);
        // Reduce only rain extinction on the channel floor and low banks.
        // Both base-haze mixes use this term; the sky, snow, wisps and flash do not.
        float rain_density = rain_amount*.30;
        if (bridge_basin_enabled && rain_amount > .30) {
            rain_density -= rain_amount*.16*bridge_basin_weight(world,rain_amount);
        }
        float wet_extinction = (rain_density+winter_visibility)*smoothstep(46.0,510.0,distance_m);
        haze = min(haze+wet_extinction,0.95);
        float station = -world.z;
        float bridge_low_air = bridge_low_air_enabled ? bridge_low_air_weight(world) : 0.0;
        // Wind and weather still fill the gorge. In fair weather the low
        // channel stays more open than the sky-coloured band above it.
        float storm_load = clamp(rain_amount*.88+falling_snow*.93+cloud_amount*.30,0.0,1.0);
        haze *= 1.0-bridge_low_air*mix(.43,.12,storm_load);
        float work = smoothstep(412.0,475.0,station)*(1.0-smoothstep(553.0,620.0,station));
        work *= (1.0-smoothstep(18.0,43.0,abs(world.x-10.0))) * (1.0-smoothstep(-17.0,4.0,world.y));
        work *= float(backreach_air_enabled);
        // Keep the mineral foot distinct from the open water. Fade this
        // relief in precipitation rather than lifting the whole backdrop.
        float clear_weather = (1.0-rain_amount*.72)*(1.0-falling_snow*.85);
        haze *= 1.0-work*.30*clear_weather;
        // Finite distance remains readable; only the tail converges on the
        // exact sky gradient through the same ray and sunward palette.
        vec3 air = sky_air_color(ray);
        if (rain_reach_enabled) {
            float relief = rain_reach_weight(world,rain_amount,falling_snow);
            if (relief > 0.0) {
                // Open a shallow corridor without replacing the remaining
                // haze, the independently clipped wisps, or the water color.
                float storm_relief = .205+.065*smoothstep(.80,.92,rain_amount);
                haze *= 1.0-relief*mix(storm_relief,.150,smoothstep(.10,.76,falling_snow));
            }
        }
        if (river_veil_enabled && rain_amount > .12) {
            // Keep the low rain veil continuous along the channel. Broad depth
            // extinction remains; the sampled mist is still used by the banks,
            // separate wisps and lightning. Stations and heights are world meters.
            float veil = river_veil_weight(world,rain_amount);
            if (veil > 0.0) {
                float continuous = clean_foreground*(.055+.80*far_layer+low*.42*(.14+cloud_amount*.22));
                haze = mix(haze,min(continuous+wet_extinction,.95),veil);
            }
        }
        // Clear some low air behind the bridge, not the near approach or the
        // wall above it. Keep the water and both wind-driven wisp layers.
        if (bridge_tail_enabled && rain_amount > .42 && station > 424.0 && station < 575.0 && world.y < -27.0) {
            haze *= 1.0-.38*smoothstep(.42,.98,rain_amount)*bridge_tail_weight(world);
        }
        result = mix(result,air,haze);
        // Separate river mist from the higher canyon bank. These world-height
        // bands break into finite patches; the existing scene depth clips them.
        float range_m = length(world-eye);
        float deck_y = -19.0 + 3.2*sin(world.z*.014+world.x*.018);
        float t = (deck_y-eye.y)/min(ray.y,-0.0001);
        vec3 at = eye + ray*t;
        float noise = texture(cached_noise,at.xz*vec2(.012,.004)+mist_uv*.43).r;
        float stream = step(0.0,t)*step(ray.y,-.001)*smoothstep(86.0,208.0,t)*(1.0-smoothstep(0.0,38.0,t-range_m+17.0));
        stream *= smoothstep(.37,.69,noise)*(1.0-smoothstep(320.0,820.0,t));
        float ribbon = smoothstep(-1.0,0.0,(world.y+3.0)/5.5)*(1.0-smoothstep(0.0,1.0,(world.y+3.0)/5.5));
        ribbon *= smoothstep(116.0,320.0,distance_m)*mist*(1.0-far_layer);
        if (channel_mist_enabled) {
            // Only rework the low river corridor. Leave foreground, sky,
            // shafts, high haze and the distant convergence in place.
            float reach = smoothstep(150.0,245.0,-world.z)*(1.0-smoothstep(610.0,855.0,-world.z));
            float canyon = (1.0-smoothstep(22.0,49.0,abs(world.x))) * (1.0-smoothstep(-26.0,-8.0,world.y));
            float gap = reach*canyon;
            float weather = clamp(rain_amount*.78+falling_snow*.88+cloud_amount*.25,0.0,1.0);
            float in_front = 1.0-smoothstep(-14.0,1.0,t-range_m);
            float wisps = smoothstep(.45,.76,noise)*in_front;
            float pocket = pow(mist,1.7)*smoothstep(245.0,460.0,t)*in_front;
            stream = mix(stream,stream*mix(.24,.68,weather)*wisps + pocket*.20*weather,gap);
            float inner_gorge = smoothstep(270.0,440.0,-world.z)*(1.0-smoothstep(650.0,895.0,-world.z));
            inner_gorge *= 1.0-smoothstep(25.0,56.0,abs(world.x));
            ribbon *= mix(1.0,mix(.28,.78,weather)*(.32+.68*mist),inner_gorge);
        }
        // Cut a narrow low patch through the inherited broad veil, using
        // the same noise samples and the opaque endpoint as a depth stop.
        float lee = smoothstep(-35.0,-29.0,world.y)*(1.0-smoothstep(-26.0,-16.0,world.y));
        ribbon = mix(ribbon,lee*smoothstep(.35,.72,mist_b)*mix(.12,.37,1.0-clear_weather),work);
        stream *= 1.0-work*.59*clear_weather;
        if (bridge_low_air > 0.0) {
            float bank_wisp = .44+.56*smoothstep(1.0,8.2,abs(world.x-9.0+2.9*sin(station*.042)));
            float broken = smoothstep(.37,.72,noise*.64+mist_b*.36);
            float loose_veil = mix(.09,.58,storm_load)*bank_wisp*(.40+.60*broken);
            stream *= mix(1.0,loose_veil,bridge_low_air);
            ribbon *= mix(1.0,mix(.46,.85,storm_load),bridge_low_air);
        }
        // Keep sheet lightning in the valley air, not painted across the
        // open channel. Feather the low endpoint transition into both banks.
        float storm_channel = 0.0;
        if (storm_channel_enabled && rain_amount > .92) {
            storm_channel = rain_reach_weight(world,rain_amount,falling_snow)
                * smoothstep(.92,1.0,rain_amount);
            stream *= 1.0-.48*storm_channel;
        }
        result = mix(result,mix(air,cloud_lit,.25),clamp(stream*.30+ribbon*.34,0.0,.49));
        result += vec3(.055,.067,.088)*lightning*clean_foreground*mist*(1.0-.72*storm_channel);
        // Sample-qualified finite world-space tubes, oriented with the sun.
        // Closest ray/axis approach is bounded by the real scene endpoint depth.
        // This is NOT an integrated volume or per-pixel sun-shadow query.
        // The outer factors are uniforms. Skip the intersection loop only at
        // exact zero contribution; partial twilight and weather still scatter.
        if (shaft_strength != 0.0 && daylight != 0.0 && cloud_amount != 1.0 && rain_amount != 1.0) {
            float shaft = 0.0;
            float cosine = dot(ray,toward_sun);
            float denominator = max(1.0-cosine*cosine,0.001);
            for (int i=0; i<12; i++) {
                if (shaft_corridors[i].w == 0.0) { continue; }
                vec3 offset = eye-shaft_corridors[i].xyz;
                float along = clamp((dot(offset,toward_sun)-cosine*dot(offset,ray))/denominator,0.0,shaft_length);
                vec3 axis_point = shaft_corridors[i].xyz+toward_sun*along;
                float travel = dot(axis_point-eye,ray);
                float separation = length(eye+ray*travel-axis_point);
                float tube = 1.0-smoothstep(shaft_radius*0.25,shaft_radius,separation);
                tube *= smoothstep(0.0,20.0,along)*(1.0-smoothstep(shaft_length-35.0,shaft_length,along));
                tube *= smoothstep(45.0,80.0,travel)*(1.0-smoothstep(range_m-10.0,range_m,travel));
                shaft = max(shaft,tube*shaft_corridors[i].w);
            }
            // Side scattering remains visible even off the sun axis.
            float shaft_phase = 0.45+0.55*pow(max(cosine,0.0),4.0);
            shaft *= (0.65+0.35*mist)*clean_foreground*shaft_phase*(1.0+sunlit_valley*1.65);
            result += sun_tint*shaft*shaft_strength*daylight*(1.0-cloud_amount)*(1.0-rain_amount);
        }
    }
    ALBEDO = result;
}
