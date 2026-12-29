shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled, depth_draw_opaque;
// Consume the runtime's actual angular palette; do not keep a second sky clock.
#include "res://sky_palette.gdshaderinc"
#include "res://river_current.gdshaderinc"
#include "res://bridge_water.gdshaderinc"
#include "res://current_packets.gdshaderinc"
#include "res://river_bend.gdshaderinc"
#include "res://reflected_reach.gdshaderinc"
#include "res://quiet_water.gdshaderinc"
#include "res://rolling_water.gdshaderinc"

uniform sampler2D shore_contact : repeat_disable, filter_linear;
uniform sampler2D shore_horizon : repeat_disable, filter_linear;
uniform sampler2D river_reaches : repeat_disable, filter_linear_mipmap;
uniform sampler2D shore_facets : repeat_disable, filter_linear_mipmap;
// Linear RGB: bed depth, mineral/facet tone, authored reach coverage.
uniform sampler2D riverbed_field : repeat_disable, filter_linear_mipmap;
// The disjoint near and far beds share one sample slot.
uniform sampler2D pool_field : repeat_disable, filter_linear_mipmap;
uniform vec4 pool_bounds;
uniform float pool_depth_scale = 0.84;
uniform bool pool_enabled = true;
// Linear RGBA: coverage, premultiplied stone value and normal X,
// then the subset of coverage traced to the far cliff.
uniform sampler2D channel_reflection : repeat_disable, filter_linear_mipmap;
uniform vec4 channel_bounds;
uniform vec3 channel_eye;
uniform bool channel_enabled = true;
uniform bool backreach_water_enabled = true;
uniform bool shelf_water_enabled = true;
uniform vec4 bed_bounds;
uniform float bed_depth_scale = 0.85;
uniform bool bed_enabled = true;
// [min world X, min -world Z, X extent, -Z extent], from shore_water.json.
uniform vec4 shore_bounds = vec4(-48.0, 44.0, 96.0, 900.0);
uniform float river_clock = 0.0;
uniform bool river_light_enabled = true;
uniform bool bridge_reflection_finish = true;
uniform bool bridge_glint_finish = true;
uniform bool packet_fill_enabled = true;
uniform bool packet_spark_enabled = true;
uniform bool bend_reflection_enabled = true;
uniform bool bend_body_enabled = true;
uniform bool reflected_reach_enabled = true;
uniform bool quiet_water_diffuse = true;
uniform bool quiet_water_solar = true;
uniform bool rolling_water_diffuse = true;
uniform bool rain_pigment_enabled = true;
uniform float daylight : hint_range(0.0, 1.0) = 1.0;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float wind_level : hint_range(0.0, 1.0) = 0.30;
uniform float solar_glint : hint_range(0.0, 1.5) = 1.0;
uniform vec3 solar_tint : source_color = vec3(1.0, 0.84, 0.66);

