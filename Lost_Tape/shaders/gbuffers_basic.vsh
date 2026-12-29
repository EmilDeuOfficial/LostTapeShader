#version 120

// LOST TAPE — gbuffers_basic (Linien, Auswahlbox usw.)

varying vec4 glcolor;

uniform mat4 gbufferModelViewInverse;
varying vec3 vPlayer; // Position relativ zur Kamera

void main() {
    vPlayer = (gbufferModelViewInverse * (gl_ModelViewMatrix * gl_Vertex)).xyz;
    glcolor = gl_Color;
    gl_Position = ftransform();
}
