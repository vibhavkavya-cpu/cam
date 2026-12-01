#include <metal_stdlib>
#include <CoreImage/CoreImage.h>
using namespace metal;

extern "C" {
    namespace coreimage {
        
        // 1. Focus Peaking Kernel (Sobel Edge Detection -> iOS Yellow/Green Highlight)
        float4 focusPeaking(sampler src, float threshold, float4 highlightColor) {
            float2 dc = src.coord();
            float2 dx = float2(1.5, 0.0);
            float2 dy = float2(0.0, 1.5);
            
            float tl = dot(src.sample(src.transform(dc - dx - dy)).rgb, float3(0.299, 0.587, 0.114));
            float t  = dot(src.sample(src.transform(dc - dy)).rgb,      float3(0.299, 0.587, 0.114));
            float tr = dot(src.sample(src.transform(dc + dx - dy)).rgb, float3(0.299, 0.587, 0.114));
            float l  = dot(src.sample(src.transform(dc - dx)).rgb,      float3(0.299, 0.587, 0.114));
            float r  = dot(src.sample(src.transform(dc + dx)).rgb,      float3(0.299, 0.587, 0.114));
            float bl = dot(src.sample(src.transform(dc - dx + dy)).rgb, float3(0.299, 0.587, 0.114));
            float b  = dot(src.sample(src.transform(dc + dy)).rgb,      float3(0.299, 0.587, 0.114));
            float br = dot(src.sample(src.transform(dc + dx + dy)).rgb, float3(0.299, 0.587, 0.114));
            
            float gx = -tl - 2.0 * l - bl + tr + 2.0 * r + br;
            float gy = -tl - 2.0 * t - tr + bl + 2.0 * b + br;
            float edge = sqrt(gx * gx + gy * gy);
            
            float4 base = src.sample(src.transform(dc));
            if (edge > threshold) {
                return mix(base, highlightColor, 0.85);
            }
            return base;
        }
        
        // 2. Highlight Clipping ("Zebra" Stripes) Overlay
        float4 highlightZebra(sampler src, float time) {
            float2 dc = src.coord();
            float4 color = src.sample(src.transform(dc));
            float luma = dot(color.rgb, float3(0.2126, 0.7152, 0.0722));
            
            if (luma > 0.96) {
                float stripe = sin((dc.x + dc.y) * 0.45 + time * 6.0);
                if (stripe > 0.0) {
                    return float4(1.0, 0.8, 0.0, 1.0);
                }
            }
            return color;
        }
        
        // 3. Vintage Sensor Response: Soft Highlight Roll-off + Organic Luminance Grain
        float4 vintageSensorGrainAndRolloff(sampler src, float grainAmount, float seed, float softRolloff) {
            float2 uv = src.coord();
            float4 s = src.sample(src.transform(uv));
            float3 col = s.rgb;
            
            if (softRolloff > 0.0) {
                col = col / (1.0 + col * softRolloff) * (1.0 + softRolloff);
            }
            
            float n = fract(sin(dot(uv + seed, float2(12.9898, 78.233))) * 43758.5453);
            float n2 = fract(sin(dot(uv * 1.37 - seed, float2(39.346, 11.135))) * 24634.6345);
            float gaussianGrain = (n + n2 - 1.0) * grainAmount;
            
            float luma = dot(col, float3(0.299, 0.587, 0.114));
            float shadowWeight = smoothstep(1.0, 0.15, luma);
            col += gaussianGrain * shadowWeight;
            
            return float4(clamp(col, 0.0, 1.0), s.a);
        }
    }
}
