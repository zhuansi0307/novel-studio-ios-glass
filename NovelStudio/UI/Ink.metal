#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// 黑白墨水：墨在水里慢慢晕开。两次扭曲的分形噪声做墨团，边缘加一圈积墨，再撒一点纸纹。

static float inkHash(float2 p) {
    float3 q = fract(float3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

static float inkNoise(float2 p) {
    float2 i = floor(p), f = fract(p);
    float2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return mix(mix(inkHash(i), inkHash(i + float2(1, 0)), u.x),
               mix(inkHash(i + float2(0, 1)), inkHash(i + float2(1, 1)), u.x), u.y);
}

static float inkFbm(float2 p, int octaves) {
    float sum = 0.0, amp = 0.5, total = 0.0;
    for (int k = 0; k < octaves; k++) {
        sum += amp * inkNoise(p);
        total += amp;
        p = float2(1.6 * p.x + 1.2 * p.y + 7.3, -1.2 * p.x + 1.6 * p.y + 3.1);
        amp *= 0.5;
    }
    return sum / total;
}

/// size：画面大小（点）；time：秒；dark：1 深色（黑底白墨）0 浅色（白纸黑墨）。
[[ stitchable ]] half4 inkWash(float2 position, half4 color, float2 size, float time, float dark) {
    float2 uv = position / max(size.x, 1.0);
    float2 p = uv * 1.5;
    float t = time;
    float2 q = float2(inkFbm(p + float2(0.021, 0.013) * t, 3),
                      inkFbm(p + float2(5.2 - 0.017 * t, 1.3 + 0.011 * t), 3));
    float2 r = float2(inkFbm(p + 3.2 * q + float2(1.7 + 0.031 * t, 9.2), 3),
                      inkFbm(p + 3.2 * q + float2(8.3, 2.8 - 0.027 * t), 3));
    float f = inkFbm(p + 2.6 * r, 4);

    float body = smoothstep(0.44, 0.72, f);
    float e = (f - 0.50) / 0.018;
    float edge = exp(-e * e) * smoothstep(0.35, 0.6, r.x);
    float wisp = smoothstep(0.55, 0.75, q.y) * 0.35;
    float ink = clamp(body * 0.8 + edge * 0.28 + wisp * (1.0 - body), 0.0, 1.0);
    float grain = inkNoise(position * 0.9) - 0.5;

    float white = 0.035 + 0.33 * ink + 0.012 * grain;
    float black = 0.965 - 0.37 * ink + 0.014 * grain;
    float2 c = position / max(size, float2(1.0)) - 0.5;
    float vignette = 1.0 - 0.35 * dot(c, c) * mix(0.25, 1.6, dark);
    float v = clamp(mix(black, white, dark) * vignette, 0.0, 1.0);
    return half4(half3(half(v)), 1.0h);
}
