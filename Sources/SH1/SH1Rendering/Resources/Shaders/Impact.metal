fragment float4 impact_surface(ShaderMaterialVertex in [[stage_in]],
                               constant ShaderMaterialFrame& frame [[buffer(1)]],
                               constant ShaderMaterialParameters& params [[buffer(5)]]) {
    float edge = 1.0f - smoothstep(0.1f, 1.0f, length(in.uv * 2.0f - 1.0f));
    bool dust = in.uv1.y > 0.5f && in.uv1.y < 1.5f;
    float alpha = in.uv1.x * (dust ? edge : 1.0f);
    if (alpha < 0.004f) discard_fragment();

    float fog = opening_fog(in.worldPos, frame, params) * (in.uv1.y > 1.5f ? 0.3f : 1.0f);
    float3 color = opening_linear(in.color * 248.0f * (1.0f - fog), params.vector0.xyz * fog, params.vector14.y);
    return float4(atomic_invert_view_transform(color, frame), alpha);
}
