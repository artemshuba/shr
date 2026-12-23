// The selection of a palette happens once per triangle. Its UVs locate both
// the optional repaint and the features that need less wear.
inline float protected_disc(float2 pixel, float4 disc) {
    return disc.w > 0 ? smoothstep(disc.z, disc.w, distance(pixel, disc.xy)) : 1.0f;
}

inline float3 asphalt_detail(float3 base, ShaderMaterialVertex in, float3 eye,
                             constant ShaderMaterialParameters& params,
                             texture2d<float> atlas, texture2d<float> detail, texture2d<float> wear) {
    if (params.vector4.x == 0) return base;
    float4 page = params.vector9;
    float2 atlasPixel = in.uv * float2(atlas.get_width(), atlas.get_height());
    float2 pixel = fmod(atlasPixel, page.xy);
    float4 region = params.vector14;
    if (params.vector4.x == 1 && region.z > 0) {
        // Upscaled binds the repaint in the wear slot. At each mip, keep the full
        // filter footprint inside the current cell, including the coarser of the two levels.
        constexpr sampler s(address::clamp_to_edge, filter::linear, mip_filter::linear);
        float2 local = pixel - region.xy;
        float2 cell = floor(local / 32.0f);
        float2 uv = saturate((local - cell * 32.0f - 0.5f) / 31.0f);
        float side = float(wear.get_width()) * 32.0f / region.z;
        float footprint = max(length(dfdx(atlasPixel)), length(dfdy(atlasPixel))) / 31.0f;
        float lod = log2(clamp(footprint * side, 1.0f, side));
        float margin = 0.5f * exp2(ceil(lod)) / side;
        float2 coord = (cell + clamp(uv, margin, 1.0f - margin)) * 32.0f / region.zw;
        if (all(local >= 0.0f) && all(local < region.zw)) return wear.sample(s, coord, level(lod)).rgb;
        return base;
    }
    float weight = min(protected_disc(pixel, params.vector10), protected_disc(pixel, params.vector11));
    if (page.w > 0) weight *= 1.0f - smoothstep(page.z, page.w, base.g);
    return layered_color(base, weight, in.worldPos, eye, params, detail, wear);
}
