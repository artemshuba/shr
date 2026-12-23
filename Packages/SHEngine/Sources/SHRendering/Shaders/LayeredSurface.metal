// Parameter layout is shared with LayeredMaterial.bind. The host supplies a mask
// in [0,1] and the base color in the space where it wants the contrast applied.
inline float3 layered_color(float3 base, float weight, float3 position, float3 eye,
                            constant ShaderMaterialParameters& params,
                            texture2d<float> detailMap, texture2d<float> wearMap) {
    constexpr sampler repeatSampler(coord::normalized, address::mirrored_repeat, filter::linear,
                                    mip_filter::linear, max_anisotropy(4));
    float4 layer = params.vector4; // mode, plane, detail period (m), neutral sample
    float2 p = layer.y == 0 ? position.xz : (layer.y == 1 ? position.xy : position.yz);
    float2 uv = p / layer.z;
    float detail = detailMap.sample(repeatSampler, uv).g;
    float grainDelta = detail - layer.w;
    float3 fine = base * (1.0f + grainDelta * mix(params.vector5.y, params.vector5.x, weight));
    float4 wear = params.vector6; // period (m), contrast, fracture strength, desaturation
    if (layer.x == 1 || wear.x == 0) return fine;

    // Crossfade into a rotated copy near tile edges so cracks can span the seam.
    float2 large = p / wear.x + float2(0.37f, 0.29f);
    float2 edge = abs(fract(large) - 0.5f);
    float seam = smoothstep(0.35f, 0.49f, max(edge.x, edge.y));
    float2 other = float2(large.y, -large.x) + 0.5f;
    float worn = mix(wearMap.sample(repeatSampler, large).g, wearMap.sample(repeatSampler, other).g, seam);
    float fracture = 1.0f - smoothstep(0.20f, 0.36f, worn);

    // Approximate a damp sheen from the projected slope. This leaves lighting normals alone.
    float4 surface = params.vector7; // grain, slope contrast, moisture period (m), darkening
    float2 patch = float2(dot(p, float2(0.8f, 0.6f)), dot(p, float2(-0.6f, 0.8f))) / surface.z;
    float moisture = wearMap.sample(repeatSampler, patch, level(4)).g;
    float damp = 1.0f - smoothstep(0.400f, 0.446f, moisture + 0.06f * grainDelta);
    float2 slope = float2(detailMap.sample(repeatSampler, uv, int2(1, 0)).g,
                          detailMap.sample(repeatSampler, uv, int2(0, 1)).g) - detail;
    float3 normal = normalize(float3(-slope.x, 1.0f, -slope.y));
    float3 view = normalize(eye - position);
    if (layer.y == 1) view = float3(view.x, abs(view.z), view.y);
    if (layer.y == 2) view = float3(view.y, abs(view.x), view.z);
    float grazing = 1.0f - saturate(dot(normal, view));
    float sheen = damp * (0.024f + params.vector8.x * grazing * grazing);
    float weather = clamp(1.0f + wear.y * (worn - layer.w), 0.55f, 1.25f);
    float3 tint = mix(base, float3(dot(base, float3(0.3f, 0.6f, 0.1f))), wear.w);
    float relief = 1.0f + surface.x * grainDelta + surface.y * (slope.x - slope.y);
    float3 result = tint * relief * weather * (1.0f - surface.w * damp) + sheen * float3(0.87f, 0.89f, 1.0f);
    return mix(fine, result * (1.0f - fracture * wear.z), weight);
}
