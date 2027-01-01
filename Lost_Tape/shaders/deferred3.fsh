#version 120

// LOST TAPE - deferred3: das Raytracing-Licht glaetten und auf die Szene
// legen. Ein 4x4-Feld enthaelt genau einmal jedes Strahlenmuster; gemittelt
// wird nur ueber Pixel derselben Flaeche, Kanten bleiben scharf.

#include "/lib/rt_config.glsl"

uniform sampler2D colortex0;

#ifdef RT_ACTIVE
uniform sampler2D colortex3;
uniform sampler2D colortex4;
uniform sampler2D colortex5;
uniform sampler2D colortex11; // Lampenlicht, halbe Aufloesung
uniform sampler2D colortex12; // Glanzlichter, halbe Aufloesung
uniform sampler2D colortex8;
uniform sampler2D colortex7;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelView;
uniform float viewWidth;
uniform float viewHeight;
#ifdef RT_GI
uniform sampler2D colortex9;  // ein Strahl je Feld, dieses Bild
uniform sampler2D colortex1;
uniform float sunAngle;
uniform sampler2D colortex10; // gesammelt: Licht und Abstand des letzten Bilds
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferPreviousProjection;
uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;
#endif
#endif

varying vec2 texcoord;

#ifdef RT_ACTIVE
vec3 viewPosAt(vec2 uv) {
    vec4 v = gbufferProjectionInverse * vec4(uv * 2.0 - 1.0, texture2D(colortex7, uv).x * 2.0 - 1.0, 1.0);
    return v.xyz / v.w;
}
#endif

