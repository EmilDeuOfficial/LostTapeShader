#version 430 compatibility

// LOST TAPE — deferred: Schatten, Nebel, Lichtstreifen auf der OPAKEN Szene.
// Laeuft VOR den Transluzenten: Glas/Wasser mischen sich danach ueber den
// bereits fertig benebelten Hintergrund (Vanilla-Reihenfolge). Dadurch ist
// der Nebel hinter Glas baulich IDENTISCH mit dem Nebel daneben — auch die
// Nebelwand, die die Renderdistanz-Kante verschluckt.

#define FOG_DENSITY 1.00 // [0.00 0.25 0.50 0.75 1.00 1.25 1.50 2.00 2.50 3.00]
#define FOG_START 8.0 // [0.0 4.0 8.0 12.0 16.0 24.0 32.0 48.0 64.0 96.0 128.0]
#define SKY_FOG 0.75 // [0.00 0.20 0.40 0.60 0.75 0.90 1.00]
#define FOG_LIMIT 128.0 // [64.0 96.0 128.0 160.0 192.0 256.0 512.0]
#define FOG_BREATHING // langsames An- und Abschwellen des Nebels

#define SHADOWS // Sonnen- und Mondschatten
#define SHADOW_STRENGTH 0.60 // [0.20 0.30 0.40 0.50 0.60 0.70 0.80 0.90 1.00]
#define SHADOW_SOFT 1 // [0 1 2]
#define SHADOW_BIAS 1.00 // [0.50 0.75 1.00 1.50 2.00 3.00]
#define SSAO // Kontaktschatten: Objekte werfen weiche Schatten in Ecken & um Blocklicht
#define SSAO_STRENGTH 0.50 // [0.25 0.50 0.75 1.00]
#define LIGHT_SHAFTS // volumetrische Licht-/Schattenstreifen im Nebel
#define VL_SAMPLES 8 // [8 12 16 24 32]
#define VL_DARKEN 0.35 // [0.00 0.20 0.35 0.50 0.70]

#include "/lib/rt_config.glsl"

const float voxelDistance = 64.0;
/*
const int colortex4Format = RGBA16;
const int colortex5Format = RGBA16F;
const int colortex6Format = RGBA16F;
const int colortex7Format = RGBA32F;
const int colortex8Format = RGBA16F;
const vec4 colortex7ClearColor = vec4(1.0, 0.0, 0.0, 0.0);
*/
const int shadowMapResolution = 1024; // [1024 2048 3072 4096]
const float shadowDistance = 96.0; // [64.0 96.0 120.0 160.0 200.0 256.0]
// ohne diese Zeile zeichnet der Schatten-Durchlauf die ganze Sichtweite
const float shadowDistanceRenderMul = 1.0;
const float sunPathRotation = -30.0; // [-40.0 -30.0 -20.0 -10.0 0.0 10.0 20.0 30.0 40.0]

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex3;
uniform sampler2D colortex4;
uniform vec3 cameraPosition;
uniform sampler2D colortex7; // Tiefe der Flaechen ohne Partikel
uniform sampler2D depthtex0;
uniform sampler2D depthtex2;
uniform sampler2D shadowtex1;
uniform mat4 gbufferProjection;
uniform mat4 gbufferModelView;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform vec3 shadowLightPosition;
uniform vec3 sunPosition;
uniform vec3 fogColor;
uniform float viewWidth;
uniform float viewHeight;
uniform float far;
uniform float rainStrength;
uniform float frameTimeCounter;
uniform float blindness;
uniform float sunAngle;
uniform int isEyeInWater;
uniform float nightVision;
uniform int biome_category;
uniform ivec2 eyeBrightnessSmooth;

varying vec2 texcoord;

#include "/lib/room.glsl"
#include "/lib/end_config.glsl"
#include "/lib/end.glsl"
#include "/lib/sky.glsl"

