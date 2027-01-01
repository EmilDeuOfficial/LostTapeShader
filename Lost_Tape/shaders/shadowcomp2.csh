#version 430 compatibility

// LOST TAPE - jede Zelle (8x8x8 Bloecke) sucht sich aus allen Lichtern die
// aus, deren Reichweite sie beruehrt, beste zuerst. Die Gesamtliste kommt in
// jedem Bild in anderer Reihenfolge an; die Auswahl haengt davon nicht ab.
// Ohne das fielen bei vollen Zellen in jedem Bild andere Lichter heraus und
// ganze Lichter flackerten an und aus.

#include "/lib/rt_config.glsl"

layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(33, 1, 1);

#ifdef RT_ACTIVE
#include "/lib/rt_common.glsl"
uniform usampler3D lampSampler;
#endif

void main() {
#ifdef RT_ACTIVE
    int ci = int(gl_GlobalInvocationID.x);
    if (ci > NEAR_CELL) return;
    bool near_ = ci == NEAR_CELL;
    ivec3 cell = ivec3(ci % CELL_DIM.x, (ci / CELL_DIM.x) % CELL_DIM.y, ci / (CELL_DIM.x * CELL_DIM.y));
    vec3 mn = vec3(cell * CELL_SIZE);
    vec3 mid = near_ ? vec3(VOXEL_DIM / 2) : mn + float(CELL_SIZE) * 0.5;

    uint best[CELL_CAP];
    int used = 0;
    uint wanting = 0u;
    int total = int(min(allCount, uint(ALL_CAP)));
    for (int i = 0; i < total; i++) {
        uint pk = allLights[i];
        int type = lightKind(pk);
        vec3 center = lightPos(pk);
        float level = type == LAMP_TYPE ? float(texelFetch(lampSampler, ivec3(center), 0).r >> 24)
                                        : lightInfo(type).a;
        if (level <= 0.0) continue;
        float rank;
        if (near_) {
            // fuer die Lichtstrahlen: die naechsten zuerst
            float away = distance(center, mid);
            if (away >= 40.0) continue;
            rank = 1.0 - away / 40.0;
        } else {
            if (distance(clamp(center, mn, mn + float(CELL_SIZE)), center) >= level) continue;
            // was in der Mitte der Zelle am meisten ankommt
            rank = (level - distance(mid, center) + 8.0) / 24.0;
        }
        wanting++;
        uint key = lightKey(ivec3(center), type, rank);
        if (used == CELL_CAP && key <= best[CELL_CAP - 1]) continue;
        // absteigend einsortieren
        int at = used < CELL_CAP ? used++ : CELL_CAP - 1;
        while (at > 0 && best[at - 1] < key) {
            best[at] = best[at - 1];
            at--;
        }
        best[at] = key;
    }
    cells[ci].count = wanting;
    for (int i = 0; i < used; i++) cells[ci].light[i] = best[i];
#endif
}