varying vec3 world_pos;
void vertex() { world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

vec2 reach_uv(float lane, float station) {
    return vec2((lane + 1.12) / 2.24, (station - 34.0) / 990.0);
}

float rain_rings(vec2 p, float clock) {
    vec2 cell = floor(p);
    vec2 seed = fract(sin(vec2(dot(cell,vec2(127.1,311.7)),dot(cell,vec2(269.5,183.3)))) * 43758.5453);
    vec2 drop = fract(p) - (0.24 + 0.52*seed);
    float age = fract(clock * (0.96+0.55*seed.y) + seed.x);
    float ring = 1.0-smoothstep(0.008,0.047,abs(length(drop)-age*0.24));
    return ring * smoothstep(0.02,0.17,age) * (1.0-smoothstep(0.45,0.98,age));
}

void fragment() {
    vec3 p = world_pos;
    float station = -p.z;
    float bend_weight = river_bend_weight(station);
    float bridge_water = bridge_water_weight(station);
    vec2 map_uv = (vec2(p.x, station) - shore_bounds.xy) / shore_bounds.zw;
    vec3 shore = texture(shore_contact, map_uv).rgb;
    vec3 horizon = texture(shore_horizon, map_uv).rgb;
    float lane = shore.b * 2.0 - 1.0;
    float distance_to_bank = (2.0 * shore.g - 1.0) * 4.0;
    float depth = shore.r * 0.82;

    // Finite chart; retain a little reach composition and eddy energy, not a
    // white print repeated everywhere. Keep the bed and waterline immobile.
    float roll = river_clock * (0.87 + wind_level * 0.49);
    float drift = (3.9 * sin(roll * 0.146) + 0.85 * sin(roll * 0.37)) *
                  mix(0.45, 1.0, smoothstep(1.0, 4.0, distance_to_bank));
    vec3 reach = texture(river_reaches, reach_uv(lane, station)).rgb;
    vec3 facets = texture(shore_facets, reach_uv(lane + 0.016 * sin(station * 0.053 + roll * 0.47), station + drift)).rgb;
    float footprint = max(length(dFdx(p.xz)), length(dFdy(p.xz)));
    float detail = 1.0 - smoothstep(0.70, 3.20, footprint);

    // Two irregular, tapered downstream bands. Nonparallel phases and a
    // slowly varying period prevent mechanically repeated comb teeth. These
    // are directional ripple slopes, not additional normal/noise textures.
    float shear = sin(station * 0.063 + lane * 1.2);
    float reach_flow = mix(0.46,1.0,smoothstep(0.0,3.7,distance_to_bank));
    float wave_a = station * 0.29 + 1.60 * shear + lane * 3.2 - roll * 1.24 * reach_flow;
    float wave_b = station * 0.64 - 2.21 * shear + lane * 7.3 - roll * 1.78 * reach_flow;
    float ripples = sin(wave_a) * 0.61 + sin(wave_b) * 0.39;
    vec3 normal = normalize(vec3(0.010 * sin(wave_a + lane * 3.0) * detail,
                                 1.0, (ripples * 0.012 + facets.r * 0.028 - 0.008) * detail));
    float authored_reach = smoothstep(142.0,178.0,station)*(1.0-smoothstep(384.0,414.0,station));
    authored_reach *= float(river_light_enabled);
    float packet_blend = middle_packet_weight(station)*float(river_light_enabled);
    vec4 current = vec4(0.0);
    vec2 current_footprint = fwidth(p.xz);
    bool bridge_spark = bridge_glint_finish && bridge_water > 0.0 && day_clear * daylight * solar_glint > 0.0;
    vec2 packets = vec2(0.0);
    if (packet_blend > 0.0 && (packet_fill_enabled || packet_spark_enabled)) {
        packets = middle_packets(vec2(p.x,station),current_footprint,lane,distance_to_bank,river_clock,wind_level);
    }
    if (authored_reach > 0.0 || bridge_spark) {
        current = river_current(vec2(p.x,station),current_footprint,lane,distance_to_bank,river_clock,wind_level);
    }
    if (authored_reach > 0.0) {
        normal = normalize(mix(normal,vec3(current.x,1.0,current.y),authored_reach));
    }
    vec3 eye = INV_VIEW_MATRIX[3].xyz;
    vec3 view = normalize(eye - p);
    vec3 reflected = reflect(-view, normal);
    float grazing = 1.0 - clamp(dot(view, normal), 0.0, 1.0);
    float fresnel = grazing * grazing * grazing;

    float rock_contact = 1.0 - smoothstep(0.16, 1.12, max(distance_to_bank, 0.0) + depth * 0.38);
    float shallow = 1.0 - smoothstep(0.10, 0.56, depth);
    // A quiet apron's color also falls between the waterline and refractive
    // shelf. The bank tint is deliberately below the open-water value.
    shallow = max(shallow, 0.49 * (1.0 - smoothstep(0.5, 3.30, distance_to_bank)));
    vec3 pool = mix(vec3(0.041, 0.083, 0.139), vec3(0.073, 0.319, 0.348), daylight);
    vec3 shelf = mix(vec3(0.064, 0.118, 0.148), vec3(0.259, 0.482, 0.352), daylight);
    vec3 bank = mix(vec3(0.061, 0.082, 0.108), vec3(0.125, 0.204, 0.175), daylight);
    vec3 body = mix(pool, shelf, shallow);
    body *= 0.87 + 0.24 * reach.b + 0.024 * ripples * detail;
    // Keep a quiet dark base. Readable strokes belong to reflected light,
    // not a second set of opaque stripes painted onto the body pigment.
    float core_water = smoothstep(.85,3.65,distance_to_bank);
    body *= mix(vec3(1.0),vec3(.68,.83,.90),authored_reach*core_water);
    if (bend_body_enabled && bend_weight > 0.0) {
        // Lay mineral color under the untouched shore and bed layers. The
        // broad split follows the channel lane and measured shallow depth.
        float channel_axis = .12*sin((station-214.0)*.029)-.09;
        float inner = 1.0-smoothstep(.17,.78,abs(lane-channel_axis));
        float mineral_tongue = (.29+.71*inner)*smoothstep(.16,.72,shallow);
        vec3 tint = mix(vec3(.045,.098,.144),vec3(.092,.326,.296),daylight);
        vec3 edge = mix(vec3(.062,.127,.145),vec3(.206,.448,.337),daylight);
        vec3 pigment = mix(tint,edge,mineral_tongue*.80);
        body = mix(body,pigment,bend_weight*smoothstep(.53,1.90,distance_to_bank)*(.47-.17*rain_amount));
    }
    // One read inside the authored reach. Travel through the surface along
    // the bent view ray, not a screen-offset tap that can pick up the cafe.
    vec2 field_uv = (vec2(p.x,station)-bed_bounds.xy)/bed_bounds.zw;
    bool has_bed = bed_enabled && all(greaterThan(field_uv,vec2(0.0))) && all(lessThan(field_uv,vec2(1.0)));
    float bed_open = 0.0;
    float pool_transmission = 0.0;
    vec3 pool_mineral = vec3(0.0);
    float shelf_transmission = 0.0;
    vec3 shelf_mineral = vec3(0.0);
    if (has_bed) {
        vec3 ray = refract(-view,normal,0.7519);
        vec2 bend = vec2(ray.x,-ray.z) * clamp(depth/max(-ray.y,0.43),0.0,0.74);
        vec3 bed = texture(riverbed_field,field_uv+bend/bed_bounds.zw).rgb;
        float measured = bed.r * bed_depth_scale;
        // Mineral and dark cleft edges are carried by the same depth chart.
        // Turbulence reduces, but doesn't simply switch off, the shallows.
        float wet_window = bed.b*smoothstep(0.02,0.46,distance_to_bank);
        float absorption = 1.0-smoothstep(0.09,0.68,measured*(1.0+0.45*grazing));
        bed_open = wet_window * absorption * (1.0-0.53*rain_amount) * mix(.40,1.0,daylight);
        vec3 mineral = mix(vec3(.067,.183,.180),vec3(.46,.59,.48),smoothstep(.28,.85,bed.g));
        mineral = mix(mineral,vec3(.24,.44,.43),smoothstep(.13,.52,measured)*.43);
        mineral = mix(mineral*vec3(.33,.51,.73),mineral,daylight);
        vec3 shade = mix(vec3(.70,.83,.96),vec3(1.06,.98,.83),day_clear);
        body = mix(body,mineral*shade,bed_open*.93);
        body = mix(body,pool*vec3(.94,1.03,1.13),wet_window*smoothstep(.37,.63,measured)*.21);
    } else if (pool_enabled && station > pool_bounds.y && station < pool_bounds.y + pool_bounds.w) {
        vec2 pool_uv = (vec2(p.x,station)-pool_bounds.xy)/pool_bounds.zw;
        if (pool_uv.x > 0.0 && pool_uv.x < 1.0) {
            vec2 bend = vec2(sin(wave_b)*0.064, -0.16 + .19*ripples) * (0.65+wind_level*.45);
            vec3 sample_bed = texture(pool_field,pool_uv+bend/pool_bounds.zw).rgb;
            vec2 sample_value = sample_bed.rg/max(.004,sample_bed.b);
            float pool_depth = sample_value.x*pool_depth_scale;
            float shallow_pool = 1.0-smoothstep(.07,.53,pool_depth);
            float inset = smoothstep(.09,.72,distance_to_bank);
            pool_transmission = sample_bed.b*shallow_pool*inset*(.64-.32*rain_amount);
            vec3 pool_shelves = mix(vec3(.094,.225,.228),vec3(.28,.47,.39),smoothstep(.23,.75,sample_value.y));
            pool_mineral = mix(pool_shelves*vec3(.31,.47,.69),pool_shelves,daylight);
            pool_mineral *= mix(.72,1.11,horizon.b)*(.97+.035*ripples);
            if (shelf_water_enabled) {
                // Attenuate the deep bed continuously; keep light mineral on
                // the shaped upper surfaces. Fade before the finite chart rim.
                vec2 margin = min(pool_uv, vec2(1.0)-pool_uv)*pool_bounds.zw;
                float rim = smoothstep(.18,1.75,min(margin.x,margin.y));
                pool_transmission *= 1.0-rim;
                float transmission = exp(-4.3*pool_depth*(1.0+.36*grazing));
                shelf_transmission = sample_bed.b*rim*inset*transmission*mix(.76,.93,daylight)*(1.0-.24*rain_amount);
                vec3 limestone = mix(vec3(.103,.252,.254),vec3(.344,.543,.438),smoothstep(.25,.78,sample_value.y));
                shelf_mineral = mix(limestone*vec3(.31,.47,.69),limestone,daylight)*mix(.83,1.03,horizon.b);
            }
        }
    }

    // Broad sky fill and restrained rock reflection tint are angular palette
    // approximations, independent of solar sparkle. No reflection buffer.
    vec3 sky = sky_air_color(reflected);
    vec3 wall = mix(vec3(0.083, 0.134, 0.196), vec3(0.135, 0.272, 0.242), daylight);
    float open_water = smoothstep(0.30, 3.80, distance_to_bank);
    float exposure = clamp(reach.b * 0.60 + horizon.b * 0.33, 0.0, 0.73) * open_water;
    vec3 reflected_world = mix(wall, sky, exposure);
    vec3 color = mix(body, reflected_world, open_water * (0.16 + 0.62 * fresnel) * (1.0-bed_open*.65));
    // Preserve the shallow-bed reach. This chart is baked for the seated eye
    // and follows the real geometry on the river, not the screen rectangle.
    float eye_range = length(eye-channel_eye);
    if (channel_enabled && eye_range < 0.40 && station > channel_bounds.y && station < channel_bounds.y+channel_bounds.w) {
        vec2 coord = vec2(p.x,station);
        // Short reflection smears come from the analytic waves; no detached
        // moving overlay and no animation of the baked silhouette itself.
        vec2 smear = vec2(sin(wave_b+lane)*.12, ripples*.75) * (0.36+wind_level*.36);
        smear = mix(smear,vec2(current.x*11.0,current.y*29.0),authored_reach);
        vec4 field = texture(channel_reflection,(coord+smear-channel_bounds.xy)/channel_bounds.zw);
        float coverage = field.r;
        float mineral = field.g/max(coverage,.004);
        float facing_east = field.b/max(coverage,.004)*2.0-1.0;
        float bend = smoothstep(185.0,274.0,station)*(1.0-smoothstep(730.0,900.0,station));
        bend *= 1.0-smoothstep(.035,.40,eye_range);
        float weather = mix(.56,1.0,day_clear)*(1.0-rain_amount*.50);
        float value = .71+mineral*.34+facing_east*toward_sun.x*.20;
        vec3 shade = mix(vec3(.021,.040,.085),vec3(.055,.173,.192),daylight)*value;
        vec3 clear_pool = mix(body, mix(sky,vec3(.26,.51,.56),daylight*.54),(.34+.25*fresnel)*open_water);
        if (bridge_reflection_finish && bridge_water > 0.0) {
            // Keep the baked pier silhouettes. Only the unoccluded sky
            // between them gets the quieter, reach-shaped reflection.
            float opening_axis = .08*sin((station-420.0)*.032)+.11;
            float opening = 1.0-smoothstep(.15,.79,abs(lane-opening_axis));
            float longitudinal_value = .73+.27*smoothstep(414.0,477.0,station);
            vec3 deep = mix(vec3(.034,.065,.110),vec3(.086,.233,.273),daylight);
            vec3 water_color = mix(body,deep,open_water*.57);
            vec3 sky_patch = mix(wall,sky,.28+.24*opening*longitudinal_value);
            float sky_weight = (.15+.27*fresnel)*(.53+.47*opening)*open_water;
            vec3 quiet_pool = mix(water_color,sky_patch,sky_weight);
            clear_pool = mix(clear_pool,quiet_pool,bridge_water*open_water*(1.0-.85*bed_open));
        }
        vec3 channel = mix(clear_pool, shade, smoothstep(.064,.82,coverage)*.91);
        if (bend_reflection_enabled && bend_weight > 0.0) {
            // Coverage and signed facing remain geometry-derived. Treat
            // the reflected tone as lying over water, not replacing it.
            float presence = smoothstep(.035,.99,coverage)*.88;
            // Keep denser reflected rock near the bank. Across the middle,
            // preserve more water pigment, especially in partial coverage.
            float bank_hold = 1.0-smoothstep(1.15,5.3,distance_to_bank);
            float film = mix(.29,.56,bank_hold)*mix(.83,1.0,daylight)*(.83+.17*fresnel);
            vec3 cliff_echo = mix(body,shade,film*(.80+.20*presence));
            vec3 suspended = mix(clear_pool,cliff_echo,presence);
            channel = mix(channel,suspended,bend_weight*smoothstep(.50,2.65,distance_to_bank)*(1.0-.78*bed_open));
        }
        if (reflected_reach_enabled && field.a > 0.0) {
            float rear_fraction = clamp(field.a/max(coverage,.004),0.0,1.0);
            float film = reflected_reach_weight(station)*rear_fraction;
            film *= smoothstep(1.55,3.65,distance_to_bank)*(1.0-.92*bed_open);
            film *= .70+.10*daylight;
            channel = mix(channel,clear_pool,film);
        }
        color = mix(color,channel,bend*weather*(0.58+0.34*fresnel)*(1.0-.88*bed_open));
    }
    color = mix(color, bank, rock_contact * .74);
    // The water beyond the bridge reflects the cooler rear cliffs; the
    // baked terminal shape tucks the ripples under the actual rock line.
    float terminal = smoothstep(425.0,491.0,station)*(1.0-smoothstep(553.0,620.0,station));
    float terminal_core = 0.0;
    if (backreach_water_enabled && terminal > 0.0) {
        vec3 shaded = color*vec3(.69,.88,.99);
        vec3 opening = mix(sky, vec3(.16,.37,.41),.66);
        float quiet = smoothstep(.15,.88,reach.b)*open_water*(1.0-.54*rain_amount);
        shaded = mix(shaded,opening,quiet*mix(.18,.37,daylight));
        color = mix(color,shaded,terminal*(1.0-bed_open));
        if (shelf_water_enabled) {
            // A deeper body between the rock shelves, not a dark line across
            // the river. Leave the thin contact edge and the pier reach alone.
            float thalweg = mix(-.28,.06,smoothstep(435.0,524.0,station));
            float channel_center = 1.0-smoothstep(.12,.63,abs(lane-thalweg));
            terminal_core = terminal*open_water*(.20+.80*channel_center);
            float deep_core = terminal_core*(1.0-.74*shallow);
            color = mix(color,color*vec3(.70,.85,.98),deep_core*(.68+.20*rain_amount));
        }
    }
    if (pool_transmission > 0.0) {
        color = mix(color,pool_mineral,pool_transmission);
    }

    // Foam is intermittent and local to the authored eddies (not an outline).
    vec3 base_water = color;
    float wake = smoothstep(0.26, 0.73, facets.b + 0.14*ripples);
    float wash = smoothstep(0.25, 0.70, distance_to_bank) * (1.0 - smoothstep(1.1, 3.05, distance_to_bank));
    float foam = wake * wash * max(shallow, 0.44) * detail * (0.15 + daylight * 0.36);
    vec3 foam_tint = mix(vec3(0.19, 0.30, 0.36), vec3(0.56, 0.68, 0.62), daylight);
    color = mix(color, foam_tint, foam);
    float quiet = quiet_water_weight(station)*smoothstep(1.24,3.61,distance_to_bank)*(1.0-.88*bed_open);
    vec2 ribbons = vec2(0.0);
    if (quiet > 0.0 && (quiet_water_diffuse || quiet_water_solar)) {
        ribbons = quiet_water_crests(vec2(p.x,station),current_footprint,lane,river_clock,wind_level);
    }
    float quiet_fill = quiet*float(quiet_water_diffuse);
    float visible_facet = smoothstep(0.12, 0.82, facets.r) * detail * open_water;
    color = mix(color, mix(wall, sky, 0.43), visible_facet * mix(0.08, 0.23, daylight)*(1.0-.88*quiet_fill));
    float facets_mask = smoothstep(0.47,0.78,ripples*0.38+facets.g*.72) * detail * open_water;
    color = mix(color,sky,facets_mask*(0.16+0.13*wind_level)*(1.0-rain_amount*.64)*(1.0-authored_reach*.91)*(1.0-.82*quiet_fill));
    if (authored_reach > 0.0) {
        float still_water = authored_reach*open_water*(1.0-.52*bed_open);
        float crest = mix(current.z,current.z*.24+packets.x*.87,packet_blend*float(packet_fill_enabled));
        float current_crest = mix(crest, ribbons.x*1.14+crest*.25, quiet_fill)*still_water*(1.0-rain_amount*.55);
        float backlight = smoothstep(-.25,.54,dot(reflected,toward_sun));
        vec3 trough = mix(color,wall*vec3(.62,.71,.76),.35);
        color = mix(color,trough,still_water*(.28+.26*max(0.0,-current.w)*(1.0-.88*quiet_fill)));
        vec3 edge_sky = mix(wall,sky, .47+.20*backlight);
        color = mix(color,edge_sky,current_crest*mix(.12,.43,daylight));
    }
    if (rolling_water_diffuse) {
        float rolling = rolling_water_weight(station,distance_to_bank)*(1.0-.93*bed_open);
        if (rolling > 0.0) {
            vec3 shape = rolling_water_shapes(vec2(p.x,station),current_footprint,lane,river_clock,wind_level);
            float diffuse = clamp(daylight-day_clear,0.0,1.0);
            float energy = mix(.42,1.0,diffuse)*mix(.74,1.18,wind_level)*(1.0-.54*rain_amount);
            vec3 exposed = mix(wall,sky,.57+.16*diffuse);
            vec3 deep = base_water*vec3(.73,.82,.93);
            float lee_weight = .13+.29*shape.z+mix(.47,.69,diffuse)*shape.y*energy;
            vec3 surface = mix(base_water,deep,lee_weight);
            surface = mix(surface,exposed,shape.x*energy*mix(.24,.69,daylight));
            // Keep the existing contact and foam intact while replacing the
            // overlapping open-water diffuse motifs, not stacking more on top.
            color = mix(color,mix(surface,foam_tint,foam),rolling);
        }
    }
    vec3 rain_fill = mix(wall,sky,.38);
    float rain_mix = rain_amount * (0.54-.14*terminal_core);
    if (rain_pigment_enabled && rain_amount > 0.0) {
        // Retain depth color under rain rather than covering the whole reach
        // in sky fill. Ease off before the bridge and inside the contact strip.
        float reach_mask = smoothstep(105.0,146.0,station)*(1.0-smoothstep(302.0,352.0,station));
        float interior = smoothstep(.85,3.3,distance_to_bank)*(1.0-.86*bed_open);
        float deep_run = smoothstep(.17,.67,depth);
        float wet_reach = reach_mask*interior;
        vec3 deep_rain = mix(vec3(.030,.069,.115),vec3(.059,.218,.275),daylight);
        vec3 shelf_rain = mix(vec3(.054,.108,.134),vec3(.174,.371,.350),daylight);
        rain_fill = mix(rain_fill,mix(shelf_rain,deep_rain,deep_run),.69*wet_reach);
        rain_mix *= 1.0-wet_reach*mix(.13,.47,deep_run);
    }
    color = mix(color, rain_fill, rain_mix);
    if (shelf_transmission > 0.0) {
        color = mix(color,shelf_mineral,shelf_transmission*.81);
    }
    if (rain_amount > 0.0 && footprint < 1.8) {
        float drops = rain_rings(p.xz * 1.6, river_clock);
        color = mix(color,sky,drops*rain_amount*0.25*(1.0-smoothstep(.52,1.8,footprint)));
    }

    // Actual solar azimuth sets the center line. The artist can widen the
    // lobe (rough water = many reflection angles), but can't pin it to a
    // screen position. Approximate visibility interpolates two baked horizons.
    vec3 sun = normalize(toward_sun);
    float azimuth = atan(sun.x, -sun.z);
    float azimuth_mix = clamp(azimuth / 0.13962634, 0.0, 1.0);
    float sun_altitude = asin(clamp(sun.y, -1.0, 1.0));
    float pitch_horizon = mix(horizon.r, horizon.g, azimuth_mix) * 0.6981317;
    float direct_visibility = smoothstep(-0.015, 0.047, sun_altitude - pitch_horizon);
    float low_sun = smoothstep(0.012, 0.115, sun.y) * (1.0 - smoothstep(0.28, 0.63, sun.y));
    vec3 flat_ray = vec3(-view.x, view.y, -view.z);
    vec2 sun_axis = normalize(sun.xz + vec2(0.00001, 0.0));
    vec2 sun_side = vec2(-sun_axis.y, sun_axis.x);
    float lateral = abs(dot(flat_ray.xz, sun_side));
    float longitudinal = abs(flat_ray.y - sun.y);
    float along = smoothstep(0.0, 0.78, dot(flat_ray.xz, sun_axis));
    float envelope = (1.0 - smoothstep(0.025, 0.101, lateral)) *
                     (1.0 - smoothstep(0.036, 0.218, longitudinal)) * along;
    float broken = max(facets.r, facets.g * 0.56) * (0.92 + ripples * 0.16);
    float spark = smoothstep(0.09, 0.77, broken) * mix(0.70, 1.0, detail);
    float glint = envelope * low_sun * day_clear * daylight * direct_visibility *
                  (1.0 - rain_amount * 0.92) * open_water * solar_glint;
    float core = glint * (0.15 + 1.11 * spark);
    float crest_lobe = smoothstep(.08,.74,current.z) * (.49 + .86*max(0.0,current.w));
    float beam = smoothstep(.966,.9997,dot(normalize(reflected),sun));
    float approach = 1.0-smoothstep(.028,.083,lateral);
    core = mix(core,glint*(.12 + 1.69*crest_lobe)*(.52+beam*.72)*mix(.64,1.0,approach),authored_reach);
    if (packet_spark_enabled && packet_blend > 0.0) {
        float light_marks = smoothstep(.043,.49,packets.y);
        float gold = glint*(.078+1.54*light_marks+.21*crest_lobe)*(.62+.57*beam)*mix(.62,1.0,approach);
        core = mix(core,gold,packet_blend);
    }
    if (bridge_spark) {
        // Use the existing world-space, derivative-filtered crest families
        // on this reach, not the long bright streaks of the fallback lobe.
        float shards = smoothstep(.12,.65,current.z) * (.55+.45*facets.r);
        float angular = 1.0-smoothstep(.027,.078,lateral);
        float compact_core = glint*(.040 + 1.35*shards)*(.56+.44*angular);
        core = mix(core,compact_core,bridge_water);
    }
    if (quiet_water_solar && quiet > 0.0 && glint > 0.0) {
        float crest_tip = pow(smoothstep(.13,.79,ribbons.y),2.0);
        float threads = glint*(.070+2.48*crest_tip)*(.62+.57*beam)*mix(.66,1.0,approach);
        core = mix(core,threads,quiet);
    }
    vec3 sunlight = mix(mix(horizon_sun_tint, solar_tint, 0.44), vec3(1.0, 0.90, 0.69), 0.36);
    color = mix(color, sunlight, clamp(core, 0.0, 0.96));

    ALBEDO = color;
}
