#version 120

// LOST TAPE - deferred2: Spiegelungen auf glatten Bloecken und Metall, dazu
// eine Kopie der fertigen Szene, in der sich Wasser und Glas spiegeln

#include "/lib/rt_config.glsl"

uniform sampler2D colortex0;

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
        float amount = min(reflFresnel(metal ? 0.40 : 0.04, v, n), metal ? 0.75 : 0.22);
        amount *= REFLECTION_STRENGTH * (1.0 - smoothstep(48.0, 80.0, length(pos)));

        vec4 hit = traceReflection(colortex7, pos + n * (0.03 + 0.002 * length(pos)),
                                   reflect(v, n), bayer4(gl_FragCoord.xy));
        if (hit.w > 0.5) {
            // Stein ist nicht spiegelblank: je laenger der Strahl, desto weicher
            float blur = (metal ? 0.0015 : 0.004) * (1.0 + hit.z);
            vec3 img = texture2D(colortex0, hit.xy).rgb;
            for (int k = 0; k < 16; k++) {
                float a = float(k) * 2.39996 + bayer4(gl_FragCoord.xy) * 6.28318;
                float rad = blur * sqrt((float(k) + 0.5) / 16.0);
                img += texture2D(colortex0, hit.xy + vec2(cos(a), sin(a) * 1.7) * rad).rgb;
            }
            color.rgb = mix(color.rgb, img / 17.0, clamp(amount, 0.0, 0.85) * reflEdge(hit.xy));
        }
    }
#endif

/* DRAWBUFFERS:05 */
    gl_FragData[0] = color;
    gl_FragData[1] = color;
}
