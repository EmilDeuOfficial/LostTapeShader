// LOST TAPE - Aufbau der Voxel-Karte
//
// voxelImg, ein Wert je Block:
//   Bit 0      mindestens eine ganze, blickdichte Blockseite
//   Bit 1      der Block hat eine eigene Form (Teilwuerfel in shapeImg)
//   Bit 2..7   welche der 6 Seiten ganz sind (-x +x -y +y -z +z)
//   Bit 8..13  Lichttyp (0 = keine Lichtquelle)
//   Bit 14     Laub oder Haengepflanze (laesst Licht teilweise durch)
//   Bit 16..20 Buntglas-Farbe + 1
// shapeImg: 8x8x8 Teilwuerfel je Block in der Naehe, 1 Bit je Teilwuerfel
// lampImg: Leuchtstaerke und Farbe von Mod-Lichtquellen

const ivec3 VOXEL_DIM = ivec3(128, 64, 128);
// Blockformen in der ganzen Karte: ein kleinerer Bereich sparte kaum Zeit,
// liess aber Schatten beim Hinsehen verschwinden
const ivec3 SHAPE_DIM = VOXEL_DIM;
const ivec3 SHAPE_MIN = ivec3(0);

bool inShapeRange(ivec3 p) {
    return all(greaterThanEqual(p, SHAPE_MIN)) && all(lessThan(p, SHAPE_MIN + SHAPE_DIM));
}

const uint VOX_FULL = 1u;
const uint VOX_SHAPE = 2u;
const uint VOX_POROUS = 1u << 14; // Laub, Ranken: laesst einen Teil durch
const int LAMP_TYPE = 17;

uint faceBit(int axis, bool positive) {
    return 1u << (2 + axis * 2 + (positive ? 1 : 0));
}
