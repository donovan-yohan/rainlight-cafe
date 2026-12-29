shader_type spatial;
render_mode ambient_light_disabled, fog_disabled, cull_back, specular_disabled;
#include "res://weather_surface.gdshaderinc"
#include "res://night_terraces.gdshaderinc"
#include "res://limestone_beds.gdshaderinc"
uniform float terrace_night_fill = 0.0;

// Bind the albedo texture of EV2_Rock__RightBankFracturedStone before or after
// cel conversion. The importer already transports the authored metric UVs.
uniform sampler2D rock_atlas : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 shade_tint : source_color = vec3(0.80, 0.87, 0.91);
uniform float daylight : hint_range(0.0,1.0) = 1.0;
uniform float wetness : hint_range(0.0,1.0) = 0.0;
uniform bool ridge_role = false;
uniform float ridge_gain = 1.0;
uniform float ridge_soil = 0.76;
uniform bool wooded_gully = false;
uniform bool bridge_pool_rock = false;
uniform bool cutbank_rock = false;
uniform bool high_face_rock = false;
uniform bool terrace_seam_rock = false;
uniform bool terrace_spur_rock = false;
uniform float limestone_bed_strength : hint_range(0.0,1.0) = 0.0;
// Negative in production; paired black/white native diagnostic only.
uniform float limestone_bed_witness = -1.0;
uniform float rain_stone : hint_range(0.0,1.0) = 0.0;
uniform float rain_stone_witness = -1.0;
varying vec3 world_at;

