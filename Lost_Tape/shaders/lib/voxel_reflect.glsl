// LOST TAPE - Spiegelungen ueber die Voxel-Karte: trifft auch Flaechen, die
// gerade nicht im Bild sind (Unter- und Oberseiten von Bloecken). Braucht
// rt_common.glsl, rt_trace.glsl, gbufferModelView, gbufferProjection,
// gbufferProjectionInverse, sunAngle, rainStrength, fogColor, die
// Schattenkarte und shadowLightPosition.

#define REFL_REACH 48.0

#include "/lib/voxel_hit.glsl"

// beleuchtet wie im Bild: Himmelslicht plus die zwei staerksten Lampen
vec3 voxelLight(vec3 q, vec3 n, float sky) {
    float day = clamp(sin(sunAngle * 6.2831853) * 3.0, 0.0, 1.0);
    // Schatten der Sonne wie im Bild, nicht jede Seite gleich hell
    float lit = sunSeen(q - vec3(VOXEL_DIM / 2) - fract(cameraPosition));
    vec3 light = vec3(0.025) + sky * mix(0.45, 1.0, lit) * mix(vec3(0.05, 0.065, 0.09), vec3(0.75), day);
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
    if (!voxelHit(a, dir, REFL_REACH, t, v, n)) return vec4(0.0, 0.0, 0.0, -1.0);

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

// was ein Strahl sieht, der nichts trifft: der Himmel in Dunstfarbe, oben
// etwas dunkler
vec3 reflSky(vec3 dirW) {
    return fogColor * vec3(0.80, 0.85, 0.82) * mix(1.0, 0.72, clamp(dirW.y, 0.0, 1.0));
}

// Glitzern von Sonne bzw. Mond auf glatten Flaechen, nur wo sie hinscheinen
vec3 reflGlint(vec3 player, vec3 dirW, float sharp) {
    vec3 sunDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    float s = pow(max(dot(dirW, sunDir), 0.0), sharp);
    if (s < 0.002) return vec3(0.0);
    float h = sin(sunAngle * 6.2831853);
    vec3 col = vec3(1.00, 0.86, 0.62) * clamp(h * 4.0, 0.0, 1.0)
             + vec3(0.30, 0.38, 0.55) * clamp(-h * 4.0, 0.0, 1.0);
    return col * s * sunSeen(player) * (1.0 - rainStrength);
}
