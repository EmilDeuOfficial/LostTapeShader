#version 120

// LOST TAPE — gbuffers_beaconbeam: KEIN Selbst-Nebel. Der Strahl schreibt
// eigene Tiefe und zeichnet vor dem deferred-Pass — deferred benebelt ihn
// dort genau einmal, wie das Gelaende daneben.

uniform sampler2D texture;

varying vec2 texcoord;
varying vec4 glcolor;

varying vec3 vPlayer;

void main() {
    vec4 color = texture2D(texture, texcoord) * glcolor;
    if (color.a < 0.01) discard;

    // Licht- und Materialpuffer ueberschreiben: sonst beleuchtet der
    // deferred-Pass den Strahl mit den Bloecken dahinter und man sieht durch
/* DRAWBUFFERS:01347 */
    gl_FragData[0] = color;
    gl_FragData[1] = vec4(1.0, 0.0, 0.0, 1.0); // kein Sonnenschatten
    gl_FragData[2] = vec4(0.0);                // kein Blocklicht
    gl_FragData[3] = vec4(0.0);                // keine Spiegelung
    gl_FragData[4] = vec4(gl_FragCoord.z, vPlayer); // Tiefe ohne Partikel und Position
}
