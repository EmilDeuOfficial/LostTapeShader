// LOST TAPE - Raytracing: von jeder Flaeche Strahlen zu den Lichtquellen

uniform usampler3D voxelSampler;
uniform usampler3D shapeSampler;
uniform usampler3D lampSampler;
uniform usampler3D faceSampler; // je Seite (unten, oben, Seite): Farbe, Textur-Lage
uniform sampler2D blockAtlas;

// jedes Licht, das merklich beitraegt, bekommt einen eigenen Strahl: geschaetzte
// Lichter schienen durch Waende. Ein Strahl gegen eine Wand endet frueh
// so viele Lampen bekommen je Pixel einen eigenen Schattenstrahl (RT_LIGHT_COUNT)
#define RT_LIGHT_MIN 0.006

// Textur-Koordinate auf einer Blockseite, f = Stelle im Block
vec2 faceUv(vec3 n, vec3 f) {
    return n.y > 0.5 ? f.xz
         : n.y < -0.5 ? vec2(f.x, 1.0 - f.z)
         : n.z < -0.5 ? vec2(1.0 - f.x, 1.0 - f.y)
         : n.z > 0.5 ? vec2(f.x, 1.0 - f.y)
         : n.x < -0.5 ? vec2(f.z, 1.0 - f.y)
         : vec2(1.0 - f.z, 1.0 - f.y);
}

// so nah am Startpunkt darf die eigene Flaeche noch im Weg liegen. Auf geraden
// Flaechen reicht fast nichts (Schatten setzen direkt am Fuss an), schraege
// Formen brauchen mehr, sonst beschatten sie sich selbst
float rtSelf = 0.15;

// trifft der Strahl die Form eines Blocks? DDA durch seine 8x8x8 Teilwuerfel
// zwischen den Strahl-Parametern t0 (Eintritt) und t1 (Austritt)
bool rtShape(ivec3 v, uint code, vec3 a, vec3 dir, vec3 inv, float t0, float t1) {
    // Teilwuerfel, in denen der Strahl schon startet, gehoeren zur eigenen
    // Flaeche. Sobald er einmal im Freien war, zaehlt alles
    bool own = t0 < rtSelf;
    if (t0 >= t1) return false;
    vec3 q = (a + dir * t0 - vec3(v)) * 8.0;
    ivec3 c = clamp(ivec3(floor(q)), ivec3(0), ivec3(7));
    ivec3 stp = ivec3(sign(dir));
    vec3 delta = inv / 8.0;
    vec3 side = t0 + (vec3(stp) * (vec3(c) - q) + vec3(stp) * 0.5 + 0.5) * delta;

    float entry = t0;
    for (int i = 0; i < 24; i++) {
        // ganze Blockseiten liegen nicht in shapeImg, nur als Bit im Code
        bool hit = false;
        for (int k = 0; k < 3; k++) {
            if (c[k] == 0 && (code & faceBit(k, false)) != 0u) hit = true;
            if (c[k] == 7 && (code & faceBit(k, true)) != 0u) hit = true;
        }
        ivec3 s = (v - SHAPE_MIN) * 8 + c;
        uint bits = texelFetch(shapeSampler, ivec3(s.x >> 5, s.y, s.z), 0).r;
        if ((bits & (1u << (s.x & 31))) != 0u) hit = true;
        if (!hit) own = false;
        else if (!own || entry >= rtSelf) return true;

        float t;
        if (side.x < side.y && side.x < side.z) { t = side.x; side.x += delta.x; c.x += stp.x; }
        else if (side.y < side.z)               { t = side.y; side.y += delta.y; c.y += stp.y; }
        else                                    { t = side.z; side.z += delta.z; c.z += stp.z; }
        if (t >= t1 || any(lessThan(c, ivec3(0))) || any(greaterThan(c, ivec3(7)))) break;
        entry = t;
    }
    return false;
}

