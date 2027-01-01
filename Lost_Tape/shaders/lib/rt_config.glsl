// LOST TAPE - Raytracing-Licht und Spiegelungen: Einstellungen

#define RT_LIGHT // farbiges Blocklicht mit echten Schatten (Raytracing)
#define RT_STRENGTH 1.00 // [0.50 0.75 1.00 1.25 1.50 2.00]
#define RT_SOFT 1 // [1 2 4]
#define RT_LIGHT_COUNT 4 // [3 4 6 8 12]
#define RT_SOFTNESS 1.00 // [0.25 0.50 0.75 1.00 1.50 2.00]
#define COLOR_VIVID 0.85 // [0.00 0.50 0.70 0.85 1.00]
#define RT_PLAYER // die Spielfigur wirft Fackelschatten
#define RT_FLICKER // Feuer und Fackeln flackern leicht
//#define RT_RAYS // Lichtstrahlen um Fackeln und Lampen
#define RT_RAYS_STRENGTH 1.00 // [0.50 0.75 1.00 1.50 2.00 3.00]
#define RT_GI // indirektes Licht: Sonne und Lampen werden zurueckgeworfen
#define RT_GI_STRENGTH 1.00 // [0.50 0.75 1.00 1.50 2.00 3.00]
// Aufloesung des indirekten Lichts: 1 = voll, 2 = halb, 4 = ein Viertel je
// Richtung. Muss zu scale.deferred2 in shaders.properties passen
#define RT_GI_RES 4 // [1 2 4]
#define REFLECTIONS // Spiegelungen auf glatten Bloecken und Wasser
#define REFLECTION_STRENGTH 1.00 // [0.50 0.75 1.00 1.50 2.00]

// braucht Iris mit Custom Images, SSBOs und Compute-Shadern - sonst faellt
// der Shader auf das normale Fackellicht zurueck
#ifdef RT_LIGHT
#if defined IRIS_FEATURE_CUSTOM_IMAGES && defined IRIS_FEATURE_SSBO && defined IRIS_FEATURE_COMPUTE_SHADERS
#define RT_ACTIVE
#endif
#endif
