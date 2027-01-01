#version 120

// LOST TAPE - composite1: die Volumetrik aus composite glaetten und auf die
// Szene legen. Ein 4x4-Feld enthaelt jedes Dither-Muster genau einmal;
// gemittelt wird nur ueber Pixel in aehnlicher Entfernung.

#include "/lib/rt_config.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex3;
uniform sampler2D colortex6;
uniform sampler2D colortex8;
uniform sampler2D depthtex0;
uniform mat4 gbufferProjectionInverse;
uniform float viewWidth;
uniform float viewHeight;

varying vec2 texcoord;

float distAt(vec2 uv) {
    vec4 v = gbufferProjectionInverse * vec4(uv * 2.0 - 1.0, texture2D(depthtex0, uv).x * 2.0 - 1.0, 1.0);
    return length(v.xyz / v.w);
}

void main() {
    vec2 px = vec2(1.0 / viewWidth, 1.0 / viewHeight);
    float center = distAt(texcoord);
    // composite rechnet in halber Aufloesung: base = Pixel dort
    vec2 base = floor(gl_FragCoord.xy * 0.5);

    vec4 volume = vec4(0.0);
    vec3 lamps = vec3(0.0);
    float total = 0.0;
    for (int x = -2; x <= 1; x++)
    for (int y = -2; y <= 1; y++) {
        vec2 low = base + vec2(float(x), float(y)) + 0.5;
        float w = abs(distAt(low * 2.0 * px) - center) < 0.3 + center * 0.08 ? 1.0 : 0.02;
        volume += texture2D(colortex8, low * px) * w;
        lamps += texture2D(colortex6, low * px).rgb * w;
        total += w;
    }
    volume /= total;
    lamps /= total;

    vec4 color = texture2D(colortex0, texcoord);
    color.rgb = color.rgb * (1.0 - volume.a) + volume.rgb;
    color.rgb += lamps * (1.0 - color.rgb * 0.6);

    // Anteil farbigen Lichts: final entsaettigt dort weniger
    float vivid = texture2D(colortex3, texcoord).a * (1.0 - volume.a);
    color.a = max(vivid, COLOR_VIVID * clamp(dot(lamps, vec3(2.0)), 0.0, 1.0));

/* DRAWBUFFERS:2 */
    gl_FragData[0] = color;
}
