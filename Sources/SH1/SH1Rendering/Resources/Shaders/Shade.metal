// Screen_BackgroundMotionBlur takes whole RGB555 levels from the picture, which it draws again and again.
// func_800E74C4 of MAP6_S04 takes different ones from each channel.
fragment float4 screen_shade(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                             constant ShaderMaterialFrame& frame [[buffer(1)]],
                             constant ShaderMaterialParameters& params [[buffer(5)]]) {
    float3 behind = combat_encode(combat_display(previous.rgb, frame));
    // vector0.w has the level of the brightness screen if that comes last.
    float3 rgb = max(behind - params.vector0.xyz / 31.0f, min(behind, params.vector0.w / 31.0f));
    // vector1.x is what a fade takes, which leaves nothing in the end.
    rgb = max(rgb - params.vector1.x, 0.0f);
    return float4(atomic_invert_view_transform(combat_decode(rgb), frame), 1.0f);
}
