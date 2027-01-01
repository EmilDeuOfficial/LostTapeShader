#version 430 compatibility

// LOST TAPE - schreibt jeden Block in die Voxel-Karte, Geometrie bleibt gleich.
// Die Form kommt direkt aus den Dreiecken des Blockmodells: Stufen, Treppen,
// Zaeune, Tueren und Bloecke aus Mods werfen so ohne Block-Liste Schatten.

#include "/lib/rt_config.glsl"

layout(triangles) in;
layout(triangle_strip, max_vertices = 3) out;

in vec2 vTexcoord[];
in vec4 vColor[];
in vec3 vPos[];
in vec3 vCenter[];
in vec3 vNormal[];
in vec3 vMid[];
in float vEmit[];
in float vId[];

out vec2 texcoord;
out vec4 glcolor;

#ifdef RT_ACTIVE
uniform sampler2D gtexture;
uniform int renderStage;
uniform vec3 cameraPosition;
uniform vec3 eyePosition;
uniform int entityId;

layout(r32ui) uniform uimage3D voxelImg;
layout(r32ui) uniform uimage3D shapeImg;
layout(r32ui) uniform uimage3D lampImg;
layout(r32ui) uniform uimage3D faceImg;

#include "/lib/rt_voxel.glsl"

vec2 uvAt(float s, float t) {
    return vTexcoord[0] + (vTexcoord[1] - vTexcoord[0]) * s + (vTexcoord[2] - vTexcoord[0]) * t;
}

float solidAlpha = 0.5; // Buntglas ist halb durchsichtig und zaehlt trotzdem

bool solidTexel(vec2 uv) {
    return textureLod(gtexture, uv, 0.0).a >= solidAlpha;
}

void setCell(ivec3 s) {
    imageAtomicOr(shapeImg, ivec3(s.x >> 5, s.y, s.z), 1u << (s.x & 31));
}

// Farbe eines Mod-Lichts aus seiner Textur: die hellen Texel zaehlen
void storeLamp(ivec3 p) {
    vec3 sum = vec3(0.0);
    float total = 0.0;
    for (int i = 0; i < 4; i++)
    for (int j = 0; j < 4 - i; j++) {
        vec4 tx = textureLod(gtexture, uvAt((float(i) + 0.33) / 4.0, (float(j) + 0.33) / 4.0), 0.0);
        vec3 col = tx.rgb * vColor[0].rgb;
        float luma = dot(col, vec3(0.299, 0.587, 0.114));
        float w = tx.a * (luma * luma * luma + 0.001);
        sum += col * w;
        total += w;
    }
    if (total <= 0.0) return;
    vec3 col = sum / total;
    float grey = dot(col, vec3(0.333));
    col = clamp(mix(vec3(grey), col, 1.6), 0.0, 1.0);
    col /= max(max(col.r, max(col.g, col.b)), 0.05);
    uvec3 c = uvec3(col * 255.0 + 0.5);
    uint level = uint(clamp(vEmit[0] + 0.5, 0.0, 15.0));
    imageAtomicMax(lampImg, p, (level << 24) | (c.r << 16) | (c.g << 8) | c.b);
}