// Laub und Haengepflanzen: wo die Textur ein Loch hat, geht das Licht ganz
// durch, sonst nur zum Teil - so fallen echte Blattmuster auf den Boden
#define RT_LEAF_PASS 0.55

// Durchlass an der Blockseite, durch die der Punkt q liegt; -1 ohne Textur
float leafSide(ivec3 v, vec3 q) {
    vec3 f = clamp(q - vec3(v), 0.0, 1.0);
    vec3 d = abs(f - 0.5);
    vec3 n = d.x >= d.y && d.x >= d.z ? vec3(sign(f.x - 0.5), 0.0, 0.0)
           : d.y >= d.z ? vec3(0.0, sign(f.y - 0.5), 0.0) : vec3(0.0, 0.0, sign(f.z - 0.5));
    int slot = n.y < -0.5 ? 0 : n.y > 0.5 ? 1 : 2;
    uint where = texelFetch(faceSampler, v + ivec3(0, (slot + 3) * VOXEL_DIM.y, 0), 0).r;
    if (where == 0u) return -1.0;
    vec2 lo = vec2(float(where & 16383u), float((where >> 14) & 16383u));
    vec2 uv = clamp(faceUv(n, f), 0.02, 0.98);
    vec2 at = (lo + uv * exp2(float(where >> 28))) / vec2(textureSize(blockAtlas, 0));
    return textureLod(blockAtlas, at, 0.0).a < 0.5 ? 1.0 : RT_LEAF_PASS;
}

// Ein- und Austrittsseite: zwei Lagen Blaetter hintereinander
float leafLight(ivec3 v, vec3 a, vec3 dir, float t0, float t1) {
    float front = leafSide(v, a + dir * t0);
    if (front < 0.0) return RT_LEAF_PASS; // Haengepflanze ohne ganze Seite
    float back = leafSide(v, a + dir * t1);
    return back < 0.0 ? front : front * back;
}

#ifdef RT_PLAYER
#include "/lib/rt_player.glsl"

// trifft die Strecke a..b die eigene Figur? Erst der Kasten um sie, dann die
// Dreiecke
bool rtPlayer(vec3 a, vec3 b) {
    if (playerReady == 0u) return false;
    // weiter weg lohnt der genaue Schatten nicht (spart sehr viel)
    if (distance(a, (playerLo.xyz + playerHi.xyz) * 0.5) > 10.0) return false;
    vec3 d = b - a;
    // eine Fackel, in der man steht, wird nicht verdeckt
    if (all(greaterThan(b, playerLo.xyz)) && all(lessThan(b, playerHi.xyz))) return false;
    vec3 inv = 1.0 / mix(d, vec3(1.0e-6), lessThan(abs(d), vec3(1.0e-6)));
    vec3 t0 = (playerLo.xyz - a) * inv;
    vec3 t1 = (playerHi.xyz - a) * inv;
    vec3 near_ = min(t0, t1), far_ = max(t0, t1);
    float enter = max(max(near_.x, near_.y), near_.z);
    float leave = min(min(far_.x, far_.y), far_.z);
    if (leave < max(enter, 0.0) || enter > 1.0) return false;

    float skip = 0.05 / max(length(d), 0.001); // nicht die eigene Haut
    for (uint i = 0u; i < playerReady; i++) {
        vec3 p0 = readyVerts[i * 3u].xyz;
        vec3 e1 = readyVerts[i * 3u + 1u].xyz - p0;
        vec3 e2 = readyVerts[i * 3u + 2u].xyz - p0;
        vec3 h = cross(d, e2);
        float det = dot(e1, h);
        if (abs(det) < 1.0e-8) continue;
        vec3 s = a - p0;
        float u = dot(s, h) / det;
        if (u < 0.0 || u > 1.0) continue;
        vec3 q = cross(s, e1);
        float v = dot(d, q) / det;
        if (v < 0.0 || u + v > 1.0) continue;
        float t = dot(e2, q) / det;
        if (t > skip && t < 1.0) return true;
    }
    return false;
}
#endif

