#version 430 compatibility

#define LIGHT_GAMMA 1.20 // [0.80 0.90 1.00 1.10 1.20 1.35 1.50 1.75 2.00]
#define NIGHT_BRIGHTNESS 1.00 // [0.00 0.50 1.00 1.50 2.00 3.00]
#define BLOCKLIGHT_BOOST 1.25 // [0.50 0.75 1.00 1.25 1.50 1.75 2.00]
#define HAND_LIGHT // dynamisches Licht von Fackeln & Co. in der Hand
#define HAND_LIGHT_STRENGTH 1.00 // [0.50 0.75 1.00 1.25 1.50 2.00]
#define WATER_OPACITY 0.90 // [0.30 0.40 0.45 0.50 0.60 0.75 0.90 1.00]
#define FOG_DENSITY 1.00 // [0.00 0.25 0.50 0.75 1.00 1.25 1.50 2.00 2.50 3.00]
#define FOG_START 8.0 // [0.0 4.0 8.0 12.0 16.0 24.0 32.0 48.0 64.0 96.0 128.0]
#define FOG_LIMIT 128.0 // [64.0 96.0 128.0 160.0 192.0 256.0 512.0]
#define FOG_BREATHING // langsames An- und Abschwellen des Nebels

uniform sampler2D gtexture;
uniform sampler2D lightmap;
uniform float sunAngle;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;
uniform int heldItemId;
uniform int heldItemId2;
uniform vec3 fogColor;
uniform float far;
uniform float rainStrength;
uniform float blindness;
uniform float frameTimeCounter;
uniform int isEyeInWater;
uniform float nightVision;
uniform ivec2 eyeBrightnessSmooth;

varying vec2 texcoord;
varying vec2 lmcoord;
varying vec4 glcolor;
varying float viewDist;
varying float blockId;
varying vec3 worldNormal;
varying vec3 viewPosition;

#include "/lib/rt_config.glsl"

#ifdef REFLECTIONS
uniform sampler2D colortex5; // fertige opake Szene (deferred2)
uniform sampler2D depthtex1; // Tiefe ohne Transluzente
uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform float viewWidth;
uniform float viewHeight;

#include "/lib/reflect.glsl"
#ifdef RT_ACTIVE
uniform vec3 shadowLightPosition;
uniform sampler2D shadowtex1;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
#include "/lib/rt_common.glsl"
#include "/lib/rt_trace.glsl"
#include "/lib/voxel_reflect.glsl"
#endif
#endif

#include "/lib/room.glsl"

// Schicht-Nebel: dieselbe Formel wie der Hintergrund-Nebel in deferred —
// jede transluzente Schicht benebelt sich beim Zeichnen an ihrer EIGENEN
// Distanz (Vanilla-Modell). deferred hat den Hintergrund bereits benebelt.
#include "/lib/end_config.glsl"

vec3 layerFog(vec3 col, float distV) {
    vec3 fc = fogColor;
    float flum = dot(fc, vec3(0.299, 0.587, 0.114));
    fc = mix(fc, vec3(flum), 0.5);
    fc *= 0.85;
    fc *= vec3(0.96, 1.0, 0.94);
    float density = 0.010 * FOG_DENSITY;
    density *= 1.0 + rainStrength * 2.0;
    density *= 1.0 + blindness * 4.0;
    bool isNether = fogColor.r > 0.10 && fogColor.g < 0.12 && fogColor.r > fogColor.b * 1.8;
    bool isEnd    = fogColor.r < 0.20 && fogColor.b < 0.30
                 && fogColor.r - fogColor.g > 0.01 && fogColor.b - fogColor.g > 0.01;
    if (isNether) density *= 1.4;
#ifdef END_SKY
    if (isEnd) fc = END_HAZE;
#else
    if (isEnd) fc = max(fc, vec3(0.16, 0.15, 0.21));
#endif
#ifdef FOG_BREATHING
    density *= 1.0 + 0.12 * sin(frameTimeCounter * 0.13);
#endif
    if (isEyeInWater == 1) { density = max(density, 0.10 * FOG_DENSITY); fc = vec3(0.03, 0.07, 0.06); }
    else if (isEyeInWater == 2) { density = max(density, 0.60); fc = vec3(0.45, 0.12, 0.02); }
    float fogD = distV;
    if (isEyeInWater == 0) fogD = max(distV - FOG_START, 0.0);
    float fogA = 1.0 - exp(-fogD * density);
    float wallEnd = min(FOG_LIMIT, far * 0.85);
    fogA = max(fogA, smoothstep(wallEnd * 0.2, wallEnd, distV));
    fogA = min(fogA / 0.97, 1.0);
    // in lichtlosen Raeumen ist auch der Nebel dunkel
    fc *= roomShade(max(lmcoord.y, float(eyeBrightnessSmooth.y) / 240.0), fogColor, nightVision);
    return mix(col, fc, fogA);
}

