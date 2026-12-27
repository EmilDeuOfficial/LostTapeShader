// LOST TAPE - Aufbau der Voxel-Karte
//
// voxelImg, ein Wert je Block:
//   Bit 0      mindestens eine ganze, blickdichte Blockseite
//   Bit 1      der Block hat eine eigene Form (Teilwuerfel in shapeImg)
//   Bit 2..7   welche der 6 Seiten ganz sind (-x +x -y +y -z +z)
//   Bit 8..13  Lichttyp (0 = keine Lichtquelle)
//   Bit 16..20 Buntglas-Farbe + 1
// shapeImg: 8x8x8 Teilwuerfel je Block, 1 Bit je Teilwuerfel (32 in x je uint)
// lampImg: Leuchtstaerke und Farbe von Mod-Lichtquellen

const ivec3 VOXEL_DIM = ivec3(128, 64, 128);
const uint VOX_FULL = 1u;
const uint VOX_SHAPE = 2u;
const int LAMP_TYPE = 17;

uint faceBit(int axis, bool positive) {
    return 1u << (2 + axis * 2 + (positive ? 1 : 0));
}
