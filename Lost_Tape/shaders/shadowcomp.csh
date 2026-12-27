#version 430 compatibility

// LOST TAPE — Lichtliste vor jedem Frame leeren

#include "/lib/rt_config.glsl"

layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(32, 1, 1);

#ifdef RT_ACTIVE
#include "/lib/rt_common.glsl"
#endif

void main() {
#ifdef RT_ACTIVE
    uint i = gl_GlobalInvocationID.x;
    if (i < 2048u) cells[i].count = 0u;
#endif
}