float bayer2(vec2 a) { a = floor(a); return fract(a.x * 0.5 + a.y * a.y * 0.75); }
float bayer4(vec2 a) { return bayer2(0.5 * a) * 0.25 + bayer2(a); }
float bayer8(vec2 a) { return bayer4(0.5 * a) * 0.25 + bayer4(a); }

vec3 toShadowClip(vec3 playerPos) {
    return (shadowProjection * (shadowModelView * vec4(playerPos, 1.0))).xyz;
}

#ifdef RT_ACTIVE
#include "/lib/rt_common.glsl"
#include "/lib/rt_trace.glsl"
#endif

// Schattenkarte abtasten (mit derselben Verzerrung wie shadow.vsh)
float sampleShadow(vec3 sclip, vec2 texelOff, float biasMul) {
    float f = length(sclip.xy) * 0.9 + 0.1;
    vec3 p = vec3(sclip.xy / f, sclip.z) * 0.5 + 0.5;
    p.xy += texelOff;
    if (p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0 || p.z > 1.0) return 1.0;
    float bias = (0.0012 * f * f + 0.0005) * biasMul;
    // shadowtex1 = Schattenkarte ohne Glas/Wasser -> Transluzentes wirft keinen Vollschatten
    float diff = (p.z - bias) - texture2D(shadowtex1, p.xy).x;
    return step(diff, 0.0);
}

// View-Position an beliebiger Bildschirmposition rekonstruieren
vec3 viewPosAt(vec2 uv) {
    float d = texture2D(colortex7, uv).x;
    vec4 ndc = vec4(uv * 2.0 - 1.0, d * 2.0 - 1.0, 1.0);
    vec4 v = gbufferProjectionInverse * ndc;
    return v.xyz / v.w;
}

// Robuste Flaechen-Normale: pro Achse die Nachbarseite mit dem kleineren
// Tiefensprung nehmen — liefert auch an Objektkanten korrekte Normalen
vec3 normalAt(vec2 uv, vec3 c) {
    vec2 px = vec2(1.0 / viewWidth, 1.0 / viewHeight);
    vec3 r = viewPosAt(uv + vec2(px.x, 0.0));
    vec3 l = viewPosAt(uv - vec2(px.x, 0.0));
    vec3 u = viewPosAt(uv + vec2(0.0, px.y));
    vec3 d = viewPosAt(uv - vec2(0.0, px.y));
    vec3 dx = (abs(r.z - c.z) < abs(c.z - l.z)) ? (r - c) : (c - l);
    vec3 dy = (abs(u.z - c.z) < abs(c.z - d.z)) ? (u - c) : (c - d);
    vec3 n = cross(dx, dy);
    // am Bildschirmrand koennen die Differenzen null werden -> kein NaN
    if (dot(n, n) < 1.0e-12) return vec3(0.0, 0.0, 1.0);
    return normalize(n);
}

#include "/lib/particle.glsl"
#if defined RT_ACTIVE && defined RT_RAYS
#include "/lib/rt_rays.glsl"
#endif

