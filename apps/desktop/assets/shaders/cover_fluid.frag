#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uResolution;
uniform float uPhase;
uniform float uMixFactor;
uniform float uLyricScrim;
uniform float uAlpha;
uniform sampler2D uCoverCurrent;
uniform sampler2D uCoverPrevious;

out vec4 fragColor;

vec2 mirrorUv(vec2 uv) {
    vec2 t = mod(uv, 2.0);
    vec2 m = 1.0 - abs(t - 1.0);
    return clamp(m, vec2(0.0078125), vec2(0.9921875)); // 0.5/64 .. 63.5/64
}

vec2 fluidUv(vec2 p, float angle, float zoom, vec2 drift, float warpAmp, float warpPhase) {
    float c = cos(angle);
    float s = sin(angle);
    vec2 q = vec2(p.x * c - p.y * s, p.x * s + p.y * c) * zoom;
    vec2 warp = vec2(sin(q.y * 3.1 + warpPhase), cos(q.x * 2.9 - warpPhase * 0.85)) * warpAmp;
    return mirrorUv(q + warp + 0.5 + drift);
}

vec3 blendFluidLayers(vec3 baseCol, vec3 midCol, vec3 hiCol, vec3 deepCol, vec2 p) {
    vec3 col = mix(baseCol, midCol, 0.48);
    float upperMask = smoothstep(-0.65, 0.45, -p.y) * 0.34 + 0.14;
    vec3 screenCol = 1.0 - (1.0 - col) * (1.0 - hiCol * 0.72);
    col = mix(col, screenCol, upperMask);
    float depthMask = smoothstep(-0.25, 0.68, p.y) * 0.34 + 0.12;
    return mix(col, deepCol * 0.78, depthMask);
}

vec3 gradeFluid(vec3 col, vec2 normUv, float scrim) {
    float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
    col = clamp(mix(vec3(luma), col, 1.34), 0.0, 1.0);
    vec3 curve = clamp((col + 0.04) / 1.08, 0.0, 1.0);
    col = curve * curve * (3.0 - 2.0 * curve);

    float gradedLuma = dot(col, vec3(0.2126, 0.7152, 0.0722));
    if (gradedLuma > 0.42) {
        float targetLuma = 0.42 + (gradedLuma - 0.42) * 0.40;
        col *= targetLuma / max(gradedLuma, 0.001);
    }

    vec2 centered = normUv - 0.5;
    float vignette = 1.0 - dot(centered, centered) * 0.36;
    float verticalShade = mix(0.92, 0.72, smoothstep(0.0, 1.0, normUv.y));
    col = col * vignette * verticalShade + vec3(0.020, 0.020, 0.028);

    float scrimFactor = mix(1.0, 0.72, clamp(scrim, 0.0, 1.0));
    return clamp(col * scrimFactor, 0.0, 1.0);
}

void main() {
    vec2 fragCoord = FlutterFragCoord().xy;
    vec2 safeRes = max(uResolution, vec2(1.0));
    vec2 normUv = fragCoord / safeRes;
    vec2 p = (fragCoord - safeRes * 0.5) / max(safeRes.x, safeRes.y);

    vec2 uv0 = fluidUv(p,  uPhase,              0.64, vec2(sin(uPhase), cos(uPhase)) * 0.09,                    0.055,  uPhase * 2.0);
    vec2 uv1 = fluidUv(p, -uPhase * 2.0 + 1.15, 0.76, vec2(cos(uPhase * 2.0), sin(uPhase)) * 0.11,              0.080, -uPhase * 3.0 + 1.7);
    vec2 uv2 = fluidUv(p,  uPhase * 3.0 + 2.35, 0.56, vec2(sin(uPhase * 2.0 + 1.0), -cos(uPhase * 2.0)) * 0.13, 0.065,  uPhase * 3.0 + 3.1);
    vec2 uv3 = fluidUv(p, -uPhase + 4.05,       0.86, vec2(-cos(uPhase), sin(uPhase * 2.0 + 0.8)) * 0.08,       0.045, -uPhase * 2.0 + 4.4);

    vec3 cur = blendFluidLayers(
        texture(uCoverCurrent, uv0).rgb, texture(uCoverCurrent, uv1).rgb,
        texture(uCoverCurrent, uv2).rgb, texture(uCoverCurrent, uv3).rgb, p);

    vec3 col = cur;
    if (uMixFactor < 0.999) {
        vec3 prev = blendFluidLayers(
            texture(uCoverPrevious, uv0).rgb, texture(uCoverPrevious, uv1).rgb,
            texture(uCoverPrevious, uv2).rgb, texture(uCoverPrevious, uv3).rgb, p);
        float t = clamp(uMixFactor, 0.0, 1.0);
        col = mix(prev, cur, t * t * (3.0 - 2.0 * t));
    }

    col = gradeFluid(col, normUv, uLyricScrim);
    float dither = fract(52.9829189 * fract(dot(fragCoord, vec2(0.06711056, 0.00583715)))) - 0.5;
    col = clamp(col + dither / 255.0, 0.0, 1.0);
    float a = clamp(uAlpha, 0.0, 1.0);
    fragColor = vec4(col * a, a);
}
