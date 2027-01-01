#version 430 compatibility

// LOST TAPE - composite: Volumetrik NACH den Transluzenten. Lichtstreifen,
// treibende Nebelschwaden und der Schein um Lampen werden hier nur berechnet
// (mit 4x4-Dithering), composite1 glaettet sie und legt sie auf die Szene.
// Sie liegen damit ueber Wasser und Glas genauso wie ueber Land und Himmel.
// Die Nebel-Abdunklung der Schattensaeulen (VL_DARKEN) bleibt im
// deferred-Pass, weil sie in die Nebelfarbe des Hintergrunds eingeht.

#define FOG_DENSITY 1.00 // [0.00 0.25 0.50 0.75 1.00 1.25 1.50 2.00 2.50 3.00]
#define FOG_LIMIT 128.0 // [64.0 96.0 128.0 160.0 192.0 256.0 512.0]
#define FOG_BREATHING // langsames An- und Abschwellen des Nebels

#define LIGHT_SHAFTS // volumetrische Licht-/Schattenstreifen im Nebel
#define VL_STRENGTH 0.60 // [0.00 0.20 0.40 0.60 0.80 1.00 1.30 1.60]
#define VL_SAMPLES 12 // [8 12 16 24 32]
#define VL_GODRAYS // Strahlen von Sonne und Mond durch Laub, Fenster, Tuerme

#define VOL_FOG // treibende Nebelschwaden, von Sonne und Mond beleuchtet
#define VOL_FOG_DENSITY 1.00 // [0.25 0.50 0.75 1.00 1.50 2.00 3.00]
#define VOL_LAMPS // sichtbares Licht in der Luft um Lampen, mit Schatten
#define VOL_LAMPS_STRENGTH 1.00 // [0.50 0.75 1.00 1.50 2.00 3.00]

#define SUN_MOON_SIZE 0.50 // [0.25 0.35 0.50 0.65 0.80 1.00]

#include "/lib/rt_config.glsl"
#include "/lib/end_config.glsl"

const float shadowDistance = 64.0; // [64.0 96.0 120.0 160.0 200.0 256.0]

uniform sampler2D depthtex0;
uniform sampler2D shadowtex1;
uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform vec3 shadowLightPosition;
uniform vec3 cameraPosition;
uniform vec3 fogColor;
uniform float viewWidth;
uniform float viewHeight;
uniform float far;
uniform float rainStrength;
uniform float frameTimeCounter;
uniform float blindness;
uniform float sunAngle;
uniform int isEyeInWater;
uniform int biome_category;
uniform ivec2 eyeBrightnessSmooth;

varying vec2 texcoord;

#if defined RT_ACTIVE && defined VOL_LAMPS
#include "/lib/rt_common.glsl"
#include "/lib/rt_trace.glsl"
#endif

float bayer2(vec2 a) { a = floor(a); return fract(a.x * 0.5 + a.y * a.y * 0.75); }
float bayer4(vec2 a) { return bayer2(0.5 * a) * 0.25 + bayer2(a); }

vec3 viewPosAt(vec2 uv) {
    vec4 v = gbufferProjectionInverse * vec4(uv * 2.0 - 1.0, texture2D(depthtex0, uv).x * 2.0 - 1.0, 1.0);
    return v.xyz / v.w;
}

vec3 toShadowClip(vec3 playerPos) {
    return (shadowProjection * (shadowModelView * vec4(playerPos, 1.0))).xyz;
}

// Schattenkarte abtasten (mit derselben Verzerrung wie shadow.vsh)
float sampleShadow(vec3 sclip) {
    float f = length(sclip.xy) * 0.9 + 0.1;
    vec3 p = vec3(sclip.xy / f, sclip.z) * 0.5 + 0.5;
    if (p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0 || p.z > 1.0) return 1.0;
    float bias = (0.0012 * f * f + 0.0005) * 1.5;
    // shadowtex1 = Schattenkarte ohne Glas/Wasser -> Transluzentes wirft keinen Vollschatten
    return step(p.z - bias, texture2D(shadowtex1, p.xy).x);
}

