// Screen_BackgroundMotionBlur takes whole RGB555 levels from the picture, which it draws again and again.
fragment float4 screen_shade(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                             constant ShaderMaterialFrame& frame [[buffer(1)]],
                             constant ShaderMaterialParameters& params [[buffer(5)]]) {
    float3 rgb = max(combat_encode(combat_display(previous.rgb, frame)) - params.vector0.x / 31.0f, 0.0f);
    return float4(atomic_invert_view_transform(combat_decode(rgb), frame), 1.0f);
}
