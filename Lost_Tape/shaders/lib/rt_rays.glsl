// LOST TAPE - Light Shafts der Lampen, im Bild berechnet: von jedem Pixel aus
// zur Lampe laufen und zaehlen, wie viel davon frei ist. Was vor der Lampe
// steht (Gitter, Tueren, Laub), schneidet Balken in den Schein. Weich, ohne
// Kaesten und guenstig. Braucht rt_common.glsl, colortex7, lampSampler,
// gbufferModelView, gbufferProjection.

#define RT_RAY_LIGHTS 3
#define RT_RAY_STEPS 14

// uv: Pixel, jitter: 0..1 je Pixel eines 4x4-Feldes, eye: Kamera in Voxel-Koordinaten
vec3 rtRays(vec2 uv, vec3 origin, float jitter) {
    float aspect = viewWidth / viewHeight;
    vec3 sum = vec3(0.0);
    float weight[RT_RAY_LIGHTS];
    vec4 spot[RT_RAY_LIGHTS]; // xy = Lampe im Bild, z = Abstand, w = Radius im Bild
    vec3 tone[RT_RAY_LIGHTS];
    for (int k = 0; k < RT_RAY_LIGHTS; k++) { weight[k] = 0.0; spot[k] = vec4(0.0); tone[k] = vec3(0.0); }

    int count = int(min(cells[NEAR_CELL].count, uint(CELL_CAP)));
    for (int i = 0; i < count; i++) {
        uint pk = cells[NEAR_CELL].light[i];
        int type = int(pk >> 24);
        vec3 lp = vec3(float(pk & 255u), float((pk >> 8) & 255u), float((pk >> 16) & 255u)) + 0.5;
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
        float w = near_ * near_ * (1.0 - smoothstep(24.0, 40.0, dist));
        for (int k = 0; k < RT_RAY_LIGHTS; k++) {
            if (w > weight[k]) {
                for (int m = RT_RAY_LIGHTS - 1; m > k; m--) {
                    weight[m] = weight[m - 1]; spot[m] = spot[m - 1]; tone[m] = tone[m - 1];
                }
                weight[k] = w; spot[k] = vec4(at, dist, radius); tone[k] = info.rgb;
                break;
            }
        }
    }

    for (int k = 0; k < RT_RAY_LIGHTS; k++) {
        if (weight[k] <= 0.002) break;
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
            // frei, wenn dort nichts VOR der Lampe steht (der Lampenblock zaehlt nicht)
            if (g.x >= 1.0 || length(g.gba) > spot[k].z - 0.9) open_ += 1.0;
        }
        open_ /= float(RT_RAY_STEPS);
        sum += tone[k] * open_ * open_ * open_ * weight[k];
    }
    return sum * 0.85;
}
