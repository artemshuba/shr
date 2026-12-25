// The lightning, the shock wave and the halo of the last boss. uv1.x tells the packets apart: 0 adds a plain color,
// 1 adds a texture and 2 covers the picture with one. vector0.x of the parameters smooths the texture for Enhanced.

// A texel in 8-bit levels, with nothing where the picture has a hole.
inline float4 storm_texel(texture2d<float> sprites, int2 at) {
    int2 size = int2(sprites.get_width(), sprites.get_height());
    float4 texel = sprites.read(uint2(clamp(at, int2(0), size - 1)));
    return float4(round(texel.rgb * 31.0f) * 8.0f, 1.0f) * step(0.5f, texel.a);
}

inline float4 storm_smooth(texture2d<float> sprites, float2 at) {
    float2 corner = floor(at - 0.5f), share = at - 0.5f - corner;
    int2 first = int2(corner);
    float4 top = mix(storm_texel(sprites, first), storm_texel(sprites, first + int2(1, 0)), share.x);
    float4 bottom = mix(storm_texel(sprites, first + int2(0, 1)), storm_texel(sprites, first + int2(1, 1)), share.x);
    return mix(top, bottom, share.y);
}

fragment float4 storm_light(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                            constant ShaderMaterialFrame& frame [[buffer(1)]],
                            constant ShaderMaterialParameters& params [[buffer(5)]],
                            texture2d<float> sprites [[texture(18)]]) {
    int kind = int(round(in.uv1.x));
    float3 color = in.color.rgb;
    if (kind == 0) {
        color *= 255.0f;
    } else {
        float2 at = in.uv * float2(sprites.get_width(), sprites.get_height());
        float4 texel = params.vector0.x > 0.5f ? storm_smooth(sprites, at) : storm_texel(sprites, int2(floor(at)));
        if (texel.a == 0.0f) discard_fragment();
        color *= texel.rgb;
    }

    // In 8-bit levels, less what the dither and the five bits of a channel take on average.
    float3 light = max(min(color, 255.0f) - 4.0f, 0.0f) / 248.0f;
    // The brightness screen comes last on the PS1, so it also lies over what covers the picture. vector0.y has its level.
    float3 rgb = kind == 2 ? light + params.vector0.y : combat_encode(combat_display(previous.rgb, frame)) + light;
    return float4(atomic_invert_view_transform(combat_decode(saturate(rgb)), frame), 1.0f);
}
