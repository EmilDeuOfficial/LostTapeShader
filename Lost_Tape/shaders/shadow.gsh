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

uniform vec3 cameraPosition;

out vec2 texcoord;
out vec4 glcolor;

#ifdef RT_ACTIVE
uniform sampler2D gtexture;
uniform int renderStage;

layout(r32ui) uniform uimage3D voxelImg;
layout(r32ui) uniform uimage3D shapeImg;
layout(r32ui) uniform uimage3D lampImg;

#include "/lib/rt_voxel.glsl"

vec2 uvAt(float s, float t) {
    return vTexcoord[0] + (vTexcoord[1] - vTexcoord[0]) * s + (vTexcoord[2] - vTexcoord[0]) * t;
}

bool solidTexel(vec2 uv) {
    return textureLod(gtexture, uv, 0.0).a >= 0.5;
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

// schraege Flaechen (gedrehte Modellteile): Punkte auf dem Dreieck abtasten
void slanted(ivec3 p, vec3 a, vec3 b, vec3 c, vec3 n) {
    bool hit = false;
    for (int i = 0; i <= 8; i++)
    for (int j = 0; j <= 8 - i; j++) {
        float s = float(i) / 8.0, t = float(j) / 8.0;
        if (!solidTexel(uvAt(s * 0.98 + 0.005, t * 0.98 + 0.005))) continue;
        vec3 q = a + (b - a) * s + (c - a) * t - n / 16.0;
        if (any(lessThan(q, vec3(0.0))) || any(greaterThan(q, vec3(1.0)))) continue;
        setCell(p * 8 + clamp(ivec3(floor(q * 8.0)), ivec3(0), ivec3(7)));
        hit = true;
    }
    if (hit) imageAtomicOr(voxelImg, p, VOX_SHAPE);
}

void voxelize() {
    // Mobs haben kein at_midBlock. Block-Entities (Truhen, Schilder) auch
    // nicht, die gehoeren aber zur Welt
    bool terrain = dot(vMid[0], vMid[0]) + dot(vMid[1], vMid[1]) + dot(vMid[2], vMid[2]) > 0.5;
    bool blockEntity = !terrain && renderStage == MC_RENDER_STAGE_BLOCK_ENTITIES;
    if (!terrain && !blockEntity) return;

    int id = terrain ? int(floor(vId[0] + 0.5)) : 0;
    if (id == 10008 || id == 10200) return; // Wasser und klares Glas

    vec3 n = normalize(vNormal[0]);
    vec3 ref = terrain ? vCenter[0] : (vPos[0] + vPos[1] + vPos[2]) / 3.0 - n / 32.0;
    ivec3 block = ivec3(floor(ref));
    ivec3 p = block + VOXEL_DIM / 2;
    if (any(lessThan(p, ivec3(0))) || any(greaterThanEqual(p, VOXEL_DIM))) return;

    // ---- Lichtquellen und Buntglas: nur der Code, keine Form ----
    int type = 0;
    if (id > 10100 && id <= 10116) type = id - 10100;
    else if (id == 10009) type = 8; // Portal
#ifdef IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE
    // leuchtender Block ohne Eintrag in block.properties (Mods)
    else if (terrain && vEmit[0] > 3.5) {
        type = LAMP_TYPE;
        storeLamp(p);
    }
#endif
    if (type > 0) {
        imageAtomicOr(voxelImg, p, uint(type) << 8);
        return;
    }
    if (id > 10200 && id <= 10216) {
        imageAtomicOr(voxelImg, p, uint(id - 10200) << 16);
        return;
    }

    // ---- Form ----
    vec3 a = vPos[0] - vec3(block);
    vec3 b = vPos[1] - vec3(block);
    vec3 c = vPos[2] - vec3(block);
    vec3 an = abs(n);
    int axis = an.x > 0.99 ? 0 : an.y > 0.99 ? 1 : an.z > 0.99 ? 2 : -1;
    if (axis < 0) {
        // gekreuzte Pflanzen werfen keinen Schatten
        if (an.y < 0.05 && abs(an.x - an.z) < 0.05) return;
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
        for (int i = 0; i < 4 && opaque; i++)
        for (int j = 0; j < 4 && opaque; j++) {
            vec2 w = toBary * (vec2(float(i), float(j)) * 0.25 + 0.125 - a2);
            opaque = solidTexel(uvAt(w.x, w.y));
        }
        if (opaque) {
            imageAtomicOr(voxelImg, p, VOX_FULL | faceBit(axis, outPos));
            return;
        }
    }

    // Teilflaeche: die Teilwuerfel direkt hinter ihr setzen
    int layer = int(floor(plane * 8.0 + (outPos ? -0.75 : 0.75)));
    layer = clamp(layer, 0, 7);
    ivec2 from = ivec2(floor(lo2 * 8.0 + 0.5));
    ivec2 to = ivec2(ceil(vec2(hi[u], hi[v]) * 8.0 - 0.5)) - 1;
    ivec2 mid = clamp(ivec2((lo2 + vec2(hi[u], hi[v])) * 4.0), ivec2(0), ivec2(7));
    if (to.x < from.x) { from.x = mid.x; to.x = mid.x; }
    if (to.y < from.y) { from.y = mid.y; to.y = mid.y; }

    bool hit = false;
    ivec3 base = p * 8;
    for (int j = from.y; j <= to.y; j++) {
        uint row = 0u;
        for (int i = from.x; i <= to.x; i++) {
            vec2 q = clamp((vec2(float(i), float(j)) + 0.5) / 8.0,
                           lo2 + 0.01, max(vec2(hi[u], hi[v]) - 0.01, lo2 + 0.01));
            vec2 w = toBary * (q - a2);
            if (!solidTexel(uvAt(w.x, w.y))) continue;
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

// die eigene Spielfigur wirft keinen Schatten: aus der Ich-Sicht sah das wie
// ein falscher Schatten auf Bloecken direkt neben einem aus. Sie ist alles
// ohne at_midBlock, das komplett in einer schmalen Saeule um die Kamera liegt
bool ownBody() {
    for (int i = 0; i < 3; i++) {
        if (dot(vMid[i], vMid[i]) > 0.5) return false;
        vec3 p = vPos[i] - fract(cameraPosition);
        if (length(p.xz) > 0.8 || p.y > 0.5 || p.y < -2.0) return false;
    }
    return true;
}

void main() {
    if (ownBody()) return;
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