void main() {
    vec4 color = texture2D(colortex0, texcoord);

#ifdef RT_ACTIVE
    vec4 albedo = texture2D(colortex3, texcoord);
    vec4 center = texture2D(colortex5, texcoord);
    float vivid = albedo.a;

    if (center.a > 0.0) {
        vec2 px = vec2(1.0 / viewWidth, 1.0 / viewHeight);
        vec3 pos = viewPosAt(texcoord);
        vec3 nWorld = texture2D(colortex4, texcoord).xyz * 2.0 - 1.0;
        vec3 n = normalize(mat3(gbufferModelView) * nWorld);
        float tolerance = 0.03 + length(pos) * 0.004;

        vec3 light = vec3(0.0);
        vec3 spec = vec3(0.0);
        float total = 0.0;
        // die Lichtpuffer sind halb so gross: base = Pixel dort
        vec2 base = floor(gl_FragCoord.xy * 0.5);
        for (int x = -2; x <= 1; x++)
        for (int y = -2; y <= 1; y++) {
            vec2 low = base + vec2(float(x), float(y));
            vec4 l = texture2D(colortex11, (low + 0.5) * px);
            if (l.a <= 0.0) continue;
            vec2 uv = (low * 2.0 + 0.5) * px; // dort wurde gerechnet
            if (dot(nWorld, texture2D(colortex4, uv).xyz * 2.0 - 1.0) < 0.9) continue;
            if (abs(dot(viewPosAt(uv) - pos, n)) > tolerance) continue;
            // alle gleich: nur so kommt jedes der 16 Strahlenmuster einmal
            // vor und Schattenraender bleiben ruhig
            light += l.rgb;
            spec += texture2D(colortex12, (low + 0.5) * px).rgb;
            total += 1.0;
        }
        if (total <= 0.0) {
            // duenne Kante ohne passenden Nachbarn: das eigene Feld nehmen
            light = texture2D(colortex11, (base + 0.5) * px).rgb;
            spec = texture2D(colortex12, (base + 0.5) * px).rgb;
            total = 1.0;
        }
        light /= total;
        spec /= total;

        // weiches Limit: viele Fackeln brennen nicht aus
        light = 1.5 * (1.0 - exp(-light / 1.5));
        color.rgb += (albedo.rgb * light + spec) * center.a;
        vivid = COLOR_VIVID * clamp(dot(light, vec3(0.333)) * 3.0, 0.0, 1.0) * min(center.a, 1.0);
    }

#ifdef RT_GI
    vec4 history = vec4(0.0);
    // wie stark hier indirektes Licht ankommt: wie beim Blocklicht (Nebel,
    // Ecken), nur ohne dessen Daempfung bei Tag
    float day = clamp(sin(sunAngle * 6.2831853) * 4.0, 0.0, 1.0);
    float weight_ = min(center.a / (1.0 - 0.7 * texture2D(colortex1, texcoord).y * day), 1.0);
    if (weight_ > 0.0) {
        vec2 px_ = vec2(1.0 / viewWidth, 1.0 / viewHeight);
        vec3 pos = viewPosAt(texcoord);
        vec3 nWorld = texture2D(colortex4, texcoord).xyz * 2.0 - 1.0;
        vec3 n = normalize(mat3(gbufferModelView) * nWorld);
        float tolerance = 0.08 + length(pos) * 0.008;
        // colortex9 ist je Richtung um RT_GI_RES kleiner: base = Pixel dort,
        // full = Stelle im Bild. Nah zaehlt mehr und der Anteil laeuft stetig
        // auf null, sonst stehen Kloetze im Bild
        float cell = float(RT_GI_RES);
        float mid = max(cell * 0.5 - 0.5, 0.5);
        vec2 base = floor(gl_FragCoord.xy / cell);
        vec3 gi = vec3(0.0);
        float total = 0.0;
        for (int x = -2; x <= 2; x++)
        for (int y = -2; y <= 2; y++) {
            vec2 low = base + vec2(float(x), float(y));
            vec2 away = abs(low * cell + mid - (gl_FragCoord.xy - 0.5 + step(cell, 1.5))) / (2.5 * cell);
            float w = max(1.0 - away.x, 0.0) * max(1.0 - away.y, 0.0);
            if (w <= 0.0) continue;
            vec4 g = texture2D(colortex9, (low + 0.5) * px_);
            if (g.a <= 0.0) continue;
            vec2 full = (low * cell + mid) * px_;
            if (dot(nWorld, texture2D(colortex4, full).xyz * 2.0 - 1.0) < 0.9) continue;
            if (abs(dot(viewPosAt(full) - pos, n)) > tolerance * 1.5) continue;
            gi += g.rgb * w;
            total += w;
        }
        gi /= max(total, 0.001);

        // wo lag dieser Punkt im letzten Bild?
        vec3 before = texture2D(colortex7, texcoord).gba + cameraPosition - previousCameraPosition;
        vec4 prevView = gbufferPreviousModelView * vec4(before, 1.0);
        vec4 clip = gbufferPreviousProjection * prevView;
        vec2 at = clip.xy / clip.w * 0.5 + 0.5;
        if (clip.w > 0.0 && at.x > 0.0 && at.x < 1.0 && at.y > 0.0 && at.y < 1.0) {
            vec4 old = texture2D(colortex10, at);
            float expected = length(prevView.xyz);
            if (old.a > 0.0 && abs(old.a - expected) < 0.2 + 0.03 * expected)
                gi = mix(gi, old.rgb, total > 0.0 ? (RT_GI_RES > 2 ? 0.95 : 0.93) : 1.0);
        }
        history = vec4(gi, length(pos));
        // weich begrenzt und zurueckhaltend: Schatten sollen dunkel bleiben
        color.rgb += albedo.rgb * 0.6 * (1.0 - exp(-gi / 0.6)) * 0.5 * weight_;
    }
#endif

#ifdef RT_RAYS
    // die Lichtstrahlen ueber 4x4 Pixel mitteln, erst dann sind sie ruhig
    vec2 step_ = vec2(1.0 / viewWidth, 1.0 / viewHeight);
    vec3 rays = vec3(0.0);
    for (int x = -2; x <= 1; x++)
    for (int y = -2; y <= 1; y++)
        rays += texture2D(colortex8, texcoord + vec2(float(x), float(y)) * step_).rgb;
    rays /= 16.0;
    rays = 0.36 * (1.0 - exp(-rays / 0.36)); // weiche Obergrenze
    color.rgb += rays * (1.0 - color.rgb * 0.6);
    vivid = max(vivid, COLOR_VIVID * clamp(dot(rays, vec3(2.0)), 0.0, 1.0));
#endif

#ifdef RT_GI
/* RENDERTARGETS: 0,3,10 */
    gl_FragData[2] = history;
#else
/* DRAWBUFFERS:03 */
#endif
    gl_FragData[0] = color;
    gl_FragData[1] = vec4(albedo.rgb, vivid);
#else
/* DRAWBUFFERS:0 */
    gl_FragData[0] = color;
#endif
}
