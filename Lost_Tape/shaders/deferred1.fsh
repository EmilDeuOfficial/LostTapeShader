#version 430 compatibility

// LOST TAPE - deferred1: Lampenlicht mit Schatten, in halber Aufloesung
// (scale.deferred1 in shaders.properties, ein Viertel der Strahlen).
// deferred3 glaettet es und legt es auf die Szene, die Texturen bleiben dabei
// in voller Aufloesung

#include "/lib/rt_config.glsl"

uniform sampler2D colortex1;
uniform sampler2D colortex5; // a: wie stark hier Lampenlicht ankommt (aus deferred)
uniform sampler2D colortex4;
uniform sampler2D colortex7;

#ifdef RT_ACTIVE
uniform float viewWidth;
uniform float viewHeight;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform float frameTimeCounter;
uniform float sunAngle;

#include "/lib/rt_common.glsl"
#include "/lib/rt_trace.glsl"
float bayer2(vec2 a) { a = floor(a); return fract(a.x * 0.5 + a.y * a.y * 0.75); }
float bayer4(vec2 a) { return bayer2(0.5 * a) * 0.25 + bayer2(a); }
#endif

varying vec2 texcoord;

void main() {
    vec4 light = vec4(0.0);
    vec4 spec = vec4(0.0);
#ifdef RT_ACTIVE
    // genau ein Pixel des vollen Bilds steht fuer das 2x2-Feld (deferred2
    // prueft an derselben Stelle, ob die Flaeche passt)
    vec2 uv = (floor(gl_FragCoord.xy) * 2.0 + 0.5) / vec2(viewWidth, viewHeight);
    float depth = texture2D(colortex7, uv).x;
    vec4 nm = texture2D(colortex4, uv);
    // Welche Flaechen Licht bekommen, hat deferred schon entschieden. Nicht an
    // colortex3 pruefen: dessen Alpha hat deferred inzwischen ueberschrieben,
    // dann rechnete hier nirgends etwas und der Boden blieb schwarz
    if (depth < 1.0 && texture2D(colortex5, uv).a > 0.0) {
        vec3 player = texture2D(colortex7, uv).gba;
        vec3 n = normalize(nm.xyz * 2.0 - 1.0);
        vec2 lm = texture2D(colortex1, uv).xy;
        float blockL = clamp((lm.x - 0.03125) / 0.9375, 0.0, 1.0);
        vec3 viewDir = normalize(player - gbufferModelViewInverse[3].xyz);
        vec3 p = player + fract(cameraPosition) + vec3(VOXEL_DIM / 2) + n * (0.02 + length(player) * 0.0004);
        int slot = int(bayer4(gl_FragCoord.xy) * 16.0 + 0.5);
        vec3 glint;
        light = vec4(rtLighting(p, n, reflect(viewDir, n), blockL, slot, glint) * RT_STRENGTH, 1.0);
#ifdef REFLECTIONS
        // Glanzlichter auf glatten Bloecken
        if (nm.a > 0.1) spec = vec4(glint * (nm.a > 0.3 ? 0.9 : 0.45) * REFLECTION_STRENGTH, 1.0);
#endif
    }
#endif

/* RENDERTARGETS: 11,12 */
    gl_FragData[0] = light;
    gl_FragData[1] = spec;
}
