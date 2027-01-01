// LOST TAPE - Light Shafts der Lampen, im Bild berechnet: von jedem Pixel aus
// zur Lampe laufen und zaehlen, wie viel davon frei ist. Was vor der Lampe
// steht (Gitter, Tueren, Laub), schneidet Balken in den Schein. Weich, ohne
// Kaesten und guenstig. Braucht rt_common.glsl, colortex7, lampSampler,
// gbufferModelView, gbufferProjection.

#define RT_RAY_LIGHTS 3
#define RT_RAY_STEPS 14

#define RT_RAY_FULL 1.0 // so viel Schein zusammen, dann wird er gedeckelt

// uv: Pixel, jitter: 0..1 je Pixel eines 4x4-Feldes, eye: Kamera in Voxel-Koordinaten.
// ALLE Lampen zaehlen - nur die staerksten zu nehmen zeichnete Kreise, wo die
// Auswahl wechselt. Was vor ihnen steht, wird nur fuer die staerksten gesucht
vec3 rtRays(vec2 uv, vec3 origin, float jitter) {
    float aspect = viewWidth / viewHeight;
    // ein Platz mehr: der erste, der nicht mehr abgesucht wird
    float score[RT_RAY_LIGHTS + 1];
    vec4 spot[RT_RAY_LIGHTS + 1]; // xy = Lampe im Bild, z = Abstand, w = Radius im Bild
    vec3 part[RT_RAY_LIGHTS + 1]; // Schein, wenn nichts davor steht
    for (int k = 0; k <= RT_RAY_LIGHTS; k++) { score[k] = 0.0; spot[k] = vec4(0.0); part[k] = vec3(0.0); }
    vec3 all_ = vec3(0.0);

    vec4 own = texture2D(colortex7, uv);
    float ownDist = own.x >= 1.0 ? 1.0e6 : length(own.gba);

    int count = int(min(cells[NEAR_CELL].count, uint(CELL_CAP)));
    for (int i = 0; i < count; i++) {
        uint pk = cells[NEAR_CELL].light[i];
        int type = lightKind(pk);
        vec3 lp = lightPos(pk);
        if (type == 1 || type == 2 || type == 3 || type == 13) lp.y += 0.15;
        vec4 view = gbufferModelView * vec4(lp - origin, 1.0);
        if (view.z > -0.3) continue; // hinter der Kamera
        vec4 clip = gbufferProjection * view;
        vec2 at = clip.xy / clip.w * 0.5 + 0.5;
        float dist = length(view.xyz);
        vec4 info = lightInfo(type);
        if (type == LAMP_TYPE) {
            uint lamp = texelFetch(lampSampler, ivec3(floor(lp)), 0).r;
            info = vec4(float((lamp >> 16) & 255u), float((lamp >> 8) & 255u),
                        float(lamp & 255u), 0.0) / 255.0;
            info.a = 13.0;
        }
        // so gross erscheint der Schein im Bild (in Bildhoehen)
        float radius = min(info.a * 0.45 * gbufferProjection[1][1] * 0.5 / dist, 0.75);
        vec2 off = (uv - at) * vec2(aspect, 1.0);
        float near_ = 1.0 - length(off) / radius;
        if (near_ <= 0.0) continue;
        float w = near_ * near_ * near_ * (1.0 - smoothstep(24.0, 40.0, dist));
        // hinter einer Wand gibt es keinen Schein: an der Lampe selbst pruefen
        float shows = 0.0;
        for (int s = 0; s < 5; s++) {
            vec2 q = at + (s == 0 ? vec2(0.0)
                   : vec2(s < 3 ? 1.0 : -1.0, (s == 1 || s == 3) ? 1.0 : -1.0) * radius * 0.06);
            if (q.x < 0.0 || q.x > 1.0 || q.y < 0.0 || q.y > 1.0) { shows += 0.5; continue; }
            vec4 g = texture2D(colortex7, q);
            shows += g.x >= 1.0 ? 1.0 : smoothstep(dist - 1.5, dist - 0.8, length(g.gba));
        }
        w *= shows / 5.0;
#ifdef RT_FLICKER
        if (flame(type)) w *= 1.0 + 0.11 * flicker(lp);
#endif
        // auf einer Wand weit VOR der Lampe liegt kaum leuchtende Luft, sonst
        // malt der Schein eine runde Scheibe darauf
        float behind = smoothstep(dist - 3.0, dist - 0.3, ownDist);
        vec3 glow = info.rgb * w * mix(0.25, 1.0, behind);
        all_ += glow;

        float rank = dot(glow, vec3(0.333));
        for (int k = 0; k <= RT_RAY_LIGHTS; k++) {
            if (rank > score[k]) {
                for (int m = RT_RAY_LIGHTS; m > k; m--) {
                    score[m] = score[m - 1]; spot[m] = spot[m - 1]; part[m] = part[m - 1];
                }
                score[k] = rank; spot[k] = vec4(at, dist, radius); part[k] = glow;
                break;
            }
        }
    }

    float seen[RT_RAY_LIGHTS];
    float over[RT_RAY_LIGHTS]; // wie weit vor der ersten, die nicht abgesucht wird
    float seenSum = 0.0, overSum = 0.0;
    for (int k = 0; k < RT_RAY_LIGHTS; k++) {
        seen[k] = 1.0;
        over[k] = 0.0;
        if (score[k] <= 0.0) continue;
        // nur das Stueck um die Lampe absuchen: was dort steht (Gitter, Tuer,
        // Laub), schneidet Balken in den Schein. Der Boden weiter weg nicht
        vec2 to = uv - spot[k].xy;
        float far_ = length(to * vec2(aspect, 1.0));
        float zone = spot[k].w * 0.55;
        vec2 end = spot[k].xy + to * min(1.0, zone / max(far_, 0.0001));
        float open_ = 0.0;
        for (int i = 0; i < RT_RAY_STEPS; i++) {
            vec2 s = mix(spot[k].xy, end, (float(i) + jitter) / float(RT_RAY_STEPS));
            if (s.x < 0.0 || s.x > 1.0 || s.y < 0.0 || s.y > 1.0) { open_ += 0.5; continue; }
            vec4 g = texture2D(colortex7, s);
            // verdeckt, was VOR der Lampe steht (der Lampenblock zaehlt nicht).
            // Weich ueber gut 2 Bloecke: eine harte Grenze zeichnet Boegen an
            // Waende, die wie falsche Schatten aussehen
            open_ += g.x >= 1.0 ? 1.0 : smoothstep(spot[k].z - 2.8, spot[k].z - 0.4, length(g.gba));
        }
        open_ /= float(RT_RAY_STEPS);
        seen[k] = open_ * open_;
        over[k] = score[k] - score[RT_RAY_LIGHTS] + 0.001 * score[k];
        seenSum += over[k] * seen[k];
        overSum += over[k];
    }
    if (overSum <= 0.0) return vec3(0.0);

    float mean = seenSum / overSum;
    vec3 sum = all_ * mean;
    for (int k = 0; k < RT_RAY_LIGHTS; k++) {
        if (score[k] <= 0.0) continue;
        sum += part[k] * (seen[k] - mean) * clamp(over[k] / (0.25 * score[k]), 0.0, 1.0);
    }
    sum = max(sum, vec3(0.0));
    float total = dot(sum, vec3(0.333)) / RT_RAY_FULL;
    return sum / sqrt(1.0 + total * total);
}
