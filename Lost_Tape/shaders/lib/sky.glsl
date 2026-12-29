// LOST TAPE - der neue Overworld-Himmel: eckige Wolken, Sterne, ein fahles
// Sternenband und ein Schimmer bei Sonnenauf- und -untergang. Er liegt ueber
// dem Dunst; am Horizont bleibt alles wie beim Gelaende, damit keine Kante
// entsteht. Braucht endHash und endNoise aus end.glsl.

#define OW_SKY // neuer Overworld-Himmel (aus = alter, leerer Himmel)

// Wolkendecke in einer Ebene ueber dem Spieler, in eckigen Feldern
float skyClouds(vec3 dir, float scale, vec2 wind, float cover) {
    vec2 p = dir.xz / (dir.y + 0.08) * scale + wind;
    vec2 cell = floor(p * 5.0) / 5.0;
    float n = endNoise(vec3(cell * 0.55, 1.0)) * 0.65
            + endNoise(vec3(cell * 1.7, 7.0)) * 0.25
            + endNoise(vec3(cell * 4.1, 3.0)) * 0.10;
    return smoothstep(cover, cover + 0.16, n);
}

vec3 overworldSky(vec3 col, vec3 dir, vec3 sunDir, float sunHeight, float rain, float t) {
    float up = smoothstep(0.03, 0.30, dir.y);
    float day = clamp(sunHeight * 4.0, 0.0, 1.0);
    float night = clamp(-sunHeight * 4.0, 0.0, 1.0);
    float dusk = clamp(1.0 - abs(sunHeight) * 3.0, 0.0, 1.0);
    float cover = 0.49 - 0.20 * rain;

    // zwei Lagen: eine tiefe schnelle und eine hohe langsame
    float low = skyClouds(dir, 2.1, vec2(t * 0.012, t * 0.004), cover) * up;
    float high = skyClouds(dir, 4.3, vec2(t * 0.005, -t * 0.007), cover + 0.06) * up;
    float cloud = max(low, high * 0.6);

    // ---------- Nacht: Sterne, im Sternenband dichter ----------
    if (night > 0.0) {
        vec3 cell = floor(dir * 170.0);
        float h = endHash(cell);
        float band = exp(-pow(dot(dir, normalize(vec3(0.55, 0.35, 0.76))) * 3.2, 2.0));
        if (h > 0.9935 - 0.006 * band) {
            float twinkle = 0.55 + 0.45 * sin(t * (0.7 + 3.0 * endHash(cell + 5.0)) + h * 800.0);
            vec3 tone = mix(vec3(0.75, 0.82, 1.00), vec3(1.00, 0.85, 0.70), endHash(cell + 9.0));
            col += tone * 0.40 * twinkle * night * up * (1.0 - cloud) * (1.0 - rain);
        }
    }

    // ---------- Wolken ----------
    float lum = dot(col, vec3(0.299, 0.587, 0.114));
    // tags schwere dunkle Unterseiten, nachts fast schwarze Schatten
    vec3 dark = col * mix(0.88, 0.55, rain);
    vec3 lit = col * 1.13 + 0.05 * day;
    vec3 cloudCol = mix(lit, dark, smoothstep(0.25, 0.85, low));
    cloudCol = mix(cloudCol, col * 0.92, night); // nachts keine hellen Flecken, sie verdecken nur Sterne
    col = mix(col, cloudCol, cloud * 0.85);

    // ---------- Daemmerung: warmer Schimmer auf der Sonnenseite ----------
    if (dusk > 0.0) {
        float toSun = max(dot(normalize(dir.xz + 1.0e-4), normalize(sunDir.xz + 1.0e-4)), 0.0);
        float band = smoothstep(0.02, 0.10, dir.y) * (1.0 - smoothstep(0.10, 0.55, dir.y));
        vec3 glow = vec3(0.42, 0.15, 0.07) * pow(toSun, 2.0) + vec3(0.10, 0.03, 0.09) * (1.0 - toSun);
        col += glow * band * dusk * (1.0 - rain) * (1.0 - cloud * 0.5);
    }
    return col;
}