#ifdef VOL_FOG
float hash3(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(mix(hash3(i), hash3(i + vec3(1.0, 0.0, 0.0)), f.x),
                   mix(hash3(i + vec3(0.0, 1.0, 0.0)), hash3(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
               mix(mix(hash3(i + vec3(0.0, 0.0, 1.0)), hash3(i + vec3(1.0, 0.0, 1.0)), f.x),
                   mix(hash3(i + vec3(0.0, 1.0, 1.0)), hash3(i + vec3(1.0)), f.x), f.y), f.z);
}

// Dichte der Schwaden an einer Weltposition: am Boden um Meereshoehe dicht,
// nach oben duenn, in der Tiefe (Hoehlen) keine
float wisps(vec3 world) {
    float height = exp(-max(world.y - 66.0, 0.0) / 10.0) * smoothstep(40.0, 58.0, world.y);
    if (height < 0.01) return 0.0;
    vec3 drift = vec3(frameTimeCounter * 0.35, 0.0, frameTimeCounter * 0.18);
    float n = noise3((world + drift) * vec3(0.07, 0.16, 0.07)) * 0.7
            + noise3((world + drift * 1.7) * vec3(0.21, 0.34, 0.21)) * 0.3;
    return height * smoothstep(0.38, 0.75, n);
}
#endif

#if defined RT_ACTIVE && defined VOL_LAMPS
#define LAMP_VOL_COUNT 2
#define LAMP_VOL_STEPS 3
#define LAMP_VOL_FULL 3.0 // so viel Schein zusammen, dann wird er gedeckelt

// Licht in der Luft: je Lampe das Stueck des Sehstrahls in ihrer Kugel
// abtasten. ALLE Lampen zaehlen - nur die staerksten zu nehmen zeichnete
// Kreise, wo die Auswahl wechselt. Strahlen zur Lampe bekommen nur die
// staerksten, der Rest gilt als so sichtbar wie sie im Mittel
vec3 lampVolume(vec3 ro, vec3 rd, float len, float dither) {
    // ein Platz mehr: der erste, der keinen Strahl mehr bekommt
    float score[LAMP_VOL_COUNT + 1];
    vec4 spot[LAMP_VOL_COUNT + 1]; // xyz = Lampe, w = Radius
    vec3 part[LAMP_VOL_COUNT + 1]; // Schein ohne Schatten
    vec2 span[LAMP_VOL_COUNT + 1];
    for (int k = 0; k <= LAMP_VOL_COUNT; k++) {
        score[k] = 0.0; spot[k] = vec4(0.0); part[k] = vec3(0.0); span[k] = vec2(0.0);
    }
    vec3 all_ = vec3(0.0);

    int count = int(min(cells[NEAR_CELL].count, uint(CELL_CAP)));
    for (int i = 0; i < count; i++) {
        uint pk = cells[NEAR_CELL].light[i];
        int type = lightKind(pk);
        vec3 lp = lightPos(pk);
        if (type == 1 || type == 2 || type == 3 || type == 13) lp.y += 0.15;
        vec4 info = lightInfo(type);
        if (type == LAMP_TYPE) {
            uint lamp = texelFetch(lampSampler, ivec3(floor(lp)), 0).r;
            info = vec4(float((lamp >> 16) & 255u), float((lamp >> 8) & 255u),
                        float(lamp & 255u), 0.0) / 255.0;
            info.a = 13.0;
        }
        float radius = info.a * 0.45;
        vec3 to = lp - ro;
        float along = dot(to, rd);
        float off2 = dot(to, to) - along * along;
        if (off2 >= radius * radius) continue;
        float half_ = sqrt(radius * radius - off2);
        float s0 = max(along - half_, 0.0);
        float s1 = min(along + half_, len);
        if (s1 <= s0) continue;

        float lit = 0.0;
        for (int j = 0; j < LAMP_VOL_STEPS; j++) {
            vec3 q = ro + rd * mix(s0, s1, (float(j) + dither) / float(LAMP_VOL_STEPS));
            float fall = max(1.0 - distance(q, lp) / radius, 0.0);
            lit += fall * fall;
        }
        vec3 glow = info.rgb * (lit / float(LAMP_VOL_STEPS) * (s1 - s0));
#ifdef RT_FLICKER
        if (flame(type)) glow *= 1.0 + 0.11 * flicker(lp);
#endif
        all_ += glow;

        float w = dot(glow, vec3(0.333));
        for (int k = 0; k <= LAMP_VOL_COUNT; k++) {
            if (w > score[k]) {
                for (int m = LAMP_VOL_COUNT; m > k; m--) {
                    score[m] = score[m - 1]; spot[m] = spot[m - 1];
                    part[m] = part[m - 1]; span[m] = span[m - 1];
                }
                score[k] = w; spot[k] = vec4(lp, radius); part[k] = glow; span[k] = vec2(s0, s1);
                break;
            }
        }
    }

    // wie viel vom Schein der staerksten Lampen wirklich ankommt
    vec3 seen[LAMP_VOL_COUNT];
    float over[LAMP_VOL_COUNT]; // wie weit vor der ersten ohne Strahl
    vec3 seenSum = vec3(0.0);
    float overSum = 0.0;
    for (int k = 0; k < LAMP_VOL_COUNT; k++) {
        seen[k] = vec3(1.0);
        over[k] = 0.0;
        if (score[k] <= 0.0) continue;
        vec3 reach = vec3(0.0);
        float full = 0.0;
        for (int i = 0; i < LAMP_VOL_STEPS; i++) {
            vec3 q = ro + rd * mix(span[k].x, span[k].y, (float(i) + dither) / float(LAMP_VOL_STEPS));
            float fall = max(1.0 - distance(q, spot[k].xyz) / spot[k].w, 0.0);
            if (fall <= 0.03) continue;
            bool inside = all(greaterThanEqual(q, vec3(1.0))) && all(lessThan(q, vec3(VOXEL_DIM) - 1.0));
            reach += fall * fall * (inside ? rtTrace(q, spot[k].xyz) : vec3(1.0));
            full += fall * fall;
        }
        if (full > 0.0) seen[k] = reach / full;
        over[k] = score[k] - score[LAMP_VOL_COUNT] + 0.001 * score[k];
        seenSum += over[k] * seen[k];
        overSum += over[k];
    }
    if (overSum <= 0.0) return vec3(0.0);

    // weicher Uebergang: eine Lampe, die gerade erst in die Auswahl kommt,
    // zaehlt noch wie der Rest
    vec3 mean = seenSum / overSum;
    vec3 sum = all_ * mean;
    for (int k = 0; k < LAMP_VOL_COUNT; k++) {
        if (score[k] <= 0.0) continue;
        sum += part[k] * (seen[k] - mean) * clamp(over[k] / (0.25 * score[k]), 0.0, 1.0);
    }
    sum = max(sum, vec3(0.0));
    // sehr viele Lampen sollen die Luft nicht zuziehen
    float total = dot(sum, vec3(0.333)) / LAMP_VOL_FULL;
    return sum / sqrt(1.0 + total * total);
}
#endif

void main() {
    vec3 viewPos = viewPosAt(texcoord);
    float dist = length(viewPos);
    vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    vec3 eye = gbufferModelViewInverse[3].xyz;
    float dither = bayer4(gl_FragCoord.xy) + 0.03125;

    vec3 scatter = vec3(0.0); // Licht, das dazukommt
    float veil = 0.0;         // so viel Hintergrund decken die Schwaden ab
    vec3 lamps = vec3(0.0);

    // Dimension zur Laufzeit erkennen (siehe deferred.fsh)
    bool isNether = fogColor.r > 0.10 && fogColor.g < 0.12 && fogColor.r > fogColor.b * 1.8;
    bool isEnd    = fogColor.r < 0.20 && fogColor.b < 0.30
                 && fogColor.r - fogColor.g > 0.01 && fogColor.b - fogColor.g > 0.01;
#ifdef CAT_THE_END
    isEnd = isEnd || biome_category == CAT_THE_END;
#endif

#if defined LIGHT_SHAFTS || defined VOL_FOG
    if (isEyeInWater != 2 && !isNether && !isEnd) {
        // Nebeldichte: identisch zur deferred-Berechnung
        float density = 0.010 * FOG_DENSITY;
        density *= 1.0 + rainStrength * 2.0;
        density *= 1.0 + blindness * 4.0;
#ifdef FOG_BREATHING
        density *= 1.0 + 0.12 * sin(frameTimeCounter * 0.13);
#endif
        if (isEyeInWater == 1) density = max(density, 0.10 * FOG_DENSITY);

        // Strahl endet an der Nebelwand - identisch zu deferred, damit
        // Gelaende an der Wand und Himmel dieselben Streu-Terme bekommen
        float wallEnd = min(FOG_LIMIT, far * 0.85);
        float rayLen = min(min(dist, shadowDistance), wallEnd);
        rayLen = mix(rayLen, wallEnd, smoothstep(wallEnd * 0.4, wallEnd * 0.7, dist));
        vec3 rayDir = viewPos / max(dist, 0.001);
        vec3 worldDir = mat3(gbufferModelViewInverse) * rayDir;

        float sunH = sin(sunAngle * 6.2831853);
        float dayF = clamp(sunH * 4.0, 0.0, 1.0);
        float nightF = clamp(-sunH * 4.0, 0.0, 1.0);
        float rainW = 1.0 - rainStrength * 0.85;
        // tiefstehende Sonne faerbt die Strahlen warm
        vec3 sunCol = mix(vec3(1.00, 0.56, 0.30), vec3(0.85, 0.80, 0.68), smoothstep(0.08, 0.55, sunH));
        vec3 lightCol = dayF * sunCol + nightF * vec3(0.18, 0.22, 0.30);
        // unter Wasser: Sonnenstrahlen kuehl-gruenlich gefiltert
        if (isEyeInWater == 1) lightCol *= vec3(0.45, 0.80, 0.75);

        float cosT = clamp(dot(rayDir, normalize(shadowLightPosition)), 0.0, 1.0);
        // der helle Kern (Hof um Sonne/Mond) schrumpft mit deren Groesse
        float phase = 0.09 + 0.34 * pow(cosT, 6.0)
                    + 1.10 * pow(cosT, 20.0 / (SUN_MOON_SIZE * SUN_MOON_SIZE));

        float skyEye = clamp(float(eyeBrightnessSmooth.y) / 240.0, 0.0, 1.0);
        // Farbe der Schwaden ohne Sonne: wie der Nebel im deferred-Pass
        vec3 ambient = mix(fogColor, vec3(dot(fogColor, vec3(0.299, 0.587, 0.114))), 0.5)
                     * 0.85 * vec3(0.96, 1.0, 0.94) * mix(0.12, 1.0, skyEye);
        // Schwaden: morgens und abends dichter, bei Regen auch, drinnen kaum
        float mist = 0.034 * VOL_FOG_DENSITY * mix(0.12, 1.0, skyEye)
                   * (1.0 + 1.2 * (1.0 - smoothstep(0.10, 0.60, abs(sunH))) + rainStrength * 0.8);
        vec3 world = mod(cameraPosition, vec3(4096.0));
        world.y = cameraPosition.y;

        float airT = 1.0; // Durchlass der klaren Luft (Lichtstreifen)
        float fogT = 1.0; // Durchlass der Schwaden
        float t0 = 0.0;
        for (int i = 0; i < VL_SAMPLES; i++) {
            // nah an der Kamera dichter abtasten: dort sieht man die Streifen
            float t1 = pow(float(i + 1) / float(VL_SAMPLES), 1.6) * rayLen;
            float t = mix(t0, t1, dither);
            float ds = t1 - t0;
            t0 = t1;
            vec3 p = eye + worldDir * t;
            // hinter der Flaeche gilt als beleuchtet: sonst zeichnet Gelaende
            // in der Nebelwand seinen Umriss in den Dunst
            float vis = t < dist ? sampleShadow(toShadowClip(p)) : 1.0;

#ifdef LIGHT_SHAFTS
            float airNext = airT * exp(-ds * density * 2.5);
            scatter += fogT * (airT - airNext) * vis * lightCol * phase * VL_STRENGTH * rainW;
            airT = airNext;
#endif
#ifdef VOL_FOG
            if (isEyeInWater == 0) {
                // zur Nebelwand hin ausblenden: die bleibt eine ruhige Flaeche
                float sigma = mist * wisps(world + p) * (1.0 - smoothstep(wallEnd * 0.55, wallEnd * 0.95, t));
                float step_ = 1.0 - exp(-sigma * ds);
                vec3 tone = ambient * (0.65 + 0.35 * vis)
                          + lightCol * vis * rainW * (0.12 + 0.42 * pow(cosT, 6.0));
                scatter += fogT * step_ * tone;
                fogT *= 1.0 - step_;
            }
#endif
        }
        veil = 1.0 - fogT;

#if defined LIGHT_SHAFTS && defined VL_GODRAYS
        // Strahlen im Bild: von jedem Pixel Richtung Sonne laufen und zaehlen,
        // wie viel freier Himmel auf dem Weg liegt. Was davor steht, schneidet
        // dunkle Bahnen hinein
        if (shadowLightPosition.z < 0.0) {
            vec4 clip = gbufferProjection * vec4(shadowLightPosition, 1.0);
            vec2 sun = clip.xy / clip.w * 0.5 + 0.5;
            float outside = length(max(abs(sun - 0.5) - 0.5, vec2(0.0)));
            float halo = pow(cosT, 4.0) * (1.0 - smoothstep(0.0, 0.6, outside));
            if (halo > 0.002) {
                vec2 to = sun - texcoord;
                to *= min(1.0, 0.9 / max(length(to * vec2(viewWidth / viewHeight, 1.0)), 0.0001));
                float open_ = 0.0;
                float total = 0.0;
                for (int i = 0; i < 24; i++) {
                    float f = (float(i) + dither) / 24.0;
                    vec2 uv = texcoord + to * f;
                    if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) continue;
                    // Gelaende tief in der Nebelwand verdeckt nichts
                    float free_ = texture2D(depthtex0, uv).x >= 1.0 ? 1.0
                                : smoothstep(wallEnd * 0.7, wallEnd * 0.95, length(viewPosAt(uv)));
                    float w = 1.0 - 0.7 * f;
                    open_ += free_ * w;
                    total += w;
                }
                if (total > 0.0) {
                    open_ /= total;
                    // freier Himmel leuchtet schon durch die Volumetrik: dort nur wenig
                    // dazugeben, sonst brennt er weiss aus
                    float ray = open_ * open_ * (1.0 - 0.8 * smoothstep(0.65, 1.0, open_));
                    scatter += lightCol * (ray * halo * 0.90 * VL_STRENGTH * rainW);
                }
            }
        }
#endif
    }
#endif

#if defined RT_ACTIVE && defined VOL_LAMPS
    if (isEyeInWater != 2) {
        vec3 ray = playerPos - eye;
        float len = length(ray);
        vec3 ro = eye + fract(cameraPosition) + vec3(VOXEL_DIM / 2);
        lamps = lampVolume(ro, ray / max(len, 0.001), min(len - 0.05, 40.0), dither);
        lamps = 0.45 * (1.0 - exp(-lamps * 0.055 * VOL_LAMPS_STRENGTH / 0.45));
    }
#endif

/* DRAWBUFFERS:86 */
    gl_FragData[0] = vec4(scatter, veil);
    gl_FragData[1] = vec4(lamps, 1.0);
}
