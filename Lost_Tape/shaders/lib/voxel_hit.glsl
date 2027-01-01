// LOST TAPE - Strahlen in die Voxel-Karte mit Farbe des Treffers, fuer
// Spiegelungen und indirektes Licht. Braucht rt_common.glsl, rt_trace.glsl
// sowie shadowtex1, shadowModelView und shadowProjection.

// Loch in der Blatt-Textur an dieser Stelle?
bool leafHole(ivec3 v, vec3 n, vec3 hitPos) {
    int slot = n.y < -0.5 ? 0 : n.y > 0.5 ? 1 : 2;
    uint where = texelFetch(faceSampler, v + ivec3(0, (slot + 3) * VOXEL_DIM.y, 0), 0).r;
    // ohne ganze Blockseite (Tang, Haengepflanzen): im Spiegel nur, was das
    // Bild selbst zeigt, sonst stehen dort dunkle Wuerfel
    if (where == 0u) return true;
    vec2 lo = vec2(float(where & 16383u), float((where >> 14) & 16383u));
    vec2 uv = clamp(faceUv(n, clamp(hitPos - vec3(v), 0.0, 1.0)), 0.02, 0.98);
    vec2 at = (lo + uv * exp2(float(where >> 28))) / vec2(textureSize(blockAtlas, 0));
    return textureLod(blockAtlas, at, 0.0).a < 0.5;
}

// Muster der echten Textur an dieser Stelle, bezogen auf ihre mittlere Farbe.
// Gibt es keine Textur, bleibt es bei 1
vec3 faceDetail(uint where, vec3 n, vec3 f) {
    if (where == 0u) return vec3(1.0);
    vec2 uv = faceUv(n, f);
    vec2 lo = vec2(float(where & 16383u), float((where >> 14) & 16383u));
    float edge = exp2(float(where >> 28));
    vec2 atlas = vec2(textureSize(blockAtlas, 0));
    vec3 texel = textureLod(blockAtlas, (lo + clamp(uv, 0.02, 0.98) * edge) / atlas, 0.0).rgb;
    // dieselben vier Punkte wie beim Speichern der Farbe
    vec3 mean = (textureLod(blockAtlas, (lo + vec2(0.12, 0.19) * edge) / atlas, 0.0).rgb
               + textureLod(blockAtlas, (lo + vec2(0.62, 0.22) * edge) / atlas, 0.0).rgb
               + textureLod(blockAtlas, (lo + vec2(0.21, 0.66) * edge) / atlas, 0.0).rgb
               + textureLod(blockAtlas, (lo + vec2(0.44, 0.41) * edge) / atlas, 0.0).rgb) * 0.25;
    return mix(vec3(1.0), clamp(texel / max(mean, vec3(0.04)), 0.35, 1.9), 0.6);
}

// Farbe der getroffenen Seite samt Textur, negativ ohne Farbe
vec3 voxelColor(ivec3 v, vec3 n, vec3 hitPos) {
    int slot = n.y < -0.5 ? 0 : n.y > 0.5 ? 1 : 2;
    uint c = texelFetch(faceSampler, v + ivec3(0, slot * VOXEL_DIM.y, 0), 0).r;
    for (int k = 2; c == 0u && k >= 0; k--)
        c = texelFetch(faceSampler, v + ivec3(0, k * VOXEL_DIM.y, 0), 0).r;
    if (c == 0u) return vec3(-1.0);
    vec3 col = vec3(float((c >> 16) & 255u), float((c >> 8) & 255u), float(c & 255u)) / 255.0;
    uint where = texelFetch(faceSampler, v + ivec3(0, (slot + 3) * VOXEL_DIM.y, 0), 0).r;
    return col * faceDetail(where, n, clamp(hitPos - vec3(v), 0.0, 1.0));
}

// Strahl ab a (Voxel-Koordinaten) in Richtung dir, hoechstens reach Bloecke.
// true bei Treffer: Weglaenge, getroffener Block und Seite
bool voxelHit(vec3 a, vec3 dir, float reach, out float t, out ivec3 v, out vec3 n) {
    v = ivec3(floor(a));
    t = 0.0;
    n = vec3(0.0);
    ivec3 stp = ivec3(sign(dir));
    vec3 inv = 1.0 / max(abs(dir), vec3(1.0e-5));
    vec3 side = (vec3(stp) * (vec3(v) - a) + vec3(stp) * 0.5 + 0.5) * inv;
    for (int i = 0; i < 80; i++) {
        if (side.x < side.y && side.x < side.z) {
            t = side.x; side.x += inv.x; v.x += stp.x; n = vec3(-float(stp.x), 0.0, 0.0);
        } else if (side.y < side.z) {
            t = side.y; side.y += inv.y; v.y += stp.y; n = vec3(0.0, -float(stp.y), 0.0);
        } else {
            t = side.z; side.z += inv.z; v.z += stp.z; n = vec3(0.0, 0.0, -float(stp.z));
        }
        if (t > reach) return false;
        if (any(lessThan(v, ivec3(0))) || any(greaterThanEqual(v, VOXEL_DIM))) return false;
        uint code = texelFetch(voxelSampler, v, 0).r;
        int type = int((code >> 8) & 63u);
        // Laub: durch die Loecher der Textur geht der Strahl weiter, sonst
        // staende im Spiegel ein dunkler Klotz
        if ((code & VOX_POROUS) != 0u) {
            if (leafHole(v, n, a + dir * t)) continue;
            return true;
        }
        if (((code >> 16) & 31u) != 0u) continue; // durch Glas hindurch
        if ((code & VOX_SHAPE) != 0u) {
            if (rtShape(v, code, a, dir, inv, t, min(side.x, min(side.y, side.z)))) return true;
        } else if ((code & VOX_FULL) != 0u || (type > 0 && clustered(type))) {
            return true;
        }
    }
    return false;
}

// sieht der Punkt (relativ zur Kamera) Sonne bzw. Mond? 0 oder 1, ausserhalb
// der Schattenkarte 1
float sunSeen(vec3 player) {
    vec3 clip = (shadowProjection * (shadowModelView * vec4(player, 1.0))).xyz;
    float f = length(clip.xy) * 0.9 + 0.1;
    vec3 p = vec3(clip.xy / f, clip.z) * 0.5 + 0.5;
    if (p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0 || p.z > 1.0) return 1.0;
    float bias = (0.0012 * f * f + 0.0005) * 1.5;
    return step(p.z - bias, textureLod(shadowtex1, p.xy, 0.0).x);
}
