#version 430 compatibility

// LOST TAPE - deferred4: Spiegelungen auf glatten Bloecken und Metall, dazu
// eine Kopie der fertigen Szene, in der sich Wasser und Glas spiegeln

#include "/lib/rt_config.glsl"

uniform sampler2D colortex0;
const bool colortex0MipmapEnabled = true; // weiche Spiegelbilder

#ifdef REFLECTIONS
uniform sampler2D colortex4;
uniform sampler2D colortex7;
uniform sampler2D depthtex0;
uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelView;
uniform int isEyeInWater;

#include "/lib/reflect.glsl"
#include "/lib/particle.glsl"

#ifdef RT_ACTIVE
uniform sampler2D colortex1;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform float frameTimeCounter;
uniform float sunAngle;
uniform float rainStrength;
uniform vec3 fogColor;
uniform vec3 shadowLightPosition;
uniform sampler2D shadowtex1;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
#include "/lib/rt_common.glsl"
#include "/lib/rt_trace.glsl"
#include "/lib/voxel_reflect.glsl"
#endif

float bayer2(vec2 a) { a = floor(a); return fract(a.x * 0.5 + a.y * a.y * 0.75); }
float bayer4(vec2 a) { return bayer2(0.5 * a) * 0.25 + bayer2(a); }
#endif

varying vec2 texcoord;

void main() {
    vec4 color = texture2D(colortex0, texcoord);

#ifdef REFLECTIONS
    float depth = texture2D(colortex7, texcoord).x;
    vec4 nm = texture2D(colortex4, texcoord);
    // 0.2 glatt, 0.4 Metall
    if (isEyeInWater == 0 && !isParticle(texcoord) && depth < 1.0 && depth > 0.56 && nm.a > 0.1 && nm.a < 0.5) {
        bool metal = nm.a > 0.3;
        vec3 pos = reflViewPos(texcoord, depth);
        vec3 n = normalize(mat3(gbufferModelView) * (nm.xyz * 2.0 - 1.0));
        vec3 v = normalize(pos);
        float amount = min(reflFresnel(metal ? 0.06 : 0.01, v, n), metal ? 0.13 : 0.05);
        amount *= REFLECTION_STRENGTH * (1.0 - smoothstep(48.0, 80.0, length(pos)));

        vec4 hit = traceReflection(colortex7, pos + n * (0.03 + 0.002 * length(pos)),
                                   reflect(v, n), bayer4(gl_FragCoord.xy));
        bool drawn = false;
#ifdef RT_ACTIVE
        // was der Bildraum nicht sieht (Unterseiten, Oberseiten), kommt aus
        // der Voxel-Karte; trifft die frueher, zaehlt sie
        vec3 nWorld = nm.xyz * 2.0 - 1.0;
        vec3 player = texture2D(colortex7, texcoord).gba;
        vec3 dirW = normalize(mat3(gbufferModelViewInverse) * reflect(v, n));
        vec4 vox = voxelReflection(player, nWorld, dirW, texture2D(colortex1, texcoord).y,
                                   colortex0, colortex7);
        if (vox.a >= 0.0 && (hit.w < 0.5 || hit.z > vox.a - 0.6)) {
            color.rgb = mix(color.rgb, reflMute(vox.rgb), clamp(amount, 0.0, 0.85));
            drawn = true;
        }
        // unter freiem Himmel spiegelt sich auch, was nicht im Bild ist
        float open_ = smoothstep(0.5, 0.95, texture2D(colortex1, texcoord).y);
        if (!drawn && hit.w < 0.5 && vox.a < 0.0 && dirW.y > 0.0 && open_ > 0.0) {
            color.rgb = mix(color.rgb, reflMute(reflSky(dirW)), clamp(amount, 0.0, 0.85) * open_);
            drawn = true;
        }
        color.rgb += reflGlint(player, dirW, metal ? 90.0 : 40.0)
                   * (metal ? 0.35 : 0.08) * open_ * REFLECTION_STRENGTH;
#endif
        if (!drawn && hit.w > 0.5) {
            // Stein ist nicht spiegelblank: je laenger der Strahl, desto weicher
            // nur Umrisse und Farben: man soll nicht alles wiedererkennen
            float blur = (metal ? 0.006 : 0.009) * (1.0 + 0.3 * hit.z);
            float lod = metal ? 3.0 : 3.5;
            vec3 img = textureLod(colortex0, hit.xy, lod).rgb;
            for (int k = 0; k < 12; k++) {
                float a = float(k) * 2.39996 + bayer4(gl_FragCoord.xy) * 6.28318;
                float rad = blur * sqrt((float(k) + 0.5) / 12.0);
                img += textureLod(colortex0, hit.xy + vec2(cos(a), sin(a) * 1.7) * rad, lod - 1.0).rgb;
            }
            color.rgb = mix(color.rgb, reflMute(img / 13.0), clamp(amount, 0.0, 0.85) * reflEdge(hit.xy));
        }
    }
#endif

/* DRAWBUFFERS:05 */
    gl_FragData[0] = color;
    gl_FragData[1] = color;
}
