// LOST TAPE - Spiegelungen: Strahl im Bildraum verfolgen (GLSL 1.20)
// Braucht gbufferProjection und gbufferProjectionInverse. Laeuft immer VOR
// den Partikeln (deferred2 bzw. gbuffers_water), sonst rechnen Partikel die
// Spiegelung der Flaeche dahinter mit ihrer eigenen Tiefe aus.

vec3 reflViewPos(vec2 uv, float d) {
    vec4 v = gbufferProjectionInverse * vec4(uv * 2.0 - 1.0, d * 2.0 - 1.0, 1.0);
    return v.xyz / v.w;
}

vec2 reflProject(vec3 p) {
    vec4 c = gbufferProjection * vec4(p, 1.0);
    return c.xy / c.w * 0.5 + 0.5;
}

// Sucht den Treffer des Spiegelstrahls r ab p in der Tiefe depthMap.
// Liefert xy = Bildposition, z = Weglaenge, w = 1 bei sauberem Treffer
vec4 traceReflection(sampler2D depthMap, vec3 p, vec3 r, float jitter) {
    vec3 pos = p;
    float stepLen = 0.08;
    float travel = 0.0;
    pos += r * stepLen * jitter; // versetzt die Stufen: keine Streifen
    for (int i = 0; i < 56; i++) {
        pos += r * stepLen;
        travel += stepLen;
        if (pos.z > -0.1) break;
        vec2 uv = reflProject(pos);
        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) break;
        float d = texture2D(depthMap, uv).x;
        float behind = reflViewPos(uv, d).z - pos.z;
        // d >= 0.56 haelt die Hand raus (sie liegt scheinbar vor der Kamera)
        if (d < 1.0 && d > 0.56 && behind > 0.0 && behind < stepLen * 1.3 + 0.1) {
            // Treffer nachschaerfen
            vec3 half_ = r * stepLen;
            for (int j = 0; j < 6; j++) {
                half_ *= 0.5;
                vec2 a = reflProject(pos);
                pos += (reflViewPos(a, texture2D(depthMap, a).x).z > pos.z) ? -half_ : half_;
            }
            vec2 hit = reflProject(pos);
            // nur echte Treffer: ein Strahl, der hinter etwas vorbeilaeuft,
            // zoege dessen Farbe sonst als Streifen ueber die Flaeche
            float miss = abs(reflViewPos(hit, texture2D(depthMap, hit).x).z - pos.z);
            if (miss < 0.04 + 0.01 * travel) return vec4(hit, travel, 1.0);
        }
        stepLen *= 1.09;
    }
    return vec4(0.0);
}

// zum Bildschirmrand hin ausblenden
float reflEdge(vec2 uv) {
    vec2 e = smoothstep(vec2(0.0), vec2(0.08), uv) * smoothstep(vec2(0.0), vec2(0.08), 1.0 - uv);
    return e.x * e.y;
}

// Spiegelbilder sind blasser als das Original
vec3 reflMute(vec3 c) {
    return mix(vec3(dot(c, vec3(0.299, 0.587, 0.114))), c, 0.55) * 0.92;
}

float reflFresnel(float f0, vec3 viewDir, vec3 normal) {
    return f0 + (1.0 - f0) * pow(1.0 - clamp(dot(-viewDir, normal), 0.0, 1.0), 5.0);
}
