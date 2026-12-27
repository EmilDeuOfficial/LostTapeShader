// LOST TAPE - dunkle Raeume: ohne Licht sieht man fast nichts

#define ROOM_DARKNESS 0.90 // [0.00 0.50 0.75 0.90 0.95 1.00]

// Helligkeits-Faktor fuer eine Stelle mit Lichtwert level (0..1, lmcoord).
// Nether und End haben kein Himmelslicht und bleiben unveraendert,
// Nachtsicht hebt die Abdunklung auf.
float roomShade(float level, vec3 fog, float nightVis) {
    bool isNether = fog.r > 0.10 && fog.g < 0.12 && fog.r > fog.b * 1.8;
    bool isEnd    = fog.r < 0.20 && fog.b < 0.30
                 && fog.r - fog.g > 0.01 && fog.b - fog.g > 0.01;
    if (isNether || isEnd) return 1.0;
    float shade = mix(1.0 - ROOM_DARKNESS, 1.0, smoothstep(0.035, 0.30, level));
    return mix(shade, 1.0, nightVis);
}
