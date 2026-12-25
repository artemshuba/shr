// The packets of twinfeeler.c and acid.c. uv1.x tells them apart: 0 adds a plain color, 1 adds a texture and 2 takes it
// away. The mesh keeps the order in which the PS1 draws them.
fragment float4 larva_marks(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                            constant ShaderMaterialFrame& frame [[buffer(1)]],
                            constant ShaderMaterialParameters& params [[buffer(5)]],
                            texture2d<float> sprites [[texture(18)]]) {
    int kind = int(round(in.uv1.x));
    float3 color = in.color.rgb;
    if (kind != 0) {
        uint2 size = uint2(sprites.get_width(), sprites.get_height());
        float4 texel = sprites.read(min(uint2(in.uv * float2(size)), size - 1));
        if (texel.a == 0.0f) discard_fragment();
        color *= round(texel.rgb * 31.0f) * 8.0f;
    } else {
        color *= 255.0f;
    }

    // In 8-bit levels, less what the dither and the five bits of a channel take on average.
    float3 change = max(min(color, 255.0f) - 4.0f, 0.0f) / 248.0f;
    float3 behind = combat_encode(combat_display(previous.rgb, frame));
    // The brightness screen comes last on the PS1, so nothing gets darker than it. vector0.x has its level.
    float3 rgb = kind == 2 ? max(behind - change, min(behind, params.vector0.x)) : behind + change;
    return float4(atomic_invert_view_transform(combat_decode(saturate(rgb)), frame), 1.0f);
}
