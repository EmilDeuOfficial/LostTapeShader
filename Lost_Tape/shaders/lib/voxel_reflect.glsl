// LOST TAPE - Spiegelungen ueber die Voxel-Karte: trifft auch Flaechen, die
// gerade nicht im Bild sind (Unter- und Oberseiten von Bloecken). Braucht
// rt_common.glsl, rt_trace.glsl, gbufferModelView, gbufferProjection,
// gbufferProjectionInverse, sunAngle.

uniform usampler3D faceSampler; // je Seite (unten, oben, Seite): Farbe, Textur-Lage
uniform sampler2D blockAtlas;

#define REFL_REACH 48.0

// Textur-Koordinate auf einer Blockseite, f = Stelle im Block
vec2 faceUv(vec3 n, vec3 f) {
    return n.y > 0.5 ? f.xz
         : n.y < -0.5 ? vec2(f.x, 1.0 - f.z)
         : n.z < -0.5 ? vec2(1.0 - f.x, 1.0 - f.y)
         : n.z > 0.5 ? vec2(f.x, 1.0 - f.y)
         : n.x < -0.5 ? vec2(f.z, 1.0 - f.y)
         : vec2(1.0 - f.z, 1.0 - f.y);
}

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

// Farbe der getroffenen Seite samt Textur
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

// beleuchtet wie im Bild: Himmelslicht plus die zwei staerksten Lampen
vec3 voxelLight(vec3 q, vec3 n, float sky) {
    float day = clamp(sin(sunAngle * 6.2831853) * 3.0, 0.0, 1.0);
    vec3 light = vec3(0.025) + sky * mix(vec3(0.05, 0.065, 0.09), vec3(0.75), day);
    if (any(lessThan(q, vec3(1.0))) || any(greaterThanEqual(q, vec3(VOXEL_DIM) - 1.0)))
        return light;
    int ci = cellIndex(ivec3(floor(q)) / CELL_SIZE);
    int count = int(min(cells[ci].count, uint(CELL_CAP)));
    uint best[2] = uint[2](0u, 0u);
    float bestW[2] = float[2](RT_LIGHT_MIN, RT_LIGHT_MIN);
    vec3 lp, col;
    float ndl;
    for (int i = 0; i < count; i++) {
        uint pk = cells[ci].light[i];
        if (!rtLight(pk, q, n, lp, col, ndl)) continue;
        float w = dot(col, vec3(0.333)) * ndl;
        if (w > bestW[0]) { best[1] = best[0]; bestW[1] = bestW[0]; best[0] = pk; bestW[0] = w; }
        else if (w > bestW[1]) { best[1] = pk; bestW[1] = w; }
    }
    for (int k = 0; k < 2; k++) {
        if (best[k] == 0u || !rtLight(best[k], q, n, lp, col, ndl)) continue;
        light += col * ndl * rtTrace(q, lp) * RT_STRENGTH;
    }
    return light;
}

// Strahl ab a (Voxel-Koordinaten) in Richtung dir. true bei Treffer:
// Weglaenge, getroffener Block und Seite
bool voxelHit(vec3 a, vec3 dir, out float t, out ivec3 v, out vec3 n) {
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
        if (t > REFL_REACH) return false;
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

// player: Flaechenpunkt relativ zur Kamera, nWorld/dir in Weltachsen.
// screen: fertiges Bild, depthMap: seine Tiefe. Liegt der Treffer sichtbar im
// Bild, zaehlt das Bild (volle Textur), sonst die Farbe aus der Karte.
// Rueckgabe: rgb = Farbe, a = Weglaenge (negativ = kein Treffer)
vec4 voxelReflection(vec3 player, vec3 nWorld, vec3 dir, float sky,
                     sampler2D screen, sampler2D depthMap) {
    vec3 a = player + fract(cameraPosition) + vec3(VOXEL_DIM / 2) + nWorld * 0.03;
    float t;
    ivec3 v;
    vec3 n;
    if (!voxelHit(a, dir, t, v, n)) return vec4(0.0, 0.0, 0.0, -1.0);

    vec3 hitPos = a + dir * t;
    vec3 rel = hitPos - vec3(VOXEL_DIM / 2) - fract(cameraPosition);
    vec3 view = (gbufferModelView * vec4(rel, 1.0)).xyz;
    if (view.z < -0.2) {
        vec2 uv = reflProject(view);
        if (uv.x > 0.0 && uv.x < 1.0 && uv.y > 0.0 && uv.y < 1.0) {
            float d = texture2D(depthMap, uv).x;
            if (d < 1.0 && d > 0.56 && distance(reflViewPos(uv, d), view) < 0.2 + 0.015 * t)
                return vec4(textureLod(screen, uv, 3.0).rgb, t);
        }
    }

    vec3 col = voxelColor(v, n, hitPos);
    if (col.r < 0.0) return vec4(0.0, 0.0, 0.0, -1.0);
    uint code = texelFetch(voxelSampler, v, 0).r;
    if (((code >> 8) & 63u) != 0u) return vec4(col * 1.1, t); // Lampen leuchten
    return vec4(col * voxelLight(hitPos + n * 0.03, n, sky), t);
}
