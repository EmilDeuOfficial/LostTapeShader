#version 430 compatibility

// LOST TAPE — alle Lichtquellen der Voxel-Karte einsammeln: jede Zelle
// (8x8x8 Bloecke) merkt sich die Lichter, deren Reichweite sie beruehrt

#include "/lib/rt_config.glsl"

layout(local_size_x = 8, local_size_y = 8, local_size_z = 8) in;
const ivec3 workGroups = ivec3(16, 8, 16);

#ifdef RT_ACTIVE
#include "/lib/rt_common.glsl"
uniform usampler3D voxelSampler;
uniform usampler3D lampSampler;
uniform vec3 cameraPosition;

int lightType(uint code) {
    return int((code >> 8) & 63u);
}

// Lava, die rundum von Lava oder Gestein umgeben ist, leuchtet nirgends hin
bool exposed(ivec3 q, int type) {
    for (int i = 0; i < 6; i++) {
        ivec3 n = q;
        n[i / 2] += (i & 1) == 0 ? -1 : 1;
        if (any(lessThan(n, ivec3(0))) || any(greaterThanEqual(n, VOXEL_DIM))) return true;
        uint code = texelFetch(voxelSampler, n, 0).r;
        if (lightType(code) != type && (code & (VOX_FULL | VOX_SHAPE)) != VOX_FULL) return true;
    }
    return false;
}

// Lavaseen, Glowstone und Portale bestehen aus vielen Bloecken: je 4x4x4
// Bloecke vertritt ein Block alle. Die Kacheln haengen an der Welt, nicht an
// der Kamera - sonst wechselt beim Laufen das Licht
bool represents(ivec3 p, int type) {
    ivec3 world = p + ivec3(mod(floor(cameraPosition), vec3(16.0)));
    ivec3 tile = p - (world & 3);
    for (int y = 0; y < 4; y++)
    for (int z = 0; z < 4; z++)
    for (int x = 0; x < 4; x++) {
        ivec3 q = tile + ivec3(x, y, z);
        if (any(lessThan(q, ivec3(0))) || any(greaterThanEqual(q, VOXEL_DIM))) continue;
        if (lightType(texelFetch(voxelSampler, q, 0).r) != type || !exposed(q, type)) continue;
        return q == p;
    }
    return false;
}
#endif

void main() {
#ifdef RT_ACTIVE
    ivec3 p = ivec3(gl_GlobalInvocationID);
    uint code = texelFetch(voxelSampler, p, 0).r;
    int type = int((code >> 8) & 63u);
    if (type == 0) return;
    if (clustered(type) && !represents(p, type)) return;

    float level = type == LAMP_TYPE ? float(texelFetch(lampSampler, p, 0).r >> 24)
                                    : lightInfo(type).a;
    if (level <= 0.0) return;
    vec3 center = vec3(p) + 0.5;
    ivec3 lo = clamp(ivec3(floor((center - level) / float(CELL_SIZE))), ivec3(0), CELL_DIM - 1);
    ivec3 hi = clamp(ivec3(floor((center + level) / float(CELL_SIZE))), ivec3(0), CELL_DIM - 1);
    uint packed_ = uint(p.x) | (uint(p.y) << 8) | (uint(p.z) << 16) | (uint(type) << 24);

    if (distance(center, vec3(VOXEL_DIM / 2)) < 40.0) {
        uint k = atomicAdd(cells[NEAR_CELL].count, 1u);
        if (k < uint(CELL_CAP)) cells[NEAR_CELL].light[k] = packed_;
    }

    for (int x = lo.x; x <= hi.x; x++)
    for (int y = lo.y; y <= hi.y; y++)
    for (int z = lo.z; z <= hi.z; z++) {
        vec3 mn = vec3(x, y, z) * float(CELL_SIZE);
        if (distance(clamp(center, mn, mn + float(CELL_SIZE)), center) >= level) continue;
        int ci = cellIndex(ivec3(x, y, z));
        uint n = atomicAdd(cells[ci].count, 1u);
        if (n < uint(CELL_CAP)) cells[ci].light[n] = packed_;
    }
#endif
}
