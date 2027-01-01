#version 430 compatibility

// LOST TAPE — Lichtliste vor jedem Frame leeren

#include "/lib/rt_config.glsl"

layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(32, 1, 1);

#ifdef RT_ACTIVE
#include "/lib/rt_common.glsl"
#include "/lib/rt_player.glsl"
#endif

void main() {
#ifdef RT_ACTIVE
    uint i = gl_GlobalInvocationID.x;
    if (i < 2048u) cells[i].count = 0u;
    if (i == 0u) {
        cells[NEAR_CELL].count = 0u;
        allCount = 0u;
        // Figur uebergeben, Sammelliste fuer das naechste Bild leeren
        uint n = min(playerLive, uint(PLAYER_TRIS));
        vec3 lo = vec3(1.0e6), hi = vec3(-1.0e6);
        for (uint k = 0u; k < n * 3u; k++) {
            vec4 v = liveVerts[k];
            readyVerts[k] = v;
            lo = min(lo, v.xyz);
            hi = max(hi, v.xyz);
        }
        playerLo = vec4(lo - 0.02, 0.0);
        playerHi = vec4(hi + 0.02, 0.0);
        playerReady = n;
        playerLive = 0u;
    }
#endif
}