varying vec3 vPlayer;

void main() {
    vec4 color = texture2D(gtexture, texcoord) * glcolor;
    if (color.a < 0.01) discard;

    vec3 light = texture2D(lightmap, lmcoord).rgb;
    light = pow(light, vec3(LIGHT_GAMMA));

    // Aufhellungen (Fackel-Boost, Mondlicht) NUR auf echtem Wasser:
    // gefaerbtes Glas & Co. wuerden sonst im Dunkeln als heller Film
    // ueber der Szene liegen und die Flaechen dahinter aufhellen
    if (blockId > 10007.5 && blockId < 10008.5) {
        vec3 torchLight = texture2D(lightmap, vec2(lmcoord.x, 0.03125)).rgb;
        light = max(light, torchLight * BLOCKLIGHT_BOOST);
        float nightF = clamp(-sin(sunAngle * 6.2831853) * 4.0, 0.0, 1.0);
        light += vec3(0.035, 0.045, 0.065) * (NIGHT_BRIGHTNESS * nightF * lmcoord.y);
    }

    // ohne Himmels- und Blocklicht wird es fast schwarz
    light *= roomShade(max(lmcoord.x, lmcoord.y), fogColor, nightVision);

#ifdef HAND_LIGHT
    // dynamisches Licht: gehaltene Fackeln & Co. beleuchten die Umgebung
    float handLv = float(max(heldBlockLightValue, heldBlockLightValue2));
    if (handLv > 0.5) {
        int hid = heldItemId;
        if (heldBlockLightValue2 > heldBlockLightValue) hid = heldItemId2;
        // Lichtfarbe passend zum gehaltenen Block (item.properties)
        vec3 handCol = vec3(1.00, 0.72, 0.45);                // Standard: warm
        if (hid == 11) handCol = vec3(0.35, 0.85, 1.00);      // Soul: tuerkis
        else if (hid == 12) handCol = vec3(0.60, 0.92, 0.95); // Seelaterne: kalt
        else if (hid == 13) handCol = vec3(1.00, 0.25, 0.15); // Redstone: rot
        else if (hid == 14) handCol = vec3(0.75, 0.45, 1.00); // Amethyst: violett
        else if (hid == 15) handCol = vec3(0.95, 0.95, 1.00); // End Rod: weiss
        float att = clamp(1.0 - viewDist / (handLv * 0.8), 0.0, 1.0);
        // Staerke skaliert mit dem Lichtlevel des Blocks
        light += handCol * (att * att * HAND_LIGHT_STRENGTH * (0.5 + handLv / 30.0));
    }
#endif

    color.rgb *= light;

    float tLum = dot(color.rgb, vec3(0.299, 0.587, 0.114));
    if (blockId > 10007.5 && blockId < 10008.5) {
        // Wasser durchsichtiger: die Blockfarben am Grund kommen durch
        color.rgb *= vec3(0.92, 0.97, 0.95);
        // von oben deutlich deckender; von unten bleibt der Blick nach
        // draussen so klar wie bisher
        color.a *= (isEyeInWater == 1) ? min(WATER_OPACITY, 0.45) : WATER_OPACITY;
    } else if (blockId > 10008.5 && blockId < 10009.5) {
        // Nether-Portal: kraeftiger deckend UND Saettigung vorverstaerkt,
        // damit das Lila das entsaettigende Analog-Grading uebersteht —
        // aber wie in Vanilla bleibt es LEICHT durchsichtig
        color.a = min(color.a * 1.6, 0.82);
        color.rgb = clamp(mix(vec3(tLum), color.rgb, 1.4), 0.0, 1.0);
    } else {
        // gefaerbtes Glas & Co.: Deckkraft bleibt VANILLA, damit die
        // Blockfarben und Texturen dahinter erkennbar bleiben — nur ein
        // Hauch Saettigungs-Ausgleich gegen das entsaettigende Grading
        color.rgb = clamp(mix(vec3(tLum), color.rgb, 1.12), 0.0, 1.0);
    }

#ifdef REFLECTIONS
    bool isWater = blockId > 10007.5 && blockId < 10008.5;
    bool isPortal = blockId > 10008.5 && blockId < 10009.5;
    if (isEyeInWater == 0 && !isPortal) {
        vec3 nWorld = normalize(worldNormal);
        // leichte Wellen auf dem Wasser
        if (isWater && nWorld.y > 0.9) {
            vec3 w = (gbufferModelViewInverse * vec4(viewPosition, 1.0)).xyz + cameraPosition;
            nWorld.x += 0.018 * sin(w.x * 2.1 + w.z * 0.7 + frameTimeCounter * 1.6);
            nWorld.z += 0.018 * sin(w.z * 2.6 - w.x * 0.9 + frameTimeCounter * 1.3);
            nWorld = normalize(nWorld);
        }
        vec3 n = normalize(mat3(gbufferModelView) * nWorld);
        vec3 v = normalize(viewPosition);
        float amount = min(reflFresnel(isWater ? 0.03 : 0.012, v, n), isWater ? 0.30 : 0.07);
        amount *= REFLECTION_STRENGTH * (1.0 - smoothstep(48.0, 80.0, viewDist));

        vec4 hit = traceReflection(depthtex1, viewPosition + n * (0.03 + 0.002 * viewDist),
                                   reflect(v, n), 0.5);
        vec3 img = vec3(0.0);
        float found = 0.0;
        if (hit.w > 0.5) {
            img = vec3(0.0);
            for (int k = 0; k < 9; k++) {
                float a = float(k) * 2.39996;
                float rad = 0.008 * sqrt((float(k) + 0.5) / 9.0);
                img += texture2D(colortex5, hit.xy + vec2(cos(a), sin(a) * 1.7) * rad).rgb;
            }
            img = reflMute(img / 9.0);
            found = reflEdge(hit.xy);
        }
        bool voxel = false;
#ifdef RT_ACTIVE
        vec3 dirW = normalize(mat3(gbufferModelViewInverse) * reflect(v, n));
        vec4 vox = voxelReflection(vPlayer, nWorld, dirW, lmcoord.y, colortex5, depthtex1);
        if (vox.a >= 0.0 && (hit.w < 0.5 || hit.z > vox.a - 0.6)) {
            img = reflMute(vox.rgb);
            found = 1.0;
            voxel = true;
        }
#endif
        // Wasser unter freiem Himmel spiegelt ihn auch ausserhalb des Bildes
        if (isWater && !voxel) {
            vec3 sky = fogColor * vec3(0.80, 0.85, 0.82);
#ifdef RT_ACTIVE
            sky = reflSky(dirW);
#endif
            float open = smoothstep(0.5, 0.95, lmcoord.y);
            img = mix(sky, img, found);
            found = max(found, open);
        }
        amount = clamp(amount * found, 0.0, 0.85);
        // Spiegelbild UEBER die Schicht legen (passend zum Alpha-Blending)
        float alpha = 1.0 - (1.0 - color.a) * (1.0 - amount);
        color.rgb = (img * amount + color.rgb * color.a * (1.0 - amount)) / max(alpha, 0.001);
        color.a = alpha;
#ifdef RT_ACTIVE
        // Glitzerbahn: feinere Wellen als fuers Spiegelbild
        if (isWater && nWorld.y > 0.9) {
            vec3 w = vPlayer + mod(cameraPosition, vec3(1024.0));
            vec3 g = nWorld;
            g.x += 0.045 * sin(w.x * 5.3 + w.z * 3.1 + frameTimeCounter * 2.7) + 0.030 * sin(w.z * 11.0 - frameTimeCounter * 3.9);
            g.z += 0.045 * sin(w.z * 4.7 - w.x * 2.3 + frameTimeCounter * 2.2) + 0.030 * sin(w.x * 9.0 + frameTimeCounter * 3.3);
            vec3 ray = reflect(normalize(vPlayer - gbufferModelViewInverse[3].xyz), normalize(g));
            vec3 glint = reflGlint(vPlayer, ray, 220.0) * smoothstep(0.5, 0.95, lmcoord.y)
                       * min(0.8 * REFLECTION_STRENGTH, 1.0);
            float add = clamp(max(glint.r, max(glint.g, glint.b)), 0.0, 1.0);
            if (add > 0.0) {
                float joined = 1.0 - (1.0 - color.a) * (1.0 - add);
                color.rgb = (color.rgb * color.a + glint) / max(joined, 0.001);
                color.a = joined;
            }
        }
#endif
    }
#endif

    // Selbst-Benebelung an der eigenen Distanz: der Hintergrund ist vom
    // deferred-Pass bereits fertig benebelt, diese Schicht mischt sich
    // mit ihrem eigenen Nebel darueber (Vanilla-Modell)
    color.rgb = layerFog(color.rgb, viewDist);

/* DRAWBUFFERS:07 */
    // kein Schreiben in colortex1: die Lichtdaten des Bodens HINTER dem Glas bleiben erhalten
    gl_FragData[0] = color;
    gl_FragData[1] = vec4(gl_FragCoord.z, vPlayer); // Tiefe ohne Partikel und Position
}