// mittlere Farbe und Kontrast einer Blockseite fuer die Spiegelungen
void storeFace(ivec3 p, vec3 n) {
    vec3 sum = vec3(0.0);
    float total = 0.0, lo = 1.0, hi = 0.0;
    for (int i = 0; i < 4; i++) {
        vec2 w = i == 0 ? vec2(0.12, 0.19) : i == 1 ? vec2(0.62, 0.22)
               : i == 2 ? vec2(0.21, 0.66) : vec2(0.44, 0.41);
        vec4 tx = textureLod(gtexture, uvAt(w.x, w.y), 0.0);
        float luma = dot(tx.rgb, vec3(0.299, 0.587, 0.114));
        sum += tx.rgb * tx.a;
        total += tx.a;
        if (tx.a > 0.5) { lo = min(lo, luma); hi = max(hi, luma); }
    }
    if (total <= 0.0) return;
    uvec3 c = uvec3(clamp(sum / total * vColor[0].rgb, 0.0, 1.0) * 255.0 + 0.5);
    uint contrast = uint(clamp(hi - lo, 0.0, 1.0) * 15.0 + 0.5);
    int slot = n.y < -0.5 ? 0 : n.y > 0.5 ? 1 : 2;
    imageAtomicMax(faceImg, p + ivec3(0, slot * VOXEL_DIM.y, 0),
                   (contrast << 24) | (c.r << 16) | (c.g << 8) | c.b);

    // ganze Blockseite: auch merken, wo ihre Textur liegt (x, y, Kantenlaenge)
    vec3 an = abs(n);
    int axis = an.x > 0.99 ? 0 : an.y > 0.99 ? 1 : an.z > 0.99 ? 2 : -1;
    if (axis < 0) return;
    vec3 span = max(vPos[0], max(vPos[1], vPos[2])) - min(vPos[0], min(vPos[1], vPos[2]));
    span[axis] = 1.0;
    if (any(lessThan(span, vec3(0.99)))) return;
    vec2 atlas = vec2(textureSize(gtexture, 0));
    vec2 uvLo = min(vTexcoord[0], min(vTexcoord[1], vTexcoord[2])) * atlas;
    vec2 uvHi = max(vTexcoord[0], max(vTexcoord[1], vTexcoord[2])) * atlas;
    float edge = max(uvHi.x - uvLo.x, uvHi.y - uvLo.y);
    if (edge < 1.0) return;
    uvec2 at = uvec2(uvLo + 0.5);
    imageAtomicMax(faceImg, p + ivec3(0, (slot + 3) * VOXEL_DIM.y, 0),
                   (uint(log2(edge) + 0.5) << 28) | ((at.y & 16383u) << 14) | (at.x & 16383u));
}

// ein Abtastpunkt etwa alle 1,5 Pixel, mehr bringt bei 2-Pixel-Zellen nichts
int sampleSteps(vec3 a, vec3 b, vec3 c) {
    float edge = max(length(b - a), max(length(c - a), length(c - b)));
    return clamp(int(ceil(edge * 10.0)), 2, 10);
}

// schraege Flaechen (Ketten, Tropfstein, Haengemoos, Amethyst, Pflanzen):
// Punkte auf dem Dreieck abtasten, die Textur schneidet die Loecher aus
void slanted(ivec3 p, vec3 a, vec3 b, vec3 c, vec3 n) {
    if (!inShapeRange(p)) return;
    bool hit = false;
    ivec3 lastCell = ivec3(-1);
    int steps = sampleSteps(a, b, c);
    for (int i = 0; i <= steps; i++)
    for (int j = 0; j <= steps - i; j++) {
        float s = float(i) / float(steps), t = float(j) / float(steps);
        if (!solidTexel(uvAt(s * 0.98 + 0.005, t * 0.98 + 0.005))) continue;
        vec3 q = a + (b - a) * s + (c - a) * t - n / 32.0;
        if (any(lessThan(q, vec3(0.0))) || any(greaterThan(q, vec3(1.0)))) continue;
        ivec3 cell = (p - SHAPE_MIN) * 8 + clamp(ivec3(floor(q * 8.0)), ivec3(0), ivec3(7));
        // gleiche Zelle nicht zweimal schreiben: viele Schreiber auf einer
        // Stelle bremsen die Grafikkarte stark
        if (cell != lastCell) setCell(cell);
        lastCell = cell;
        hit = true;
    }
    if (hit) imageAtomicOr(voxelImg, p, VOX_SHAPE);
}

#include "/lib/rt_player.glsl"

