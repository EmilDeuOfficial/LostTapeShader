#version 120

// LOST TAPE - deferred1: das Raytracing-Licht glaetten und auf die Szene
// legen. Ein 4x4-Feld enthaelt genau einmal jedes Strahlenmuster; gemittelt
// wird nur ueber Pixel derselben Flaeche, Kanten bleiben scharf.

#include "/lib/rt_config.glsl"

uniform sampler2D colortex0;

#ifdef RT_ACTIVE
uniform sampler2D colortex3;
uniform sampler2D colortex4;
uniform sampler2D colortex5;
uniform sampler2D colortex6;
uniform sampler2D colortex8;
uniform sampler2D colortex7;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelView;
uniform float viewWidth;
uniform float viewHeight;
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
        for (int x = -2; x <= 1; x++)
        for (int y = -2; y <= 1; y++) {
            vec2 uv = texcoord + vec2(float(x), float(y)) * px;
            vec4 l = texture2D(colortex5, uv);
            if (l.a <= 0.0) continue;
            if (dot(nWorld, texture2D(colortex4, uv).xyz * 2.0 - 1.0) < 0.9) continue;
            if (abs(dot(viewPosAt(uv) - pos, n)) > tolerance) continue;
            light += l.rgb;
            spec += texture2D(colortex6, uv).rgb;
            total += 1.0;
        }
        if (total < 0.5) {
            light = center.rgb;
            spec = texture2D(colortex6, texcoord).rgb;
            total = 1.0;
        }
        light /= total;
        spec /= total;

        // weiches Limit: viele Fackeln brennen nicht aus
        light = 1.5 * (1.0 - exp(-light / 1.5));
        color.rgb += (albedo.rgb * light + spec) * center.a;
        vivid = COLOR_VIVID * clamp(dot(light, vec3(0.333)) * 3.0, 0.0, 1.0) * min(center.a, 1.0);
    }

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

/* DRAWBUFFERS:03 */
    gl_FragData[0] = color;
    gl_FragData[1] = vec4(albedo.rgb, vivid);
#else
/* DRAWBUFFERS:0 */
    gl_FragData[0] = color;
#endif
}
