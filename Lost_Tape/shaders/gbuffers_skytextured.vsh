#version 120

// LOST TAPE — gbuffers_skytextured (Sonne & Mond)

#define SUN_MOON_SIZE 0.50 // [0.25 0.35 0.50 0.65 0.80 1.00]

uniform vec3 sunPosition;
uniform int renderStage;

varying vec2 texcoord;
varying vec4 glcolor;

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    glcolor  = gl_Color;
    vec4 vpos = gl_ModelViewMatrix * gl_Vertex;
#ifdef MC_RENDER_STAGE_SUN
    // Sonne & Mond um ihren eigenen Mittelpunkt verkleinern. Der Mond steht
    // genau gegenueber der Sonne, dieselbe Achse gilt also fuer beide.
    if (renderStage == MC_RENDER_STAGE_SUN || renderStage == MC_RENDER_STAGE_MOON) {
        vec3 axis = normalize(sunPosition);
        vec3 center = axis * dot(vpos.xyz, axis);
        vpos.xyz = center + (vpos.xyz - center) * SUN_MOON_SIZE;
    }
#endif
    gl_Position = gl_ProjectionMatrix * vpos;
}
