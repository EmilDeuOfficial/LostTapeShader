#version 120

varying vec4 glcolor;

varying vec3 vPlayer;

void main() {
/* DRAWBUFFERS:07 */
    gl_FragData[0] = glcolor;
    gl_FragData[1] = vec4(gl_FragCoord.z, vPlayer); // Tiefe ohne Partikel und Position
}