void vertex() {
    world_at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
    vec3 n = normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
    float slope = max(0.0,n.y);
    vec3 p = world_at;
    vec3 pigment = texture(rock_atlas,UV).rgb;
    float veer = sin(-p.z*.083 + p.y*.022 + sin(p.x*.135)*.75);
    float grain = sin(p.y*.087 + p.z*.045)*.55 + sin(p.x*.135-p.y*.044)*.45;
    float mineral = smoothstep(-.3,.8,veer*.62+grain*.52);
    float rise = smoothstep(-25.0,-12.0,p.y);
    // Soil only on actual upward catchments/talus. Keep the faces mineral.
    float soil = smoothstep(.34,.72,slope) * smoothstep(-.35,.68,grain+veer*.31) * rise;
    // Wide pigment facets carry the form. Meter-scaled small marks do not
    // get to become long luminous strokes through the whole photograph.
    float pixel_m = max(length(dFdx(p)),length(dFdy(p)));
    float small_marks = 1.0 - smoothstep(0.50,1.85,pixel_m);
    vec3 limestone = mix(vec3(.36,.38,.38),vec3(.63,.55,.43),mineral);
    vec3 stone = mix(limestone,pigment*vec3(1.08,1.04,.94),0.20 + 0.40*small_marks);
    vec3 grass = mix(vec3(.20,.27,.15),vec3(.42,.47,.25),mineral);
    float low_tone = mix(.83,1.0,smoothstep(-28.0,-12.0,p.y));
    vec3 base = mix(stone,grass,soil*.74)*low_tone*(1.0-wetness*.12);
    if (ridge_role) {
        // This long face uses the metric pigment and form bands rather than
        // an entire normalized-height strip. Lower faces stay cooler.
        float shoulder = smoothstep(9.0,68.0,p.y);
        vec3 dry = pigment * mix(vec3(.81,.87,.87),vec3(.99,.99,.92),shoulder) * ridge_gain;
        base = mix(dry,grass,soil*ridge_soil)*(1.0-wetness*.14);
    }
    if (wooded_gully) {
        // Follow the same branching draw as the authored crown bearings.
        // Across mesh-role joins, use a continuous world-space blend.
        float station = -p.z;
        float axis = 16.0 + 0.07*(station-620.0) + 2.8*sin((station-585.0)*0.051);
        float basin = (1.0-smoothstep(3.9,10.1,abs(p.x-axis)+1.3*sin(station*.19))) * smoothstep(.31,.75,slope);
        vec3 mineral_shoulder = mix(pigment, vec3(.43,.47,.44), .40) * vec3(.79,.83,.82);
        vec3 sheltered_soil = mix(vec3(.105,.185,.115),grass*.66,smoothstep(-.63,.66,grain));
        base = mix(mineral_shoulder,sheltered_soil,basin*.90)*(1.0-wetness*.18);
    }
    float snow_seating = smoothstep(-32.0,-26.0,p.y);
    if (bridge_pool_rock) {
        float wet_toe = 1.0-smoothstep(-35.16,-33.84,p.y + grain*.31);
        base *= mix(vec3(.95,1.00,1.01),vec3(.53,.70,.70),wet_toe);
        snow_seating = smoothstep(-34.40,-32.66,p.y);
    }
    if (cutbank_rock) {
        float toe = 1.0-smoothstep(-35.03,-32.97,p.y + grain*.42);
        float bedding = sin(p.y*.49 + p.z*.088 + .58*sin(p.z*.17));
        float caught = smoothstep(.46,.81,slope)*smoothstep(.23,.77,grain+veer*.38);
        vec3 cut = mix(limestone,pigment, .39 + .29*small_marks);
        cut *= .90 + .095*smoothstep(-.20,.48,bedding);
        base = mix(cut,grass*.76,caught*.55)*(1.0-wetness*.19);
        base *= mix(vec3(1.0),vec3(.56,.76,.72),toe);
        float retention = .64 + .36*smoothstep(-.56,.60,grain+.44*bedding);
        snow_seating = smoothstep(-34.55,-31.7,p.y)*retention;
    }
    if (high_face_rock) {
        float station = -p.z;
        float seam = station-(248.1+(p.y-46.0)*.052);
        float cleft = 1.0-smoothstep(.61,2.28,abs(seam));
        float seam_depth = smoothstep(33.0,43.0,p.y)*(1.0-smoothstep(60.0,65.0,p.y));
        float pigment_bands = sin(p.y*.29 - station*.17 + .72*sin(station*.27));
        vec3 calcite = mix(vec3(.36,.39,.36),vec3(.63,.56,.45),smoothstep(-.66,.82,pigment_bands*.42+grain*.63));
        vec3 exposed = mix(calcite,pigment*vec3(.91,.98,.90), .29+.39*small_marks);
        float soil_pocket = max(exp(-pow((station-240.3)*.22,2.0)),exp(-pow((station-255.4)*.24,2.0)));
        float catchment = smoothstep(.47,.8,slope)*soil_pocket;
        base = mix(exposed,grass*.73,catchment*.69);
        base *= (1.0-wetness*.17) * mix(1.0,.76,cleft*seam_depth);
        float drift = .58*sin(station*.81+p.y*.67)+.30*sin(station*.22-p.y*.37);
        snow_seating = mix(.38,1.0,smoothstep(-.24,.54,drift+grain*.28));
    }
    if (terrace_seam_rock) {
        float station = -p.z;
        float bedding = sin(p.y*.38-station*.22+.64*sin(station*.36));
        float warm = smoothstep(-.73,.81,.49*bedding+.59*grain+.13*veer);
        vec3 calcite = mix(vec3(.37,.39,.36),vec3(.64,.55,.43),warm);
        vec3 weathered = mix(calcite,pigment*vec3(1.04,1.01,.91),.28+.27*small_marks);
        float crevice = 1.0-smoothstep(.42,1.49,abs(station-(248.3+(p.y-23.0)*.041)));
        float moss = smoothstep(.55,.81,slope)*smoothstep(.13,.68,grain-.21*bedding);
        base = mix(weathered,grass*.75,moss*.63)*mix(1.0,.83,crevice)*(1.0-wetness*.19);
        snow_seating = mix(.38,.93,smoothstep(-.57,.72,sin(station*.63+p.y*.86)+.21*grain));
    }
    if (terrace_spur_rock) {
        // Follow the modeled ledges: bare cool faces, pale weathered beds,
        // and soil only on upward faces with a plausible catchment.
        float bed = smoothstep(-0.5,0.76,sin(p.y*.23 + p.z*.036 + .46*sin(p.z*.139))+.35*grain);
        float catchment = smoothstep(.48,.90,slope)*smoothstep(.12,.72,grain*.72+veer*.41);
        vec3 mineral_base = mix(vec3(.34,.37,.38),vec3(.53,.49,.41),bed);
        vec3 painted = pigment*mix(vec3(.94,1.01,1.04),vec3(1.05,1.01,.92),bed);
        base = mix(mineral_base,painted,.30+.23*small_marks);
        base = mix(base,grass*.66,catchment*.77)*(1.0-.19*wetness);
        snow_seating = mix(.43,.98,smoothstep(-.5,.8,grain+.62*veer));
    }
    float deposition = 0.0;
    if (limestone_bed_strength > 0.0) {
        deposition = limestone_reach(p)*limestone_bed_strength;
        if (deposition > 0.0) {
            vec4 beds = limestone_beds(p,slope,pigment,pixel_m,wetness);
            base = mix(base,beds.rgb,deposition);
            snow_seating = mix(snow_seating,beds.a,deposition);
        }
    }
    float runoff = 0.0;
    if (rain_stone > 0.0) {
        // Reuse the broad mineral structure. Spare upward shelves, the wet lip,
        // and the distant wall; no gloss or new noise layers on storm stone.
        float station = -p.z;
        float wall = smoothstep(119.0,143.0,station) * (1.0-smoothstep(211.0,244.0,station));
        wall *= smoothstep(10.0,18.0,p.x) * (1.0-smoothstep(40.0,57.0,p.x));
        wall *= smoothstep(-33.0,-24.0,p.y) * (1.0-smoothstep(9.0,21.0,p.y));
        float mineral_face = 1.0-smoothstep(.20,.66,slope);
        runoff = wall * mineral_face * rain_stone;
        vec3 soak = mix(vec3(.61,.48,.40),vec3(.93,.83,.69),mineral);
        base *= mix(vec3(1.0),soak,runoff);
    }
    base = snow_on_surface(base,p,slope,snow_seating);
    float ambient = mix(.12,.43,daylight);
    // A cool vertical bounce and a stronger open-sky shoulder: no gloss.
    float open_sky = mix(.78,1.13,smoothstep(.03,.82,slope));
    ALBEDO = base;
    ROUGHNESS = 1.0;
    EMISSION = base*shade_tint*ambient*open_sky;
    if (terrace_night_fill > 0.0) {
        EMISSION += base * terrace_night_fill * terrace_night_reach(p) * terrace_night_rock(n);
    }
    if (limestone_bed_witness >= 0.0 && deposition > 0.0) {
        ALBEDO = vec3(0.0);
        EMISSION = vec3(limestone_bed_witness);
    }
    if (rain_stone_witness >= 0.0 && runoff > 0.0) {
        ALBEDO = vec3(0.0);
        EMISSION = vec3(rain_stone_witness);
    }
}

void light() {
    float lit = dot(NORMAL,LIGHT);
    float band = .13*smoothstep(-.19,.12,lit) + .47*smoothstep(.11,.55,lit) + .12*smoothstep(.58,.86,lit);
    // Don't remap the actual hard directional visibility.
    DIFFUSE_LIGHT += band * LIGHT_COLOR * ATTENUATION / 3.14159265;
}
