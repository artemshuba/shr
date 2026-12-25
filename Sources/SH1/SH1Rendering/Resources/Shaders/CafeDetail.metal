// CafeTextures puts its layer into texture 19 and the coordinates into uv1. vector4.x is above zero while it is shown.
inline float3 cafe_detail(float3 base, ShaderMaterialVertex in, float3 eye,
                          constant ShaderMaterialParameters& params, texture2d<float> atlas,
                          texture2d<float> detail, texture2d<float> wear) {
    if (params.vector4.x <= 0.0f) return base;

    constexpr sampler layer(filter::linear, mip_filter::linear, address::repeat);
    // The layer multiplies linear light, and `base` is a display color.
    return base * pow(detail.sample(layer, in.uv1).rgb * params.vector4.x, 1.0f / 2.2f);
}
