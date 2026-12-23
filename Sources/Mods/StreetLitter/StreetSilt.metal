// Silt along the curbs, from the map of StreetGutters. An enhancement, not original behavior.
inline float silt_random(int2 cell) {
    uint hash = uint(cell.x) * 0x8da6b343u ^ uint(cell.y) * 0xd8163841u;
    hash = (hash ^ (hash >> 13)) * 0x5bd1e995u;
    return float((hash ^ (hash >> 15)) >> 8) / 16777216.0f;
}

// Fades to its mean where a pixel covers more than a cell, so that it never flickers in the distance.
inline float silt_noise(float2 position, float size, float footprint) {
    float2 point = position / size, cell = floor(point), t = smoothstep(0.0f, 1.0f, point - cell);
    int2 i = int2(cell);
    float value = mix(mix(silt_random(i), silt_random(i + int2(1, 0)), t.x),
                      mix(silt_random(i + int2(0, 1)), silt_random(i + int2(1, 1)), t.x), t.y);
    return mix(value, 0.5f, smoothstep(0.4f, 1.2f, footprint / size));
}

inline float3 street_silt(float3 base, ShaderMaterialVertex in, constant ShaderMaterialParameters& params,
                          texture2d<float> detailMap, texture2d<float> gutters) {
    constexpr sampler mapSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    constexpr sampler repeatSampler(coord::normalized, address::mirrored_repeat, filter::linear,
                                    mip_filter::linear, max_anisotropy(4));
    // Take the derivatives before any branch.
    float2 position = in.worldPos.xz, dx = dfdx(position), dy = dfdy(position);
    float footprint = sqrt(max(length(dx) * length(dy), 1e-12f));
    float4 area = params.vector12, scale = params.vector13;
    if (area.z == 0) return base;

    float2 uv = (position - area.xy) * area.zw;
    if (any(uv < 0.0f) || any(uv > 1.0f)) return base;

    float3 gutter = gutters.sample(mapSampler, uv, level(0)).rgb;
    float distance = gutter.r * scale.x, height = in.worldPos.y - (scale.y + gutter.g * scale.z);
    // The road only, not the side and top of the curb.
    float ground = smoothstep(0.7f, 0.9f, normalize(in.normal).y) * (1.0f - smoothstep(0.03f, 0.045f, abs(height)));
    if (distance >= scale.x * 0.98f || ground == 0) return base;

    // A thin line everywhere, and tongues that reach into the road where much has gathered.
    float ragged = silt_noise(position, 0.17f, footprint) - 0.5f + 0.5f * (silt_noise(position, 0.05f, footprint) - 0.5f);
    float width = 0.06f + 0.84f * gutter.b;
    float depth = 1.0f - (distance + ragged * (0.06f + 0.4f * width)) / width;

    // It fills the gaps first. The stones stand out until it lies deep.
    float4 layer = params.vector4; // mode, plane, detail period (m), neutral sample
    float stone = 0.5f;
    if (layer.z > 0) {
        float2 grain = position / layer.z;
        stone = saturate(0.5f + 2.2f * (detailMap.sample(repeatSampler, grain,
                                                         gradient2d(dx / layer.z, dy / layer.z)).g - layer.w));
    }
    float cover = smoothstep(stone * 0.75f - 0.12f, stone * 0.75f + 0.22f, depth) * ground;

    // Wet sand and rot, with grit in it.
    float grit = silt_noise(position, 0.006f, footprint), clump = silt_noise(position, 0.028f, footprint);
    float3 silt = mix(float3(0.080f, 0.073f, 0.067f), float3(0.128f, 0.115f, 0.101f), clump);
    silt *= 0.72f + 0.4f * grit + 0.32f * stone;
    silt += 0.07f * smoothstep(0.86f, 0.95f, silt_noise(position + 7.3f, 0.011f, footprint));
    return mix(base, silt, cover * mix(0.7f, 0.94f, saturate(depth * 1.6f)));
}
