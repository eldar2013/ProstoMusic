#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Coordinates are in SwiftUI points. Input is a single transparent row of glyphs.
[[ stitchable ]] half4 pmLens(float2 p, SwiftUI::Layer layer, float2 center,
                            float2 halfSize, float zoom, float bend, float fringe) {
    float2 q = p - center;
    float r = max(halfSize.y, 1.0f);
    float segment = max(halfSize.x - r, 0.0f);
    float2 v = q - float2(clamp(q.x, -segment, segment), 0.0f);
    float d = length(v);
    half4 original = layer.sample(p);
    if (d >= r) return original;
    float2 n = v / max(d, 0.001f);
    float t = d / r;
    float rim = smoothstep(0.52f, 1.0f, t);
    // Non-monotonic UV near the rim produces the folded strokes of a lens.
    float2 shift = clamp(q * zoom + n * (r * bend * rim), -34.0f, 34.0f);
    float2 uv = p - shift;
    float2 split = n * min(fringe, 3.0f) * rim;
    half a = layer.sample(uv - split).a;
    half b = layer.sample(uv).a;
    half c = layer.sample(uv + split).a;
    half4 gold = half4(a, b * 0.87h, c * 0.42h, max(a, max(b,c)));
    half fade = half(smoothstep(0.0f, 0.9f, r - d));
    return mix(original, gold, fade);
}