// liegt das Dreieck auf der eigenen Spielfigur? In Replays schwebt die Kamera
// frei: dort zaehlt jeder Spieler in ihrer Naehe
bool ownBody() {
    if (entityId == 20000 && distance(vPos[0], fract(cameraPosition)) < 16.0) return true;
    vec3 me = eyePosition - floor(cameraPosition);
    for (int i = 0; i < 3; i++) {
        vec3 d = vPos[i] - me;
        // weit genug fuer schwingende Arme: sonst flackert beim Laufen ein Schatten
        if (length(d.xz) > 1.3 || d.y > 0.9 || d.y < -2.3) return false;
    }
    return true;
}

// Mobs, Ruestungsstaender, Glocken, Truhen: sie liegen nicht im Blockraster,
// jeder Abtastpunkt sucht sich seinen Block selbst
void dynamicShape() {
    if (renderStage == MC_RENDER_STAGE_PARTICLES || renderStage == MC_RENDER_STAGE_RAIN_SNOW) return;
    if (ownBody()) {
#ifdef RT_PLAYER
        // die eigene Figur wird nicht gerastert: ihre Dreiecke werfen den
        // Schatten selbst, in voller Aufloesung und mit Beinbewegung
        uint at = atomicAdd(playerLive, 1u);
        if (at < uint(PLAYER_TRIS))
            for (int k = 0; k < 3; k++)
                liveVerts[at * 3u + uint(k)] = vec4(vPos[k] + vec3(VOXEL_DIM / 2), 1.0);
#endif
        return;
    }
    vec3 n = normalize(vNormal[0]);
    ivec3 last = ivec3(-1), lastCell = ivec3(-1);
    int steps = sampleSteps(vPos[0], vPos[1], vPos[2]);
    for (int i = 0; i <= steps; i++)
    for (int j = 0; j <= steps - i; j++) {
        float s = float(i) / float(steps), t = float(j) / float(steps);
        if (!solidTexel(uvAt(s * 0.98 + 0.005, t * 0.98 + 0.005))) continue;
        vec3 q = vPos[0] + (vPos[1] - vPos[0]) * s + (vPos[2] - vPos[0]) * t - n / 32.0;
        ivec3 p = ivec3(floor(q)) + VOXEL_DIM / 2;
        if (!inShapeRange(p)) continue;
        ivec3 cell = (p - SHAPE_MIN) * 8 + clamp(ivec3(floor(fract(q) * 8.0)), ivec3(0), ivec3(7));
        if (cell != lastCell) setCell(cell);
        lastCell = cell;
        if (p != last) imageAtomicOr(voxelImg, p, VOX_SHAPE);
        last = p;
    }
}