// Durchlass auf dem Weg von a nach b (Voxel-Koordinaten), DDA ueber alle
// Bloecke dazwischen. 0 = verdeckt, sonst die Farbe durch Buntglas.
vec3 rtTrace(vec3 a, vec3 b) {
    vec3 d = b - a;
    float len = length(d);
    if (len < 0.001) return vec3(1.0);
#ifdef RT_PLAYER
    if (rtPlayer(a, b)) return vec3(0.0);
#endif
    vec3 dir = d / len;

    ivec3 v = ivec3(floor(a));
    ivec3 target = ivec3(floor(b));
    ivec3 stp = ivec3(sign(dir));
    vec3 inv = 1.0 / max(abs(dir), vec3(1.0e-5));
    vec3 side = (vec3(stp) * (vec3(v) - a) + vec3(stp) * 0.5 + 0.5) * inv;
    vec3 tint = vec3(1.0);

    // im Startblock zaehlt nur eine eigene Form (obere auf unterer Treppenstufe)
    if (all(greaterThanEqual(v, ivec3(0))) && all(lessThan(v, VOXEL_DIM))) {
        uint first = texelFetch(voxelSampler, v, 0).r;
        if ((first & VOX_SHAPE) != 0u && v != target
            && rtShape(v, first, a, dir, inv, 0.0, min(min(side.x, min(side.y, side.z)), len))) {
            int pane = int((first >> 16) & 31u);
            if (pane > 0) tint *= glassTint(pane - 1);
            else if ((first & VOX_POROUS) == 0u) return vec3(0.0);
            else tint *= RT_LEAF_PASS; // geformte Haengepflanze
        }
    }
    for (int i = 0; i < 48; i++) {
        float t;
        if (side.x < side.y && side.x < side.z) { t = side.x; side.x += inv.x; v.x += stp.x; }
        else if (side.y < side.z)               { t = side.y; side.y += inv.y; v.y += stp.y; }
        else                                    { t = side.z; side.z += inv.z; v.z += stp.z; }
        if (t >= len || v == target) break;
        if (any(lessThan(v, ivec3(0))) || any(greaterThanEqual(v, VOXEL_DIM))) break;
        uint code = texelFetch(voxelSampler, v, 0).r;
        bool shaped = (code & VOX_SHAPE) != 0u;
        bool blocked = shaped
                     ? rtShape(v, code, a, dir, inv, t, min(min(side.x, min(side.y, side.z)), len))
                     : (code & VOX_FULL) != 0u;
        int glass = int((code >> 16) & 31u);
        if (glass > 0) {
            // Glas faerbt nur; eine Scheibe nur, wenn der Strahl sie trifft
            if (!shaped || blocked) tint *= glassTint(glass - 1);
        } else if (blocked) {
            if ((code & VOX_POROUS) == 0u) return vec3(0.0);
            tint *= leafLight(v, a, dir, t, min(min(side.x, min(side.y, side.z)), len));
        }
    }
    return tint;
}

// weiche Schatten: die Lichtquelle ist eine Scheibe. Jedes Pixel eines
// 4x4-Feldes (slot 0..15) zielt auf andere Punkte darauf, deferred1 mittelt
// das Feld - zusammen 16 * RT_SOFT Strahlen ohne Stufen und ohne Rauschen
// Flammen und Staebe sind klein und werfen scharfe Schatten, leuchtende
// Bloecke sind gross und werfen weiche
float sourceRadius(int type) {
    bool small = type == 1 || type == 2 || type == 3 || type == 6 || type == 9
              || type == 13 || type == 14 || type == 15;
    return min((small ? 0.20 : 0.42) * RT_SOFTNESS, 0.48);
}