void main() {
    vec4 color = texture2D(colortex0, texcoord);
    bool particle = isParticle(texcoord);
    // Tiefe aus colortex7 statt depthtex0: Iris 26.3 ignoriert
    // particles.ordering und zeichnet Partikel VOR diesem Pass. Mit ihrer
    // Tiefe stanzten sie Vierecke ohne Nebel und mit falschem Licht
    float depth = texture2D(colortex7, texcoord).x;
    // Hand-Pixel erkennen: depthtex2 = Szene OHNE Hand. Auf der Hand keine
    // Schatten-/SSAO-Tests — die komprimierte Hand-Tiefe liefert falsche
    // Normalen und wuerde den Arm je nach Blickrichtung zur Sonne abdunkeln
    bool isHand = depth < texture2D(depthtex2, texcoord).x - 1.0e-6;

    // Abstand zur Kamera aus dem Depth-Buffer rekonstruieren
    vec4 ndc = vec4(texcoord * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
    vec4 viewPos4 = gbufferProjectionInverse * ndc;
    vec3 viewPos = viewPos4.xyz / viewPos4.w;
    float dist = length(viewPos);
    vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    // exakte Position aus den gbuffers: aus der Tiefe zurueckgerechnet lag sie
    // beim Laufen (Kamera-Wippen) leicht daneben, die Schatten wackelten
    if (depth < 1.0 && !isHand) playerPos = texture2D(colortex7, texcoord).gba;

    // Dimension zur LAUFZEIT an der Nebelfarbe erkennen — world-Ordner
    // funktionieren auf manchen Loadern nicht zuverlaessig.
    // Nether: kraeftig roter Nebel (gruen fast null, rot >> blau)
    // End: dunkler violett-grauer Nebel (rot & blau beide ueber gruen)
    bool isNether = fogColor.r > 0.10 && fogColor.g < 0.12 && fogColor.r > fogColor.b * 1.8;
    bool isEnd    = fogColor.r < 0.20 && fogColor.b < 0.30
                 && fogColor.r - fogColor.g > 0.01 && fogColor.b - fogColor.g > 0.01;
#ifdef CAT_THE_END
    isEnd = isEnd || biome_category == CAT_THE_END;
#endif

    // Das End hat kein Himmelslicht — Grundhelligkeit einfach linear
    // anheben, damit Inseln und Tuerme nicht im Schwarz verschwinden.
    // Moderat gewaehlt, damit Fackel-/Kerzenlicht nicht uebersteuert.
    // Overworld-Hoehlen sind nie betroffen.
    if (isEnd && depth < 1.0 && !particle) color.rgb = color.rgb * 1.4 + 0.05;

    float aoMul = 1.0;

    // ============ Schatten ============
    // im Nether/End gibt es keine Sonne — Schattenkarte dort ueberspringen
#ifdef SHADOWS
    if (depth < 1.0 && !isNether && !isEnd && !isHand && !particle) {
        // nur Flaechen abdunkeln, die Himmelslicht sehen (Hoehlen/Innenraeume bleiben unberuehrt)
        vec4 lmData = texture2D(colortex1, texcoord);
        float skyExp = lmData.y;
        float shStr = SHADOW_STRENGTH * smoothstep(0.05, 0.65, skyExp);
        shStr *= 1.0 - rainStrength * 0.8;
#ifndef RT_ACTIVE
        // Fackellicht schuetzt vor Schatten-Abdunklung
        shStr *= 1.0 - smoothstep(0.35, 0.85, lmData.x);
#endif
        // bei sehr flach stehender Sonne/Mond (Daemmerung) reicht die
        // Aufloesung der Schattenkarte nicht mehr — das erzeugt Streifen-
        // muster auf Haengen. Schatten dort sanft ausblenden.
        float lightH = abs(sin(sunAngle * 6.2831853));
        shStr *= smoothstep(0.04, 0.18, lightH);

        // beim Tauchen: Schatten extra stark. NUR wenn die Kamera selbst im
        // Wasser ist — der alte Test "irgendein Transluzentes davor" hat den
        // Boost auch hinter Nether-Portalen und Buntglas gezuendet
        if (isEyeInWater == 1) shStr = min(shStr * 1.6, 0.95);

        if (shStr > 0.005) {
            // echte Normale der Flaeche: die aus der Tiefe rekonstruierte
            // rauscht bei flachem Blick und zeichnet Streifen
            vec3 nTex = texture2D(colortex4, texcoord).xyz;
            vec3 normal = dot(nTex, nTex) > 0.01
                        ? normalize((nTex * 2.0 - 1.0) * mat3(gbufferModelViewInverse))
                        : normalAt(texcoord, viewPos);
            float NdotL = dot(normal, normalize(shadowLightPosition));
            // streifendes Licht: die Schattenkarte kann das nicht aufloesen
            // und zeichnet schraege Streifen - solche Flaechen gelten als Schatten
            float faceLit = smoothstep(0.08, 0.20, NdotL);
            float biasMul = SHADOW_BIAS * clamp(0.25 / max(NdotL, 0.05), 1.0, 5.0);

            float sh = 0.0;
            if (faceLit > 0.001) {
                // Normal-Offset gegen Acne: den Abtastpunkt von der Flaeche
                // abheben — wirkt auf sanften Haengen (Duenen!) viel besser
                // als reiner Tiefen-Bias und verhindert die Wellenmuster
                // Offset waechst mit der Entfernung: weiter weg sind die
                // Schattenkarten-Texel groesser -> mehr Abstand noetig,
                // sonst entstehen dort Acne-Streifen auf dem Gelaende
                float offLen = 0.1 + dist * 0.012;
                vec3 offPos = playerPos + (mat3(gbufferModelViewInverse) * normal) * offLen;
                vec3 sclip = toShadowClip(offPos);
                float texel = 1.0 / float(shadowMapResolution);

#if SHADOW_SOFT == 0
                sh = sampleShadow(sclip, vec2(0.0), biasMul);
#elif SHADOW_SOFT == 1
                for (int i = -1; i <= 1; i++)
                for (int j = -1; j <= 1; j++)
                    sh += sampleShadow(sclip, vec2(float(i), float(j)) * texel, biasMul);
                sh /= 9.0;
#else
                for (int i = -2; i <= 2; i++)
                for (int j = -2; j <= 2; j++)
                    sh += sampleShadow(sclip, vec2(float(i), float(j)) * texel * 1.5, biasMul);
                sh /= 25.0;
#endif
                sh *= faceLit;
            }

            // Schatten zur Distanzgrenze hin ausblenden
            float fade = smoothstep(shadowDistance * 0.60, shadowDistance * 0.98, dist);
            sh = mix(sh, 1.0, fade);
            color.rgb *= mix(1.0 - shStr, 1.0, sh);
        }
    }
#endif

    // ============ Kontaktschatten (SSAO) ============
    // Objekte werfen weiche Schatten in Ecken und um sich herum —
    // rund um Blocklicht verstaerkt, damit Fackeln eigene Schatten erzeugen
#ifdef SSAO
    if (depth < 1.0 && dist < 48.0 && !isHand && !particle) {
        vec3 nrm = normalize(cross(dFdx(viewPos), dFdy(viewPos)));
        float torchAO = texture2D(colortex1, texcoord).x;

        // Bildschirm-Radius deckeln: direkt vor einem Block wurde er sonst
        // halb so gross wie das ganze Bild (verstreute Falsch-Schatten)
        float radY = min(0.35 * gbufferProjection[1][1] * 0.5 / max(dist, 0.5), 0.18);
        vec2 uvRad = vec2(radY * viewHeight / viewWidth, radY);
        float ao = 0.0;
        // festes Muster: ein pro Pixel gedrehtes hat beim Laufen geflimmert
        for (int i = 0; i < 10; i++) {
            float a = float(i) * 2.39996;
            float r = 0.25 + 0.75 * sqrt((float(i) + 0.5) / 10.0);
            vec2 suv = texcoord + vec2(cos(a), sin(a)) * uvRad * r;
            // ausserhalb des Bildes gibt es keine echte Tiefe
            if (suv.x < 0.0 || suv.x > 1.0 || suv.y < 0.0 || suv.y > 1.0) continue;
            float sd = texture2D(colortex7, suv).x;
            // die Hand ueberspringen: ihre gestauchte Tiefe liegt scheinbar
            // direkt vor der Kamera und warf Schatten auf nahe Bloecke
            if (sd < texture2D(depthtex2, suv).x - 1.0e-6) continue;
            vec4 sndc = vec4(suv * 2.0 - 1.0, sd * 2.0 - 1.0, 1.0);
            vec4 sv4 = gbufferProjectionInverse * sndc;
            vec3 diffV = sv4.xyz / sv4.w - viewPos;
            float dl = length(diffV);
            ao += clamp(dot(nrm, diffV / max(dl, 0.0001)) - 0.25, 0.0, 1.0)
                * clamp(1.0 - dl / 0.7, 0.0, 1.0);
        }
        ao /= 10.0;

        float aoStr = SSAO_STRENGTH * (0.6 + 0.6 * smoothstep(0.2, 0.8, torchAO));
        float distFade = 1.0 - smoothstep(32.0, 48.0, dist);
        aoMul = 1.0 - clamp(ao * aoStr, 0.0, 0.7) * distFade;
        color.rgb *= aoMul;
    }
#endif

    // ============ Blocklicht (Raytracing) ============
    float vivid = 0.0;
#ifdef RT_ACTIVE
    vec3 rtLight = vec3(0.0);
    vec3 rtSpec = vec3(0.0);
    float rtFactor = 0.0; // 0 = dieses Pixel bekommt kein Blocklicht
    vec4 albedo = texture2D(colortex3, texcoord);
    if (depth < 1.0 && !isHand && !particle && albedo.a > 0.5) {
        vec4 nm = texture2D(colortex4, texcoord);
        if (nm.a > 0.9) {
            // die Lichtquelle selbst leuchtet, helle Texel am staerksten
            float a = dot(albedo.rgb, vec3(0.299, 0.587, 0.114));
            color.rgb += albedo.rgb * (0.30 + 0.90 * smoothstep(0.35, 0.80, a));
            vivid = COLOR_VIVID;
        } else {
            vec3 n = normalize(nm.xyz * 2.0 - 1.0);
            vec2 lm = texture2D(colortex1, texcoord).xy;
            float blockL = clamp((lm.x - 0.03125) / 0.9375, 0.0, 1.0);
            vec3 viewDir = normalize(playerPos - gbufferModelViewInverse[3].xyz);
            vec3 p = playerPos + fract(cameraPosition) + vec3(VOXEL_DIM / 2)
                   + n * (0.02 + dist * 0.0004);

            int slot = int(bayer4(gl_FragCoord.xy) * 16.0 + 0.5);
            vec3 spec;
            rtLight = rtLighting(p, n, reflect(viewDir, n), blockL, slot, spec) * RT_STRENGTH;
            // bei Tageslicht faellt Fackellicht kaum auf
            float day = clamp(sin(sunAngle * 6.2831853) * 4.0, 0.0, 1.0);
            float damp = 1.0 - 0.7 * lm.y * day;
#ifdef REFLECTIONS
            // Glanzlichter auf glatten Bloecken
            if (nm.a > 0.1) rtSpec = spec * (nm.a > 0.3 ? 0.9 : 0.45) * REFLECTION_STRENGTH;
#endif
            rtFactor = aoMul * damp;
        }
    }
#endif

    // ============ Stimmung im End ============
#ifdef END_SKY
    if (isEnd && depth < 1.0 && !particle && !isHand) {
        // kaltes Violett, dazu fahles Licht von schraeg oben
        vec3 nTex = texture2D(colortex4, texcoord).xyz;
        float facing = dot(nTex, nTex) > 0.01
                     ? max(dot(normalize(nTex * 2.0 - 1.0), normalize(END_LIGHT_DIR)), 0.0) : 0.0;
        float breathe = 1.0 + 0.06 * sin(frameTimeCounter * 0.7);
        color.rgb *= vec3(0.95, 0.92, 1.02) + vec3(0.10, 0.06, 0.16) * facing * breathe;
    }
#endif
#ifdef END_AURA
    if (isEnd && depth < 1.0 && !particle && !isHand) {
        // Schwaden, die tief ueber den Inseln und in der Leere haengen
        vec3 world = playerPos + mod(cameraPosition, vec3(4096.0));
        float low = exp(-max(world.y - 58.0, 0.0) * 0.22);
        float wisp = endNoise(world * 0.09 + vec3(frameTimeCounter * 0.12, 0.0, frameTimeCounter * 0.07));
        float mist = low * smoothstep(6.0, 34.0, dist) * smoothstep(0.30, 0.75, wisp);
        color.rgb = mix(color.rgb, endHaze(normalize(playerPos - gbufferModelViewInverse[3].xyz), frameTimeCounter, 0.20) * 1.2, mist * 0.45);
    }
#endif

    // ============ Nebel ============
    vec3 fogC = fogColor;
    float lum = dot(fogC, vec3(0.299, 0.587, 0.114));
    fogC = mix(fogC, vec3(lum), 0.5);
    fogC *= 0.85;
    fogC *= vec3(0.96, 1.0, 0.94);

    float density = 0.010 * FOG_DENSITY;
    density *= 1.0 + rainStrength * 2.0;
    density *= 1.0 + blindness * 4.0;
    // Nether: dichter, erstickender Nebel
    if (isNether) density *= 1.4;
    // End: der Nebel darf nie schwarz sein — fahler violett-grauer Dunst
    // als Untergrenze, sonst schluckt die Nebelwand die Ferne komplett
#ifdef END_SKY
    if (isEnd) fogC = endHaze(normalize(playerPos - gbufferModelViewInverse[3].xyz), frameTimeCounter, 0.20);
#else
    if (isEnd) fogC = max(fogC, vec3(0.16, 0.15, 0.21));
#endif
#ifdef FOG_BREATHING
    density *= 1.0 + 0.12 * sin(frameTimeCounter * 0.13);
#endif

    if (isEyeInWater == 1) {
        // Unterwasser-Nebel skaliert mit dem Nebeldichte-Regler
        density = max(density, 0.10 * FOG_DENSITY);
        fogC = vec3(0.03, 0.07, 0.06);
    } else if (isEyeInWater == 2) {
        density = max(density, 0.60);
        fogC = vec3(0.45, 0.12, 0.02);
    }

    // Wand-Distanz: die klassische Nebelwand bei FOG_LIMIT (Standard 128)
    // — der bewaehrte v1.4-Look. Sicherung: nie weiter als 85% der
    // Renderdistanz, damit die Chunk-Kante bei kleiner Renderdistanz
    // nicht aus der Wand schaut. Hinter der Wand existiert optisch
    // nichts mehr; auch der VL-Raymarch endet dort, damit Gelaende an
    // der Wand und Himmel exakt dieselben Streu-Terme bekommen.
    float wallEnd = min(FOG_LIMIT, far * 0.85);

    // ============ Schattensaeulen-Abdunklung (VL) ============
    // NUR die Nebel-Abdunklung in Schattensaeulen passiert hier — der
    // helle Streifen-GLANZ liegt im composite-Pass UEBER den
    // Transluzenten. Wuerde er hier addiert, blendet die
    // Wasseroberflaeche ihn anteilig weg und die Ozeanflaeche staende
    // als dunklere Silhouette am Horizont (die "Chunk-Kante", die nur
    // ueber Wasser sichtbar war).
    float vis = 1.0;
#ifdef LIGHT_SHAFTS
    // Lichtstrahlen brauchen die Sonnen-Schattenkarte — nicht im Nether/End
    if (isEyeInWater != 2 && !isNether && !isEnd) {
        // Strahl-Laenge: normal bis zur Oberflaeche, zur Wand hin aber auf
        // die volle Wand-Distanz uebergeblendet — fast verschluckte Huegel
        // duerfen den Strahl nicht mehr verkuerzen, sonst springen vis und
        // media exakt an ihrer Silhouette gegenueber dem Himmel daneben
        // und pausen die Kontur als Geisterhuegel in die Wand
        float wallCap = wallEnd;
        float rayLen = min(min(dist, shadowDistance), wallCap);
        rayLen = mix(rayLen, wallCap, smoothstep(wallEnd * 0.4, wallEnd * 0.7, dist));
        vec3 endPos = playerPos * (rayLen / max(dist, 0.001));
        vec3 sStart = toShadowClip(vec3(0.0));
        vec3 sEnd = toShadowClip(endPos);

        // geordnetes Bayer-Dithering statt Rauschen -> ruhigeres Bild in Bewegung
        float dither = bayer8(gl_FragCoord.xy);
        vis = 0.0;
        for (int i = 0; i < VL_SAMPLES; i++) {
            float t = (float(i) + dither) / float(VL_SAMPLES);
            vis += sampleShadow(mix(sStart, sEnd, t), vec2(0.0), 1.5);
        }
        vis /= float(VL_SAMPLES);

        // Streifen-Variation im Fernfeld ausblenden — ABGESCHLOSSEN bevor
        // Huegel im Nebel unsichtbar werden (~60% der Wanddistanz, dort
        // ist Gelaende noch erkennbar): so springt die Blende nie an einer
        // unsichtbaren Silhouette und die Wand bleibt eine flache Flaeche
        // mit gleichmaessigem Sonnen-Glow. Nahfeld-Streifen unveraendert.
        vis = mix(vis, 1.0, smoothstep(wallEnd * 0.3, wallEnd * 0.6, dist));

        float sunH = sin(sunAngle * 6.2831853);
        float dayF = clamp(sunH * 4.0, 0.0, 1.0);
        float nightF = clamp(-sunH * 4.0, 0.0, 1.0);
        float rainW = 1.0 - rainStrength * 0.85;
        float dnw = clamp(dayF + nightF * 0.6, 0.0, 1.0) * rainW;

        // Nebel in Schattensaeulen abdunkeln -> dunkle Streifen am Schattenrand
        fogC *= mix(1.0 - VL_DARKEN * dnw, 1.0, vis);
    }
#endif

    float fog;
    if (depth >= 1.0) {
        // Himmel im Dunst versinken lassen: bis ~14 Grad ueber dem
        // Horizont bleibt er KOMPLETT in Nebelfarbe (dicke Nebelbank,
        // deckt Huegel-Silhouetten), darueber erstreckt sich der Verlauf
        // zum klareren Himmel ueber die GESAMTE Kuppel bis zum Zenit —
        // ein engerer Verlauf hat eine wahrnehmbare Ansatzlinie auf
        // Hoehe des Weltrands, die sich als "Chunk-Kante" las (per
        // Diagnose-Overlay bewiesen: beide Seiten waren Himmelspixel).
        float upness = smoothstep(0.25, 1.0, normalize(playerPos).y);
        fog = clamp(mix(1.0, SKY_FOG, upness) + rainStrength * 0.25, 0.0, 1.0);
        // unter Wasser: Horizont versinkt im Truebwasser; nach oben derselbe
        // Dunst wie ueber Wasser, damit die Sonne in beiden Faellen gleich wirkt
        if (isEyeInWater == 1) fog = mix(1.0, 0.55, upness);
    } else {
        // Nebel beginnt erst ab FOG_START Bloecken (unter Wasser/Lava sofort)
        float fogDist = dist;
        if (isEyeInWater == 0) fogDist = max(dist - FOG_START, 0.0);
        fog = 1.0 - exp(-fogDist * density);
        // Nebelwand: sanfte Rampe ab 20% der Wanddistanz, voll bei
        // wallEnd — der klassische v1.4-Look
        fog = max(fog, smoothstep(wallEnd * 0.2, wallEnd, dist));
    }

    // HARTE GARANTIE gegen Rest-Silhouetten: alles ab 97% Nebel wird auf
    // exakt 100% geklemmt. Gelaende tief in der Wand ist damit BITGLEICH
    // mit dem Himmel dahinter — kein Chunk-Rand, keine Geisterhuegel,
    // aus keiner Hoehe. Unterhalb von 97% aendert sich praktisch nichts.
#ifdef END_SKY
    // im End gibt es dahinter nur Himmel: ferne Inseln ganz verschwinden lassen,
    // nicht als halbe Schattenrisse stehen lassen
    if (isEnd && depth < 1.0) fog = max(fog, smoothstep(wallEnd * 0.25, wallEnd * 0.78, dist));
#endif
    fog = min(fog / 0.97, 1.0);

    // Die Transluzenten (Glas, Wasser, Portal, Partikel) sind hier noch
    // NICHT gezeichnet: sie mischen sich anschliessend ueber diese fertig
    // benebelte Szene und benebeln sich dabei selbst an ihrer eigenen
    // Distanz (layerFog in den gbuffers-Programmen) — Vanilla-Modell.
    // lichtlose Raeume/Hoehlen: Nebel abdunkeln, wenn weder Kamera noch
    // Flaeche Himmelslicht sehen (sonst leuchtet er grau im Dunkeln)
    float skySeen = depth >= 1.0 ? 1.0 : texture2D(colortex1, texcoord).y;
    fogC *= roomShade(max(skySeen, float(eyeBrightnessSmooth.y) / 240.0), fogColor, nightVision);

    if (particle) fog = 0.0;
    vec3 viewRay = normalize(playerPos - gbufferModelViewInverse[3].xyz);
#ifdef END_SKY
    // im End loest sich ferne Inseln in den Himmel dahinter auf: je dichter
    // der Nebel, desto genauer seine Farbe, sonst bleibt ein Schattenriss
    if (isEnd && depth < 1.0 && !particle && isEyeInWater == 0)
        fogC = mix(fogC, endSky(viewRay, frameTimeCounter, false), smoothstep(0.10, 0.80, fog));
#endif
    color.rgb = mix(color.rgb, fogC, fog);

#ifdef END_SKY
    if (isEnd && depth >= 1.0 && !particle && isEyeInWater == 0) {
        color.rgb = endSky(viewRay, frameTimeCounter, true);
        fog = 0.0;
        vivid = 0.0;
    }
#endif
#ifdef OW_SKY
    if (!isNether && !isEnd && depth >= 1.0 && !particle && isEyeInWater == 0) {
        vec3 sunDir = normalize(mat3(gbufferModelViewInverse) * sunPosition);
        color.rgb = overworldSky(color.rgb, viewRay, sunDir, sin(sunAngle * 6.2831853),
                                 rainStrength, frameTimeCounter);
    }
#endif
#ifdef END_AURA
    if (isEnd && !particle && !isHand) {
        float reach = depth >= 1.0 ? 64.0 : dist;
        color.rgb += endMotes(mod(cameraPosition, vec3(4096.0)), viewRay, reach, frameTimeCounter);
    }
#endif

#ifdef RT_ACTIVE
    gl_FragData[0] = color;
    // Alpha: wie viel farbiges Licht hier liegt (final entsaettigt dort weniger)
    gl_FragData[1] = vec4(albedo.rgb, vivid * (1.0 - fog));
    // der Nebel liegt schon auf color: das Licht wird entsprechend gedaempft
    gl_FragData[2] = vec4(rtLight, rtFactor * (1.0 - fog));
    gl_FragData[3] = vec4(rtSpec, 1.0);
#ifdef RT_RAYS
    // Lichtstrahlen in der Luft vor der Flaeche (bei Partikeln bis zu ihnen)
    vec3 scatter = vec3(0.0);
    if (!isHand) {
        scatter = rtRays(texcoord, fract(cameraPosition) + vec3(VOXEL_DIM / 2),
                         bayer4(gl_FragCoord.xy)) * RT_RAYS_STRENGTH;
    }
/* DRAWBUFFERS:03568 */
    gl_FragData[4] = vec4(scatter, 1.0);
#else
/* DRAWBUFFERS:0356 */
#endif
#else
/* DRAWBUFFERS:0 */
    gl_FragData[0] = color;
#endif
}
