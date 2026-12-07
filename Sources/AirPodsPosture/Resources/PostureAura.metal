#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Smooth 2D pseudo-noise for organic fluid edge undulation
static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float smoothNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

static float fbm(float2 p) {
    float value = 0.0;
    float amp = 0.5;
    for (int i = 0; i < 3; i++) {
        value += amp * smoothNoise(p);
        p *= 2.05;
        amp *= 0.5;
    }
    return value;
}

/// Stitchable SwiftUI Metal colorEffect shader for an organic breathing posture aura.
/// - Parameters:
///   - position: Current pixel coordinate in view space.
///   - currentColor: Incoming SwiftUI pixel color.
///   - size: View bounds (width, height).
///   - time: Elapsed animation time in seconds.
///   - tiltOffset: Normalized 2D offset (-1..1) driven by head roll (x) and forward pitch (y).
///   - slouchFactor: Smooth 0.0 (aligned) to 1.0 (slouching) blend factor.
///   - activeMix: 0.0 when paused, 1.0 when session is active.
[[ stitchable ]] half4 postureAura(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    float2 tiltOffset,
    float slouchFactor,
    float activeMix
) {
    // Normalize coordinates to centered aspect-corrected space (-1.0 to 1.0)
    float minDim = min(size.x, size.y);
    float2 uv = (position - 0.5 * size) / max(minDim, 1.0) * 2.0;
    
    // Angle & radial distance from center
    float angle = atan2(uv.y, uv.x);
    float dist = length(uv);
    
    // Organic fluid wave distortion around the perimeter
    float breathRate = mix(1.4, 2.6, slouchFactor);
    float breath = sin(time * breathRate) * 0.035;
    
    float2 noiseCoord = float2(cos(angle), sin(angle)) * 1.8 + float2(time * 0.25, -time * 0.2);
    float fluidRipple = (fbm(noiseCoord) - 0.5) * mix(0.05, 0.14, activeMix);
    
    // Outer aura boundary radius
    float outerRadius = 0.78 + breath + fluidRipple;
    
    // Displaced inner core driven smoothly by head tilt (pitch & roll)
    float2 coreCenter = tiltOffset * 0.36;
    float coreDist = length(uv - coreCenter);
    float coreRadius = 0.28 + (fbm(uv * 3.0 + time * 0.4) - 0.5) * 0.05;
    
    // Color Palette (Linear RGB for smooth perceptual gradients)
    float3 pausedTint   = float3(0.45, 0.50, 0.58); // Calm slate
    float3 alignedOuter = float3(0.10, 0.68, 0.58); // Serene teal-emerald
    float3 alignedCore  = float3(0.35, 0.92, 0.78); // Luminous mint core
    float3 slouchOuter  = float3(0.95, 0.52, 0.22); // Warm amber
    float3 slouchCore   = float3(1.00, 0.74, 0.38); // Soft golden-coral core
    
    float3 activeOuterColor = mix(alignedOuter, slouchOuter, slouchFactor);
    float3 activeCoreColor  = mix(alignedCore, slouchCore, slouchFactor);
    
    float3 baseAuraColor = mix(pausedTint, activeOuterColor, activeMix);
    float3 coreGlowColor = mix(pausedTint * 1.15, activeCoreColor, activeMix);
    
    // Soft radial falloffs
    float outerMask = 1.0 - smoothstep(outerRadius - 0.22, outerRadius + 0.04, dist);
    float rimGlow   = smoothstep(outerRadius - 0.18, outerRadius - 0.02, dist) * outerMask;
    float coreMask  = 1.0 - smoothstep(0.0, coreRadius + 0.24, coreDist);
    
    // Center target ring (shows where the core rests when posture is neutral)
    float targetRing = smoothstep(0.025, 0.0, abs(dist - 0.16)) * 0.35 * activeMix;
    
    // Composite layers
    float3 finalRGB = baseAuraColor * (outerMask * 0.42 + rimGlow * 0.55);
    finalRGB = mix(finalRGB, coreGlowColor, coreMask * (0.45 + 0.45 * activeMix));
    finalRGB += float3(1.0) * targetRing;
    
    // Premultiplied alpha output required by SwiftUI shaders
    float finalAlpha = clamp(outerMask * mix(0.38, 0.88, activeMix), 0.0, 1.0);
    
    return half4(half3(finalRGB * finalAlpha), half(finalAlpha));
}