vec3 rtShadow(vec3 p, vec3 lp, float radius, int slot) {
    vec3 dir = normalize(lp - p);
    vec3 u = normalize(cross(dir, abs(dir.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
    vec3 w = cross(dir, u);
    vec3 sum = vec3(0.0);
    for (int i = 0; i < RT_SOFT; i++) {
        int s = slot + 16 * i;
        float rad = radius * sqrt((float(s) + 0.5) / float(16 * RT_SOFT));
        float ang = float(s) * 2.39996;
        sum += rtTrace(p, lp + (u * cos(ang) + w * sin(ang)) * rad);
    }
    return sum / float(RT_SOFT);
}

// Ersatzlicht (aus der Lightmap) ausserhalb der Voxel-Karte
vec3 rtFallback(float blockL) {
    return vec3(1.00, 0.70, 0.45) * pow(blockL, 2.2) * 1.3;
}

// Flackern: -1..1, je Flamme eigene Phase, an die Welt gebunden
#ifdef RT_FLICKER
float flicker(vec3 lp) {
    vec3 world = floor(lp + mod(floor(cameraPosition), vec3(1024.0)));
    float h = fract(sin(dot(world, vec3(12.9898, 78.233, 37.719))) * 43758.5453) * 6.2832;
    float t = frameTimeCounter;
    return 0.5 * sin(t * 6.1 + h) + 0.3 * sin(t * 11.3 + h * 2.7) + 0.2 * sin(t * 19.7 + h * 4.3);
}
#endif

// ein Listen-Eintrag am Punkt p: Position, Farbe und Winkel zur Flaeche
bool rtLight(uint pk, vec3 p, vec3 n, out vec3 lp, out vec3 col, out float ndl) {
    int type = lightKind(pk);
    lp = lightPos(pk);
    if (type == 1 || type == 2 || type == 3 || type == 13) lp.y += 0.15;
    vec4 info = lightInfo(type);
    if (type == LAMP_TYPE) {
        uint lamp = texelFetch(lampSampler, ivec3(floor(lp)), 0).r;
        info = vec4(float((lamp >> 16) & 255u), float((lamp >> 8) & 255u),
                    float(lamp & 255u), float(lamp >> 24) * 255.0) / 255.0;
    }
    vec3 toL = lp - p;
    float dist = length(toL);
    col = vec3(0.0);
    ndl = 0.0;
    if (dist >= info.a) return false;
    float fall = 1.0 - dist / info.a;
    col = info.rgb * (2.0 * fall * fall);
    if (clustered(type)) col *= 1.6;
    ndl = clamp((dot(n, toL / max(dist, 0.001)) + 0.15) / 1.15, 0.0, 1.0);
#ifdef RT_FLICKER
    if (flame(type)) {
        float f = flicker(lp);
        col *= 1.0 + 0.11 * f;
        // die Flamme tanzt: die Schatten bewegen sich leicht mit
        lp += 0.05 * vec3(flicker(lp + 7.0), 0.6 * f, flicker(lp + 13.0));
    }
#endif
    return true;
}

// p: Flaechenpunkt in Voxel-Koordinaten, n: Normale, r: Spiegelrichtung,
// blockL: Vanilla-Blocklicht 0..1, spec: Glanzlichter der Lichtquellen
vec3 rtLighting(vec3 p, vec3 n, vec3 r, float blockL, int slot, out vec3 spec) {
    spec = vec3(0.0);
    vec3 dim = vec3(VOXEL_DIM);
    if (any(lessThan(p, vec3(1.0))) || any(greaterThanEqual(p, dim - 1.0)))
        return rtFallback(blockL);

    int ci = cellIndex(ivec3(floor(p)) / CELL_SIZE);
    int count = int(min(cells[ci].count, uint(CELL_CAP)));
    // keine bekannte Lichtquelle, aber Blocklicht (z. B. aus Mods)
    if (count == 0) return rtFallback(blockL);

    // ein Platz mehr: die erste Lampe ohne Strahl
    uint bestPk[RT_LIGHT_COUNT + 1];
    float bestW[RT_LIGHT_COUNT + 1];
    for (int k = 0; k <= RT_LIGHT_COUNT; k++) { bestPk[k] = 0u; bestW[k] = 0.0; }
    vec3 bounce = vec3(0.0);
    vec3 all_ = vec3(0.0);

    // die staerksten Lichter suchen
    vec3 lp, col;
    float ndl;
    for (int i = 0; i < count; i++) {
        uint pk = cells[ci].light[i];
        if (!rtLight(pk, p, n, lp, col, ndl)) continue;
        bounce += col;
        all_ += col * ndl;
        float w = dot(col, vec3(0.333)) * ndl;
        // in die Rangliste einsortieren
        for (int k = 0; k <= RT_LIGHT_COUNT; k++) {
            if (w > bestW[k]) {
                for (int m = RT_LIGHT_COUNT; m > k; m--) {
                    bestPk[m] = bestPk[m - 1];
                    bestW[m] = bestW[m - 1];
                }
                bestPk[k] = pk; bestW[k] = w;
                break;
            }
        }
    }

    // gerade Flaeche oder schraege Form? (siehe rtSelf)
    rtSelf = max(abs(n.x), max(abs(n.y), abs(n.z))) > 0.99 ? 0.03 : 0.15;

    vec3 part[RT_LIGHT_COUNT]; // Licht ohne Schatten
    vec3 seen[RT_LIGHT_COUNT];
    float over[RT_LIGHT_COUNT]; // wie weit vor der ersten ohne Strahl
    vec3 seenSum = vec3(0.0);
    float overSum = 0.0;
    vec3 shown = vec3(0.0); // Farbe der sichtbaren Lichter, fuer das indirekte
    int used = 0;
    for (int k = 0; k < RT_LIGHT_COUNT; k++) {
        if (bestW[k] <= RT_LIGHT_MIN) break;
        rtLight(bestPk[k], p, n, lp, col, ndl);
        vec3 vis = rtShadow(p, lp, sourceRadius(lightKind(bestPk[k])), slot);
        part[k] = col * ndl;
        seen[k] = vis;
        over[k] = bestW[k] - bestW[RT_LIGHT_COUNT] + 0.001 * bestW[k];
        seenSum += over[k] * vis;
        overSum += over[k];
        shown += col * vis;
        used++;
        float sh = max(dot(r, normalize(lp - p)), 0.0);
        spec += col * vis * pow(sh, 120.0);
    }

    // die uebrigen Lampen sind so sichtbar wie die verfolgten im Mittel. Eine
    // Lampe, die gerade erst in die Auswahl kommt, zaehlt noch wie der Rest:
    // sonst zeichnet der Wechsel Kanten auf den Boden
    vec3 mean = overSum > 0.0 ? seenSum / overSum : vec3(0.0);
    vec3 diffuse = all_ * mean;
    for (int k = 0; k < used; k++)
        diffuse += part[k] * (seen[k] - mean) * clamp(over[k] / (0.25 * bestW[k]), 0.0, 1.0);
    diffuse = max(diffuse, vec3(0.0));

    // indirektes Licht: folgt dem Vanilla-Blocklicht, das selbst um Waende
    // herum abnimmt - Schatten werden dunkel, aber nicht schwarz. Die Farbe
    // ist die Mischung der sichtbaren Lichter: eine blaue Lampe hinter der
    // Wand darf den Raum nicht faerben
    bounce = shown + bounce * 0.02;
    vec3 hue = bounce / max(max(bounce.r, max(bounce.g, bounce.b)), 0.001);
#ifdef RT_GI
    diffuse += hue * (0.45 * pow(blockL, 1.4)); // den Rest liefert gi.glsl
#else
    diffuse += hue * (0.60 * pow(blockL, 1.4));
#endif

    // zum Rand der Karte hin weich auf das Ersatzlicht ueberblenden
    vec3 edge = min(p, dim - p);
    float inside = clamp((min(edge.x, min(edge.y * 2.0, edge.z)) - 4.0) / 12.0, 0.0, 1.0);
    return mix(rtFallback(blockL), diffuse, inside);
}