void voxelize() {
    // nur Bloecke haben at_midBlock
    bool terrain = dot(vMid[0], vMid[0]) + dot(vMid[1], vMid[1]) + dot(vMid[2], vMid[2]) > 0.5;
    if (!terrain) {
        dynamicShape();
        return;
    }

    int id = int(floor(vId[0] + 0.5));
    if (id == 10008 || id == 10200) return; // Wasser und klares Glas
    if (id == 10401) return;   // Gras und Blumen: kein Schatten
    bool porous = id == 10400; // Laub und Haengepflanzen

    vec3 n = normalize(vNormal[0]);
    ivec3 block = ivec3(floor(vCenter[0]));
    ivec3 p = block + VOXEL_DIM / 2;
    if (any(lessThan(p, ivec3(0))) || any(greaterThanEqual(p, VOXEL_DIM))) return;

    // Spiegelungen und indirektes Licht brauchen jede Seite, die Schatten nur die
    // des Laubs
#if defined REFLECTIONS || defined RT_GI
    bool keep = id < 10200 || id > 10216;
#else
    bool keep = porous;
#endif
    if ((gl_PrimitiveIDIn & 1) == 0 && keep) storeFace(p, n);

    // ---- Lichtquellen und Buntglas ----
    int type = 0;
    bool bare = false; // nur der Code, keine Form
    if (id > 10100 && id <= 10116) type = id - 10100;
    else if (id == 10117) { type = 1; bare = true; } // Feuer
    else if (id == 10118) { type = 2; bare = true; } // Seelenfeuer
    else if (id == 10009) type = 8; // Portal
    else if (id == 10119) type = 18; // Magmablock
#ifdef IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE
    // leuchtender Block ohne Eintrag in block.properties (Mods)
    else if (vEmit[0] > 3.5) {
        type = LAMP_TYPE;
        storeLamp(p);
    }
#endif
    if (type > 0) {
        imageAtomicOr(voxelImg, p, uint(type) << 8);
        // Glowstone, Lava, Portale und Magma vertreten sich gegenseitig und duerfen
        // sich nicht verdecken. Alle anderen Lampen werfen selbst Schatten
        if (bare || type == 4 || type == 7 || type == 8 || type == 18) return;
    }
    if (id > 10200 && id <= 10216) {
        imageAtomicOr(voxelImg, p, uint(id - 10200) << 16);
        // ganzer Glasblock: die Farbe reicht. Scheiben bekommen ihre duenne
        // Form, sonst faerbt der ganze Block das Licht
        vec3 gn = abs(n);
        int ga = gn.x > 0.99 ? 0 : gn.y > 0.99 ? 1 : gn.z > 0.99 ? 2 : -1;
        if (ga >= 0) {
            vec3 q = vPos[0] - vec3(block);
            vec3 span = max(vPos[0], max(vPos[1], vPos[2])) - min(vPos[0], min(vPos[1], vPos[2]));
            span[ga] = 1.0;
            if ((q[ga] < 0.01 || q[ga] > 0.99) && all(greaterThan(span, vec3(0.99)))) return;
        }
        solidAlpha = 0.05;
    }

    // Laub und Haengepflanzen: kein Abtasten, ein Bit reicht (sehr viele davon)
    if (porous) {
        if ((gl_PrimitiveIDIn & 1) == 0) imageAtomicOr(voxelImg, p, VOX_POROUS | VOX_FULL);
        return;
    }

    // ---- Form ----
    vec3 a = vPos[0] - vec3(block);
    vec3 b = vPos[1] - vec3(block);
    vec3 c = vPos[2] - vec3(block);
    vec3 an = abs(n);
    int axis = an.x > 0.99 ? 0 : an.y > 0.99 ? 1 : an.z > 0.99 ? 2 : -1;
    if (axis < 0) {
        slanted(p, a, b, c, n);
        return;
    }
    int u = axis == 0 ? 1 : 0;
    int v = axis == 2 ? 1 : 2;
    vec3 lo = clamp(min(a, min(b, c)), 0.0, 1.0);
    vec3 hi = clamp(max(a, max(b, c)), 0.0, 1.0);
    float plane = clamp(a[axis], 0.0, 1.0);
    bool outPos = n[axis] > 0.0;
    // flache Auflagen (Schienen, Redstone, Teppich, Druckplatten)
    if (axis == 1 && outPos && plane < 0.1) return;

    // beide Dreiecke eines Rechtecks decken dasselbe ab: eines reicht
    vec2 lo2 = vec2(lo[u], lo[v]);
    vec2 size = max(vec2(hi[u], hi[v]) - lo2, vec2(1.0e-4));
    vec2 ctr = (vec2(a[u] + b[u] + c[u], a[v] + b[v] + c[v]) / 3.0 - lo2) / size;
    if (ctr.x - ctr.y > 0.1 || (abs(ctr.x - ctr.y) <= 0.1 && ctr.x > 0.5)) return;

    // Textur-Koordinate zu einem Punkt der Flaeche
    vec2 a2 = vec2(a[u], a[v]);
    mat2 edges = mat2(vec2(b[u], b[v]) - a2, vec2(c[u], c[v]) - a2);
    if (abs(determinant(edges)) < 1.0e-6) return;
    mat2 toBary = inverse(edges);

    // ganze, blickdichte Blockseite: ein Bit reicht
    bool onEdge = outPos ? plane > 0.99 : plane < 0.01;
    if (onEdge && lo[u] < 0.01 && lo[v] < 0.01 && hi[u] > 0.99 && hi[v] > 0.99) {
        bool opaque = true;
        for (int i = 0; i < 8 && opaque; i++)
        for (int j = 0; j < 8 && opaque; j++) {
            vec2 w = toBary * (vec2(float(i), float(j)) * 0.125 + 0.0625 - a2);
            opaque = solidTexel(uvAt(w.x, w.y));
        }
        if (opaque) {
            imageAtomicOr(voxelImg, p, VOX_FULL | faceBit(axis, outPos));
            return;
        }
    }

    // Teilflaeche: die Teilwuerfel direkt hinter ihr setzen (nur in der Naehe)
    if (!inShapeRange(p)) return;
    int layer = int(floor(plane * 8.0 + (outPos ? -0.75 : 0.75)));
    layer = clamp(layer, 0, 7);
    ivec2 from = ivec2(floor(lo2 * 8.0 + 0.5));
    ivec2 to = ivec2(ceil(vec2(hi[u], hi[v]) * 8.0 - 0.5)) - 1;
    // Glasscheiben nach aussen runden: am Mittelpfosten haben sie keine grosse
    // Flaeche, sonst bleibt dort ein Strich ungefaerbtes Licht
    if (solidAlpha < 0.5) {
        from = ivec2(floor(lo2 * 8.0 + 0.01));
        to = ivec2(ceil(vec2(hi[u], hi[v]) * 8.0 - 0.01)) - 1;
    }
    ivec2 mid = clamp(ivec2((lo2 + vec2(hi[u], hi[v])) * 4.0), ivec2(0), ivec2(7));
    if (to.x < from.x) { from.x = mid.x; to.x = mid.x; }
    if (to.y < from.y) { from.y = mid.y; to.y = mid.y; }

    bool hit = false;
    ivec3 base = (p - SHAPE_MIN) * 8;
    for (int j = from.y; j <= to.y; j++) {
        uint row = 0u;
        for (int i = from.x; i <= to.x; i++) {
            // 2x2 Texel je Teilwuerfel, die Haelfte muss undurchsichtig sein
            int solid = 0;
            for (int k = 0; k < 4; k++) {
                vec2 q = (vec2(float(i), float(j)) + vec2(float(k & 1), float(k >> 1)) * 0.5 + 0.25) / 8.0;
                q = clamp(q, lo2 + 0.01, max(vec2(hi[u], hi[v]) - 0.01, lo2 + 0.01));
                vec2 w = toBary * (q - a2);
                if (solidTexel(uvAt(w.x, w.y))) solid++;
            }
            if (solid < 2) continue;
            hit = true;
            ivec3 cell = ivec3(0);
            cell[axis] = layer;
            cell[u] = i;
            cell[v] = j;
            if (u == 0) row |= 1u << i; // entlang x: ganze Reihe auf einmal
            else setCell(base + cell);
        }
        if (row != 0u) {
            ivec3 cell = ivec3(0);
            cell[axis] = layer;
            cell[v] = j;
            ivec3 s = base + cell;
            imageAtomicOr(shapeImg, ivec3(s.x >> 5, s.y, s.z), row << (s.x & 31));
        }
    }
    if (hit) imageAtomicOr(voxelImg, p, VOX_SHAPE);
}
#endif

void main() {
#ifdef RT_ACTIVE
    voxelize();
#endif
    for (int i = 0; i < 3; i++) {
        gl_Position = gl_in[i].gl_Position;
        texcoord = vTexcoord[i];
        glcolor = vColor[i];
        EmitVertex();
    }
    EndPrimitive();
}
