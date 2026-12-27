// LOST TAPE - Partikel-Pixel erkennen
//
// depthtex0 enthaelt die Partikel, colortex7 nicht. Liegt depthtex0 klar davor,
// gehoert das Pixel einem Partikel. Der hat sich beim Zeichnen schon selbst
// beleuchtet und benebelt: spaetere Paesse lassen ihn in Ruhe. Braucht die
// Uniforms depthtex0, colortex7 und gbufferProjectionInverse.

float viewDistance(vec2 uv, float depth) {
    vec4 v = gbufferProjectionInverse * vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
    return length(v.xyz / v.w);
}

bool isParticle(vec2 uv) {
    float all_ = viewDistance(uv, texture2D(depthtex0, uv).x);
    float solid_ = viewDistance(uv, texture2D(colortex7, uv).x);
    return solid_ - all_ > 0.02 + all_ * 0.002;
}
