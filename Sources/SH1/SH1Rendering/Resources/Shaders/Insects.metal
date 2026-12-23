// The moths cover what is behind them, and the insects on the ground are taken away from it. Both happen before the
// PS1 lightens the whole picture, by vector0.x of a color.
fragment float4 insect_surface(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                               constant ShaderMaterialFrame& frame [[buffer(1)]],
                               constant ShaderMaterialParameters& params [[buffer(5)]],
                               texture2d<float> sprites [[texture(18)]]) {
    uint2 size = uint2(sprites.get_width(), sprites.get_height());
    uint2 texel = min(uint2(in.uv * float2(size)), size - 1);
    float4 sprite = sprites.read(texel);
    if (sprite.a == 0.0f) discard_fragment();

    float3 color = sprite.rgb * in.color.rgb * (255.0f / 248.0f);
    float lift = params.vector0.x;
    float3 behind = combat_encode(combat_display(previous.rgb, frame));
    bool isMoth = texel.y < size.y / 2;
    float3 rgb = isMoth ? saturate(color + lift) : max(behind - color, min(behind, lift));
    return float4(atomic_invert_view_transform(combat_decode(rgb), frame), 1.0f);
}
