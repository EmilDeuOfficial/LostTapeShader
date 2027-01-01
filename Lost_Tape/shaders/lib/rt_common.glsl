// LOST TAPE - Voxel-Karte und Lichtliste (braucht GLSL 4.30)
// Aufbau der Karte: lib/rt_voxel.glsl. Sie ist um die Kamera zentriert.

#include "/lib/rt_voxel.glsl"

const ivec3 CELL_DIM  = ivec3(16, 8, 16);
const int CELL_SIZE = 8;
const int CELL_CAP = 96;
// eine Zelle mehr: alle Lichter in der Naehe, fuer die Lichtstrahlen
const int NEAR_CELL = 2048;

struct LightCell {
    uint count;
    uint light[CELL_CAP];
};

// alle Lichter der Karte, Zwischenspeicher fuer die Zellen-Listen
const int ALL_CAP = 8192;

// Groesse in shaders.properties: (2049 Zellen * 97 + 1 + ALL_CAP) * 4 Byte
layout(std430, binding = 0) buffer LightCells {
    LightCell cells[2049];
    uint allCount;
    uint allLights[ALL_CAP];
};

// Listen-Eintrag: Rang (7 Bit), z (7), y (6), x (7), Typ (5). Die Liste ist
// absteigend sortiert, der Rang steht deshalb vorne
uint lightKey(ivec3 p, int type, float rank) {
    uint r = uint(1.0 + 126.0 * clamp(rank, 0.0, 1.0));
    return (r << 25) | (uint(p.z) << 18) | (uint(p.y) << 12) | (uint(p.x) << 5) | uint(type);
}

int lightKind(uint pk) {
    return int(pk & 31u);
}

// Mitte des Leuchtblocks in Voxel-Koordinaten
vec3 lightPos(uint pk) {
    return vec3(float((pk >> 5) & 127u), float((pk >> 12) & 63u), float((pk >> 18) & 127u)) + 0.5;
}

int cellIndex(ivec3 c) {
    return c.x + CELL_DIM.x * (c.y + CELL_DIM.y * c.z);
}

// Farbe (rgb) und Reichweite in Bloecken (a) je Lichttyp
vec4 lightInfo(int type) {
    if (type == 1)  return vec4(1.00, 0.62, 0.30, 14.0); // Fackel, Laterne, Feuer
    if (type == 2)  return vec4(0.22, 0.78, 1.00, 11.0); // Seelenfeuer
    if (type == 3)  return vec4(1.40, 0.08, 0.04, 9.0);  // Redstone
    if (type == 4)  return vec4(1.00, 0.76, 0.42, 15.0); // Glowstone, Lampe
    if (type == 5)  return vec4(0.62, 0.90, 1.00, 15.0); // Seelaterne, Leuchtfeuer
    if (type == 6)  return vec4(0.95, 0.94, 1.00, 14.0); // Endstab
    if (type == 7)  return vec4(1.00, 0.38, 0.06, 13.0); // Lava
    if (type == 8)  return vec4(0.55, 0.18, 1.00, 11.0); // Netherportal
    if (type == 9)  return vec4(0.72, 0.42, 1.00, 6.0);  // Amethyst
    if (type == 10) return vec4(1.00, 0.82, 0.26, 15.0); // Ocker-Froschlicht
    if (type == 11) return vec4(0.40, 1.00, 0.48, 15.0); // Gruen-Froschlicht
    if (type == 12) return vec4(1.00, 0.45, 0.85, 15.0); // Perlmutt-Froschlicht
    if (type == 13) return vec4(0.35, 1.00, 0.55, 13.0); // Kupferfackel
    if (type == 14) return vec4(1.00, 0.58, 0.24, 9.0);  // Kerzen
    if (type == 15) return vec4(0.42, 0.85, 0.55, 7.0);  // Leuchtflechte, Seegurke
    if (type == 16) return vec4(0.48, 0.14, 0.90, 9.0);  // weinender Obsidian
    if (type == 18) return vec4(1.00, 0.34, 0.06, 8.0);  // Magmablock
    return vec4(0.0);
}

// Lichtquellen, die in grossen Haufen vorkommen (Glowstone, Lava, Portal, Magma)
bool clustered(int type) {
    return type == 4 || type == 7 || type == 8 || type == 18;
}

// offene Flammen: Fackel, Laterne, Lagerfeuer, Feuer (auch blau und gruen)
bool flame(int type) {
    return type == 1 || type == 2 || type == 13;
}

// Durchlassfarbe von gefaerbtem Glas (Reihenfolge wie in block.properties)
vec3 glassTint(int c) {
    if (c == 0)  return vec3(0.95);                 // weiss
    if (c == 1)  return vec3(1.00, 0.55, 0.12);     // orange
    if (c == 2)  return vec3(0.85, 0.28, 0.90);     // magenta
    if (c == 3)  return vec3(0.40, 0.70, 1.00);     // hellblau
    if (c == 4)  return vec3(1.00, 0.95, 0.20);     // gelb
    if (c == 5)  return vec3(0.55, 1.00, 0.15);     // hellgruen
    if (c == 6)  return vec3(1.00, 0.50, 0.68);     // rosa
    if (c == 7)  return vec3(0.38);                 // grau
    if (c == 8)  return vec3(0.65);                 // hellgrau
    if (c == 9)  return vec3(0.12, 0.75, 0.75);     // tuerkis
    if (c == 10) return vec3(0.55, 0.20, 0.90);     // violett
    if (c == 11) return vec3(0.18, 0.28, 0.95);     // blau
    if (c == 12) return vec3(0.60, 0.38, 0.22);     // braun
    if (c == 13) return vec3(0.35, 0.70, 0.15);     // gruen
    if (c == 14) return vec3(1.00, 0.14, 0.10);     // rot
    return vec3(0.12);                              // schwarz
}
