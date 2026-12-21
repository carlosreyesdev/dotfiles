#language slang 2026
// Rounded window corners with a focus-aware border independent of OS decorations.
// Parameters are configured via rounded-border.pipeline.

import kitty_custom_shader_types;

// Corner radius and border width in physical pixels.
static const float CORNER_RADIUS = 12.0;
static const float BORDER_WIDTH = 1.5;

// Border color in linear RGB.
static const float3 BORDER_COLOR = float3(0.0176, 0.0331, 0.0513);

// When true, swaps the inactive border painted by pass 0 for BORDER_COLOR
// without double-applying outer corner anti-aliasing.
static const bool IS_ACTIVE_PASS = false;
static const float3 INACTIVE_COLOR = float3(0.0176, 0.0331, 0.0513);

float
rounded_box_sdf(float2 p, float2 half_size, float radius) {
    float2 q = abs(p) - (half_size - radius);
    return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

public float4
fragment_main(float4 color, KittyTextures t, KittyCustomShaderData d) {
    float2 size = max(float2(d.viewport_size_pixels), float2(1.0));
    float2 half_size = size * 0.5;
    float radius = clamp(CORNER_RADIUS, 0.0, min(half_size.x, half_size.y));

    float2 p = (t.pos - 0.5) * size;
    float dist = rounded_box_sdf(p, half_size, radius);

    // 1.0 inside the rounded window, 0.0 outside, with 1px anti-aliasing on arcs.
    float outer_cov = 1.0 - smoothstep(-0.5, 0.5, dist);
    if (outer_cov <= 0.0) return float4(0.0, 0.0, 0.0, 0.0);

    float inner_cov = 1.0 - smoothstep(-BORDER_WIDTH - 0.5, -BORDER_WIDTH + 0.5, dist);
    float border_mix = BORDER_WIDTH > 0.0 ? (1.0 - inner_cov) : 0.0;

    if (IS_ACTIVE_PASS) {
        if (border_mix <= 0.0) return color;
        if (inner_cov <= 0.0) return float4(BORDER_COLOR, outer_cov);
        float3 rgb = saturate(color.rgb + border_mix * (BORDER_COLOR - INACTIVE_COLOR));
        return float4(rgb, color.a);
    }

    float3 rgb = lerp(color.rgb, BORDER_COLOR, border_mix);
    float a = lerp(color.a, 1.0, border_mix) * outer_cov;
    return float4(rgb, a);
}
