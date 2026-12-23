fragment float4 opening_surface(ShaderMaterialVertex in [[stage_in]],
                                constant ShaderMaterialFrame& frame [[buffer(1)]],
                                constant ShaderMaterialParameters& params [[buffer(5)]],
                                texture2d<float> atlas [[texture(18)]],
                                texture2d<float> detail [[texture(19)]],
                                texture2d<float> wear [[texture(20)]],
                                texture2d<float> gutters [[texture(21)]],
                                sampler textureSampler [[sampler(0)]]) {
    float4 texel = atlas.sample(textureSampler, in.uv);
    if (texel.a < params.vector1.w) discard_fragment();

    texel.rgb = street_color(texel.rgb, in, frame.cameraPositionAndTime.xyz, params,
                              atlas, detail, wear, gutters);
    float fog = opening_fog(in.worldPos, frame, params);
    float3 surface = texel.rgb * 248.0f * params.vector1.xyz * (1.0f - fog);
    float3 linear = opening_linear(surface, params.vector0.xyz * fog);
    return float4(atomic_invert_view_transform(linear, frame), 1.0f);
}
