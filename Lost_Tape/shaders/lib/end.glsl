// LOST TAPE - das End: eigener Himmel, schwarze Sonne und schwebende Funken

const vec3 END_EYE_DIR = vec3(0.34, 0.36, -0.87);    // ueber den Inseln
const vec3 END_LIGHT_DIR = vec3(0.35, 0.42, -0.84);  // fahles Licht auf die Inseln

float endHash(vec3 p) {
    p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
    p *= 17.0;
    return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float endNoise(vec3 x) {
    vec3 i = floor(x);
    vec3 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(mix(endHash(i + vec3(0, 0, 0)), endHash(i + vec3(1, 0, 0)), f.x),
                   mix(endHash(i + vec3(0, 1, 0)), endHash(i + vec3(1, 1, 0)), f.x), f.y),
               mix(mix(endHash(i + vec3(0, 0, 1)), endHash(i + vec3(1, 0, 1)), f.x),
                   mix(endHash(i + vec3(0, 1, 1)), endHash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

// der Dunst des End: dieselbe Farbe fuer den Himmel und den Nebel auf dem
// Gelaende, mit langsam ziehenden Schwaden - so gibt es keine Kante dazwischen
// deep: wie stark es nach unten ins Schwarze faellt - am Himmel fast ganz,
// auf den Inseln kaum, sonst liegt dort ein riesiger dunkler Schatten
vec3 endHaze(vec3 dir, float t, float deep) {
    float big = endNoise(dir * 3.0 + vec3(t * 0.020, 0.0, t * 0.013));
    float fine = endNoise(dir * 7.0 - vec3(0.0, t * 0.030, t * 0.011));
    vec3 haze = END_HAZE * (0.62 + 0.55 * big + 0.22 * fine);
    haze *= 1.0 - deep * smoothstep(0.03, 0.42, -dir.y);
    return haze;
}

// Schwaden in der Tiefe: nur am Himmel. Im Nebel auf den Tuermen sahen sie
// aus, als koennte man durch die Tuerme hindurchsehen
vec3 endWisps(vec3 dir, float t) {
    float wisp = smoothstep(0.48, 0.82, endNoise(vec3(dir.x * 4.0, dir.y * 13.0, dir.z * 4.0)
                                                 + vec3(t * 0.030, 0.0, t * 0.018)));
    return vec3(0.070, 0.050, 0.110) * wisp * smoothstep(0.02, 0.22, -dir.y)
         * (1.0 - smoothstep(0.55, 0.95, -dir.y));
}

// eye: auf Gelaende im Nebel ohne Auge, sonst schiene es durch die Inseln
vec3 endSky(vec3 dir, float t, bool eye) {
    vec3 col = endHaze(dir, t, 0.96) + endWisps(dir, t);
    float away = smoothstep(0.06, 0.55, abs(dir.y)); // 0 am Horizont
    col *= 1.0 - 0.28 * away;
    // Pixelkorn auf einer Kugel: rundum gleich, ohne Wuerfelkanten
    float grain = endHash(floor(dir * 95.0));
    col *= 1.0 + (grain - 0.5) * 0.55 * away;
    // selten ein hellerer Pixel, der ganz langsam flimmert
    if (grain > 0.996 && dir.y > 0.0) col += vec3(0.07, 0.055, 0.10) * away * (0.6 + 0.4 * sin(t * 0.8 + grain * 4000.0));

#ifdef END_EYE
    // ein grosses Enderauge ueber den Inseln, als Pixelbild
    vec3 e = normalize(END_EYE_DIR);
    vec3 right = normalize(cross(e, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, e);
    float c = dot(dir, e);
    if (eye && c > 0.8) {
        const float P = 0.017; // Kantenlaenge eines "Pixels", 16 Pixel breit
        vec2 q = floor(vec2(dot(dir, right), dot(dir, up)) / c / P) + 0.5; // -7.5..7.5
        float r = length(q);
        // ein schwacher violetter Saum, damit es im Dunst sitzt
        col += vec3(0.075, 0.035, 0.125) * exp(-max(r - 7.5, 0.0) * 0.55) * step(7.5, r);
        if (r <= 7.6) {
            vec3 eyeCol = vec3(0.085, 0.040, 0.135);                  // Rand
            if (r <= 6.4) eyeCol = vec3(0.200, 0.095, 0.320);         // Augapfel
            if (r <= 4.6) eyeCol = vec3(0.390, 0.180, 0.600);         // Iris
            if (r <= 2.9) eyeCol = vec3(0.620, 0.360, 0.850);         // heller Kern
            if (abs(q.x) < 1.0 && abs(q.y) < 4.5) eyeCol = vec3(0.008, 0.002, 0.012); // Schlitz
            if (abs(q.x) < 2.0 && abs(q.y) < 2.0) eyeCol = vec3(0.008, 0.002, 0.012);
            if (q.x > -3.0 && q.x < -1.0 && q.y > 1.0 && q.y < 3.0) eyeCol = vec3(0.88, 0.76, 0.98); // Glanz
            // alle paar Sekunden blinzelt es: das Lid schliesst von oben und unten
            float phase = fract(t / 9.0);
            float shut = smoothstep(0.955, 0.970, phase) * (1.0 - smoothstep(0.980, 0.995, phase));
            if (abs(q.y) > 8.0 * (1.0 - shut)) eyeCol = vec3(0.050, 0.022, 0.080);
            col = mix(eyeCol, col, 0.12);
        }
    }
#endif
    return col;
}

// schwebende Funken: DDA durch ein Weltraster, das langsam nach oben treibt
vec3 endMotes(vec3 cam, vec3 dir, float maxDist, float t) {
    vec3 drift = vec3(sin(t * 0.07) * 1.5, t * 0.16, cos(t * 0.05) * 1.5);
    vec3 ro = cam - drift;
    vec3 cell = floor(ro);
    vec3 stp = sign(dir);
    vec3 delta = 1.0 / max(abs(dir), vec3(1.0e-4));
    vec3 side = (stp * (cell - ro) + stp * 0.5 + 0.5) * delta;
    vec3 sum = vec3(0.0);
    for (int i = 0; i < 24; i++) {
        float h = endHash(mod(cell, 289.0));
        if (h > 0.965) {
            vec3 rel = cell + 0.3 + 0.4 * vec3(endHash(cell.yzx + 1.0), endHash(cell.zxy + 2.0), endHash(cell + 3.0)) - ro;
            float along = dot(rel, dir);
            if (along > 3.0 && along < maxDist) {
                vec3 d = abs(rel - dir * along);
                float off = max(d.x, max(d.y, d.z)); // eckig wie Vanilla-Partikel
                float blink = 0.55 + 0.45 * sin(t * 1.7 + h * 700.0);
                sum += vec3(0.32, 0.17, 0.46) * step(off, 0.017)
                     * blink * (1.0 - smoothstep(9.0, 16.0, along));
            }
        }
        if (side.x < side.y && side.x < side.z) { side.x += delta.x; cell.x += stp.x; }
        else if (side.y < side.z)               { side.y += delta.y; cell.y += stp.y; }
        else                                    { side.z += delta.z; cell.z += stp.z; }
    }
    return sum;
}
