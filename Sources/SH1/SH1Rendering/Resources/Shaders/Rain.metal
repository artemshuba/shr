// The PS1 adds the sprite to the display color behind it. Reads that color from tile memory, like the combat
// particles, so that the black parts of a sprite change nothing, whatever fog the scene has.
fragment float4 rain_surface(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                             constant ShaderMaterialFrame& frame [[buffer(1)]],
                             texture2d<float> sprites [[texture(18)]]) {
    uint2 size = uint2(sprites.get_width(), sprites.get_height());
    uint2 texel = min(uint2(in.uv * float2(size)), size - 1);
    float3 added = sprites.read(texel).rgb * in.color.rgb * (255.0f / 248.0f);
    // A negative color of the vertices takes the sprite away from the picture.
    if (all(added == 0.0f)) discard_fragment();

    float3 rgb = saturate(combat_encode(combat_display(previous.rgb, frame)) + added);
    return float4(atomic_invert_view_transform(combat_decode(rgb), frame), 1.0f);
}
