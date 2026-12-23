// The parameters come from StreetAtmosphere.airParameters:
// vector0: haze rgb, fog density. vector1: zenith rgb, fog start. vector2: x and z point toward the sun, y is its
// strength. vector3: the sines between which the haze turns into the sky.
struct AirCorner {
    float2 corner [[attribute(3)]];
};

// The quad covers the screen in front of everything. Its node lies far away, so other transparent surfaces draw later.
vertex ShaderMaterialVertex street_air_screen(AirCorner in [[stage_in]]) {
    ShaderMaterialVertex out = {};
    out.position = float4(in.corner, 0.0f, 1.0f);
    out.uv = in.corner;
    return out;
}

inline float3 sky_radiance(float3 ray, constant ShaderMaterialParameters& params) {
    float side = dot(ray.xz, params.vector2.xz) * params.vector2.y;
    float height = smoothstep(params.vector3.x, params.vector3.y, ray.y);
    return mix(params.vector0.rgb, params.vector1.rgb * (1.0f + side), height);
}

// Half a step of the 8-bit display either way, in linear light. It hides the bands of the slow gradient.
inline float3 sky_dither(float2 pixel, float3 color) {
    float noise = fract(52.9829189f * fract(dot(floor(pixel), float2(0.06711056f, 0.00583715f)))) - 0.5f;
    return noise * (2.2f / 255.0f) * pow(max(color, 0.0f), 0.545f);
}

fragment float4 street_air(ShaderMaterialVertex in [[stage_in]],
                           constant ShaderMaterialFrame& frame [[buffer(1)]],
                           constant ShaderMaterialParameters& params [[buffer(5)]],
                           depth2d<float> sceneDepth [[texture(32)]]) {
    // A still has no depth to read. It keeps the flat fog.
    if (frame.sceneInputs.y < 0.5f) discard_fragment();

    const float sky_distance = 200.0f;
    float reach = min(atomic_scene_distance_behind(in.position, sceneDepth, frame, sky_distance), sky_distance);
    float3 eye = frame.cameraPositionAndTime.xyz;
    float2 uv = atomic_screen_uv(in.position, frame);
    float3 ray = normalize(atomic_world_position_from_depth(uv, 0.5f, frame) - eye);

    // The engine has already blended the surface toward the haze by this share.
    float depth = max(reach - params.vector1.w, 0.0f) * params.vector0.w;
    float fog = 1.0f - exp(-depth * depth);

    // Add what the sky differs from the haze, with as little coverage as an ordinary blend allows, so that a near
    // surface keeps its contrast. The blended color may not pass 1 in any channel.
    float3 haze = params.vector0.rgb, change = sky_radiance(ray, params) - haze;
    float3 needed = change / max(1.0f - haze, 0.01f);
    float coverage = saturate(max(mix(0.3f, 1.0f, pow(fog, 6.0f)), max3(needed.r, needed.g, needed.b)));
    float alpha = fog * coverage;
    if (alpha < 0.002f) discard_fragment();

    float3 color = haze + change / coverage;
    return float4(color + sky_dither(in.position.xy, color), alpha);
}
