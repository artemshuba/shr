// Stage puts the layer of a RoomDetail into texture 19 and its coordinates into uv1. vector4.x is its strength, and zero
// while it is hidden.
inline float3 room_detail(float3 base, ShaderMaterialVertex in, float3 eye,
                          constant ShaderMaterialParameters& params, texture2d<float> atlas,
                          texture2d<float> detail, texture2d<float> wear) {
    if (params.vector4.x <= 0.0f) return base;

    // A replacement supplies display RGB before lighting. The caller still tests the disc alpha.
    if (params.vector4.y > 0.0f) {
        constexpr sampler color(filter::linear, mip_filter::linear, address::clamp_to_edge);
        return detail.sample(color, in.uv1).rgb;
    }

    constexpr sampler layer(filter::linear, mip_filter::linear, address::repeat);
    // The layer multiplies linear light, and `base` is a display color.
    return base * pow(detail.sample(layer, in.uv1).rgb * params.vector4.x, 1.0f / 2.2f);
}
