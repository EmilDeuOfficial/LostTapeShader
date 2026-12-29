// LOST TAPE - die Dreiecke der eigenen Spielfigur, fuer ihren Fackelschatten.
// shadow.gsh sammelt sie (live), shadowcomp uebergibt sie an das Licht (ready).
// Positionen in Voxel-Koordinaten.

#define PLAYER_TRIS 512

layout(std430, binding = 1) buffer PlayerMesh {
    uint playerLive;
    uint playerReady;
    uint playerPad0;
    uint playerPad1;
    vec4 playerLo;
    vec4 playerHi;
    vec4 liveVerts[PLAYER_TRIS * 3];
    vec4 readyVerts[PLAYER_TRIS * 3];
};
