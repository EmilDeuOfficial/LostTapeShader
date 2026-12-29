#version 120

// LOST TAPE — gbuffers_water (Wasser, Glas, Eis — alles Transluzente)

#define VERTEX_SNAP // PSX-style wobbly vertex snapping
#define SNAP_RES 200.0 // [96.0 128.0 160.0 200.0 240.0 320.0 400.0]

uniform float viewWidth;
uniform float viewHeight;
uniform mat4 gbufferModelViewInverse;

attribute vec4 mc_Entity;

varying vec2 texcoord;
varying vec2 lmcoord;
varying vec4 glcolor;
varying float viewDist;
varying float blockId;
varying vec3 worldNormal;
varying vec3 viewPosition;

varying vec3 vPlayer; // Position relativ zur Kamera

void main() {
    vPlayer = (gbufferModelViewInverse * (gl_ModelViewMatrix * gl_Vertex)).xyz;
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord  = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    glcolor  = gl_Color;
    blockId  = mc_Entity.x;
    worldNormal = mat3(gbufferModelViewInverse) * normalize(gl_NormalMatrix * gl_Normal);

    vec4 vpos = gl_ModelViewMatrix * gl_Vertex;
    viewDist = length(vpos.xyz);
    viewPosition = vpos.xyz;
    vec4 clip = gl_ProjectionMatrix * vpos;

#ifdef VERTEX_SNAP
    if (clip.w > 0.0) {
        vec2 grid = vec2(SNAP_RES * viewWidth / viewHeight, SNAP_RES);
        clip.xy = floor(clip.xy / clip.w * grid + 0.5) / grid * clip.w;
    }
#endif

    gl_Position = clip;
}
