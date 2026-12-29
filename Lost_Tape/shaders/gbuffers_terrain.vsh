#version 120

// LOST TAPE — gbuffers_terrain (Blöcke, auch Block-Entities via Fallback)

#define VERTEX_SNAP // PSX-style wobbly vertex snapping
#define SNAP_RES 200.0 // [96.0 128.0 160.0 200.0 240.0 320.0 400.0]

uniform float viewWidth;
uniform float viewHeight;
uniform mat4 gbufferModelViewInverse;

attribute vec4 mc_Entity;
attribute vec4 at_midBlock;
uniform int blockEntityId;
uniform int renderStage;

varying vec2 texcoord;
varying vec2 lmcoord;
varying vec4 glcolor;
varying float viewDist;
varying vec3 worldNormal;
varying float material;

varying vec3 vPlayer; // Position relativ zur Kamera

void main() {
    vPlayer = (gbufferModelViewInverse * (gl_ModelViewMatrix * gl_Vertex)).xyz;
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord  = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    glcolor  = gl_Color;
    worldNormal = mat3(gbufferModelViewInverse) * normalize(gl_NormalMatrix * gl_Normal);
    // 0.2 glatt, 0.4 Metall, 1.0 Lichtquelle (siehe block.properties)
    material = 0.0;
    if (mc_Entity.x > 10100.5 && mc_Entity.x < 10132.5) material = 1.0;
    else if (mc_Entity.x > 10299.5 && mc_Entity.x < 10300.5) material = 0.2;
    else if (mc_Entity.x > 10300.5 && mc_Entity.x < 10301.5) material = 0.4;
#ifdef IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE
    // leuchtende Bloecke aus Mods
    if (at_midBlock.w > 3.5) material = 1.0;
#endif

    // Block-Entities (Glocke, Truhe) laufen auch hier durch, ihre Block-Werte
    // sind nicht gueltig - ohne diese Zeile leuchtet die Glocke
    if (dot(at_midBlock.xyz, at_midBlock.xyz) < 0.5) material = 0.0;
    if (blockEntityId > 0) material = 0.0;
#ifdef MC_RENDER_STAGE_BLOCK_ENTITIES
    if (renderStage == MC_RENDER_STAGE_BLOCK_ENTITIES) material = 0.0;
#endif

    vec4 vpos = gl_ModelViewMatrix * gl_Vertex;
    viewDist = length(vpos.xyz);
    vec4 clip = gl_ProjectionMatrix * vpos;

#ifdef VERTEX_SNAP
    if (clip.w > 0.0) {
        vec2 grid = vec2(SNAP_RES * viewWidth / viewHeight, SNAP_RES);
        clip.xy = floor(clip.xy / clip.w * grid + 0.5) / grid * clip.w;
    }
#endif

    gl_Position = clip;
}
