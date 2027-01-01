#version 430 compatibility

// LOST TAPE - deferred2: das indirekte Licht, ein Strahl je Feld aus
// RT_GI_RES x RT_GI_RES Pixeln (scale.deferred2 in shaders.properties). Es ist
// weich und wird ueber viele Bilder gesammelt; deferred3 legt es auf die Szene

#include "/lib/rt_config.glsl"

uniform sampler2D colortex1;
uniform sampler2D colortex4;
uniform sampler2D colortex5; // a: wie stark hier Licht ankommt (aus deferred)
uniform sampler2D colortex7;

#if defined RT_ACTIVE && defined RT_GI
uniform float viewWidth;
uniform float viewHeight;
uniform sampler2D shadowtex1;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform mat4 gbufferModelViewInverse;
uniform vec3 shadowLightPosition;
uniform vec3 cameraPosition;
uniform vec3 fogColor;
uniform float frameTimeCounter;
uniform float sunAngle;
uniform float rainStrength;
uniform int frameCounter;
uniform int biome_category;

#include "/lib/end_config.glsl"
#include "/lib/rt_common.glsl"
#include "/lib/rt_trace.glsl"
#include "/lib/voxel_hit.glsl"
#include "/lib/gi.glsl"
#endif

varying vec2 texcoord;

void main() {
    // Gewicht 0: hier gibt es nichts zu sammeln
    vec4 result = vec4(0.0);
#if defined RT_ACTIVE && defined RT_GI
    // genau ein Pixel des vollen Bilds steht fuer das Feld (deferred3 prueft an
    // derselben Stelle, ob die Flaeche passt)
    float cell = float(RT_GI_RES);
    vec2 uv = (floor(gl_FragCoord.xy) * cell + max(cell * 0.5 - 0.5, 0.5)) / vec2(viewWidth, viewHeight);
    float depth = texture2D(colortex7, uv).x;
    if (depth < 1.0 && texture2D(colortex5, uv).a > 0.0) {
        bool isNether = fogColor.r > 0.10 && fogColor.g < 0.12 && fogColor.r > fogColor.b * 1.8;
        bool isEnd    = fogColor.r < 0.20 && fogColor.b < 0.30
                     && fogColor.r - fogColor.g > 0.01 && fogColor.b - fogColor.g > 0.01;
#ifdef CAT_THE_END
        isEnd = isEnd || biome_category == CAT_THE_END;
#endif
        vec3 player = texture2D(colortex7, uv).gba;
        vec3 n = normalize(texture2D(colortex4, uv).xyz * 2.0 - 1.0);
        vec3 p = player + fract(cameraPosition) + vec3(VOXEL_DIM / 2) + n * (0.02 + length(player) * 0.0004);
        rtSelf = max(abs(n.x), max(abs(n.y), abs(n.z))) > 0.99 ? 0.03 : 0.15;
        vec3 gi = giRay(p, n, texture2D(colortex1, uv).y, !isNether && !isEnd) * RT_GI_STRENGTH;
        result = vec4(gi, 1.0);
    }
#endif

/* DRAWBUFFERS:9 */
    gl_FragData[0] = result;
}
