// The packets of fire.c. A flame adds a quarter of its color to the picture, texture page 0x6D, and a spark takes the
// mean of both, page 0x0D. The PS1 lightens the whole picture later, by vector0.x of a color.
fragment float4 pit_fire(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                         constant ShaderMaterialFrame& frame [[buffer(1)]],
                         constant ShaderMaterialParameters& params [[buffer(5)]],
                         texture2d<float> sprites [[texture(18)]]) {
    uint2 size = uint2(sprites.get_width(), sprites.get_height());
    float4 texel = sprites.read(min(uint2(in.uv * float2(size)), size - 1));
    if (texel.a == 0.0f) discard_fragment();

    // In 8-bit levels, less the mean of the dither pattern.
    float3 color = min(round(texel.rgb * 31.0f) * 8.0f * in.color.rgb, 255.0f) - 4.0f;
    float3 behind = combat_encode(combat_display(previous.rgb, frame));
    float3 rgb;
    if (in.uv1.x > 0.5f) {
        rgb = (behind + params.vector0.x + max(color, 0.0f) / 248.0f) * 0.5f;
    } else {
        // Only whole levels of 31 count, a quarter of them. The dither spreads the last step over eight 8-bit levels.
        float3 step = floor(color / 32.0f);
        float3 quarter = step + saturate((color - step * 32.0f - 24.0f) / 8.0f);
        rgb = behind + clamp(quarter, 0.0f, 7.0f) / 31.0f;
    }
    return float4(atomic_invert_view_transform(combat_decode(saturate(rgb)), frame), 1.0f);
}
