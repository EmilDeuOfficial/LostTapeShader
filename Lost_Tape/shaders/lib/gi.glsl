// LOST TAPE - indirektes Licht: je Pixel und Bild ein Strahl von der Flaeche
// in eine zufaellige Richtung. Was er trifft, wirft sein Sonnen- und
// Lampenlicht in seiner Farbe zurueck. deferred1 sammelt die Ergebnisse ueber
// Nachbarpixel und viele Bilder. Braucht voxel_hit.glsl, frameCounter,
// sunAngle, rainStrength, shadowLightPosition, gbufferModelViewInverse.

#define GI_REACH 20.0

// Farbe und Staerke der Sonne bzw. des Mondes fuer das zurueckgeworfene Licht
vec3 giSunColor() {
    float h = sin(sunAngle * 6.2831853);
    vec3 day = mix(vec3(1.00, 0.56, 0.30), vec3(0.95, 0.90, 0.78), smoothstep(0.08, 0.55, h));
    return (day * clamp(h * 4.0, 0.0, 1.0) + vec3(0.07, 0.09, 0.14) * clamp(-h * 4.0, 0.0, 1.0))
           * (1.0 - rainStrength * 0.8);
}

// Licht, das die getroffene Flaeche zurueckwirft
vec3 giSurface(ivec3 v, vec3 n, vec3 hitPos, float sunShare) {
    // Lampen selbst nicht: ihr direktes Licht ist schon gerechnet
    if (((texelFetch(voxelSampler, v, 0).r >> 8) & 63u) != 0u) return vec3(0.0);
    vec3 albedo = voxelColor(v, n, hitPos);
    if (albedo.r < 0.0) return vec3(0.0);

    vec3 q = hitPos + n * 0.03;
    vec3 light = vec3(0.0);

    if (sunShare > 0.0) {
        vec3 sunDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
        float ndl = max(dot(n, sunDir), 0.0);
        if (ndl > 0.0)
            light += giSunColor() * ndl * sunShare
                   * sunSeen(q - vec3(VOXEL_DIM / 2) - fract(cameraPosition));
    }

    if (all(greaterThanEqual(q, vec3(1.0))) && all(lessThan(q, vec3(VOXEL_DIM) - 1.0))) {
        int ci = cellIndex(ivec3(floor(q)) / CELL_SIZE);
        int count = int(min(cells[ci].count, uint(CELL_CAP)));
        uint best = 0u;
        float bestW = RT_LIGHT_MIN;
        vec3 lp, col;
        float ndl;
        for (int i = 0; i < count; i++) {
            uint pk = cells[ci].light[i];
            if (!rtLight(pk, q, n, lp, col, ndl)) continue;
            float w = dot(col, vec3(0.333)) * ndl;
            if (w > bestW) { best = pk; bestW = w; }
        }
        if (best != 0u && rtLight(best, q, n, lp, col, ndl))
            light += col * ndl * rtTrace(q, lp) * RT_STRENGTH;
    }
    return albedo * light;
}

// Rauschen je Pixel, das sich von Bild zu Bild aendert
float giNoise(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

// p: Flaechenpunkt in Voxel-Koordinaten (schon etwas abgehoben), n: Normale
// in Weltachsen, sky: Himmelslicht der Flaeche (in dichten Hoehlen kein
// Sonnenlicht, auch wenn die Schattenkarte dort Luecken hat), sun: gibt es
// in dieser Dimension eine Sonne?
vec3 giRay(vec3 p, vec3 n, float sky, bool sun) {
    if (any(lessThan(p, vec3(1.0))) || any(greaterThanEqual(p, vec3(VOXEL_DIM) - 1.0)))
        return vec3(0.0);
    vec2 px = gl_FragCoord.xy + 5.588238 * float(frameCounter % 64);
    float z = giNoise(px) * 2.0 - 1.0;
    float a = giNoise(px.yx + vec2(113.0, 17.0)) * 6.2831853;
    // Punkt auf der Kugel plus Normale: Richtungen nach Winkel gewichtet
    vec3 dir = normalize(n + vec3(sqrt(1.0 - z * z) * vec2(cos(a), sin(a)), z) * 0.999);

    float t;
    ivec3 v;
    vec3 hn;
    if (!voxelHit(p, dir, GI_REACH, t, v, hn)) return vec3(0.0);
    float share = sun ? smoothstep(0.0, 0.2, sky) : 0.0;
    return min(giSurface(v, hn, p + dir * t, share), vec3(1.5));
}
