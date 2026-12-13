#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

[[ stitchable ]] half4 liquidLens(
    float2 position,
    SwiftUI::Layer layer,
    float sizeX,
    float sizeY,
    float centerX,
    float centerY,
    float radius,
    float velocity,
    float isDark
) {
    float2 safeSize = max(float2(sizeX, sizeY), float2(1.0));
    float2 center = float2(centerX, centerY);
    float2 delta = position - center;
    float distanceFromCenter = length(delta);
    float normalizedRadius = distanceFromCenter / max(radius, 1.0);
    float inside = 1.0 - smoothstep(0.72, 1.08, normalizedRadius);
    float2 direction = distanceFromCenter > 0.001 ? delta / distanceFromCenter : float2(0.0);
    float edge = smoothstep(0.48, 1.0, normalizedRadius) * inside;

    float bend = inside * (0.75 + edge * 1.4) + abs(velocity) * edge * 2.0;
    float2 refracted = position - direction * bend;
    refracted.x += velocity * edge * 1.5;
    float2 chromatic = direction * edge * 0.55;

    half red = layer.sample(refracted + chromatic).r;
    half green = layer.sample(refracted).g;
    half blue = layer.sample(refracted - chromatic).b;
    half alpha = layer.sample(refracted).a;

    float lightSide = smoothstep(-radius, radius, delta.x * -0.65 + delta.y * -0.35);
    float highlight = edge * lightSide * (isDark > 0.5 ? 0.18 : 0.12);
    float rim = edge * (isDark > 0.5 ? 0.10 : 0.065);
    half3 color = half3(red, green, blue);
    color += half3(half(highlight + rim));
    return half4(color, alpha);
}
