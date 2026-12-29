#version 430 compatibility

// LOST TAPE - shadow pass (Schattenkarte rendern + Voxel-Karte fuettern)
// Verzerrung: nahe Schatten bekommen mehr Aufloesung (mehr Details)

#include "/lib/rt_config.glsl"

attribute vec4 mc_Entity;
attribute vec4 at_midBlock;

uniform mat4 shadowModelViewInverse;
uniform vec3 cameraPosition;

out vec2 vTexcoord;
out vec4 vColor;
out vec3 vPos;    // Vertex, Ursprung = floor(cameraPosition)
out vec3 vCenter; // Blockmitte, gleicher Ursprung
out vec3 vNormal; // Normale in Weltachsen
out vec3 vMid;    // at_midBlock: Vertex -> Blockmitte in 1/64 Bloecken
out float vEmit;  // Leuchtstaerke des Blocks 0..15 (auch bei Mod-Bloecken)
out float vId;

void main() {
    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    vec3 playerPos = (shadowModelViewInverse * viewPos).xyz;

    gl_Position = gl_ProjectionMatrix * viewPos;
    float f = length(gl_Position.xy) * 0.9 + 0.1;
    gl_Position.xy /= f;

    vTexcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vColor = gl_Color;
    vMid = at_midBlock.xyz;
    vEmit = at_midBlock.w;
    // auf 1/64 Block runden (Modelle liegen auf 1/16): die Kamera-Matrizen
    // verschieben jeden Punkt pro Bild um winzige Betraege, und die Formen
    // schraeger Teile kippten sonst beim Laufen - die Schatten wackelten
    vPos = floor((playerPos + fract(cameraPosition)) * 64.0 + 0.5) / 64.0;
    vCenter = vPos + at_midBlock.xyz / 64.0;
    vNormal = mat3(shadowModelViewInverse) * normalize(gl_NormalMatrix * gl_Normal);
    vId = mc_Entity.x;
}
