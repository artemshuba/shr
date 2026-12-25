// GunfireShader.swift explains the vertices. The texture is CloudNoise.

// Less than this adds nothing to a black picture. Cutting off more would leave an outline there.
constant float gunfireNothing = 0.0003f;
constant float glowLook = -2.5f, burstLook = -1.5f;

constexpr sampler gunfireNoise(coord::normalized, address::repeat, filter::linear);

inline float3 gunfire_encode(float3 linear) {
    return select(1.055f * pow(linear, 1.0f / 2.4f) - 0.055f, linear * 12.92f, linear <= 0.0031308f);
}

// A color between white and deep orange, from the hottest gas at 1 to the coldest at 0.
inline float3 flame_color(float heat) {
    float3 color = mix(float3(0.85f, 0.16f, 0.02f), float3(1.0f, 0.5f, 0.12f), smoothstep(0.0f, 0.45f, heat));
    return mix(color, float3(1.0f, 0.93f, 0.72f), smoothstep(0.4f, 0.85f, heat));
}

// The heat of a tongue of flame along x, from the muzzle at 0 to the tip at 1.
inline float jet_heat(float2 uv, float seed, float age, texture2d<float> noise) {
    float x = uv.x, side = abs(uv.y * 2.0f - 1.0f);
    float ragged = noise.sample(gunfireNoise, float2(x * 0.35f - age * 0.3f, uv.y * 0.22f) + seed * 7.31f).r;
    float fine = noise.sample(gunfireNoise, float2(x * 0.9f - age * 0.6f, uv.y * 0.5f) + seed * 3.17f).g;
    float width = pow(x + 0.02f, 0.4f) * pow(1.0f - x, 0.75f) * (0.55f + 0.9f * ragged);
    float inside = 1.0f - side / max(width, 1e-3f);
    // The flame breaks up from its tip.
    float broken = saturate(1.4f - (x + age) * fine * 1.6f);
    return saturate(inside * 1.5f) * broken;
}

// The heat of the star around the muzzle.
inline float burst_heat(float2 uv, float seed, float age, texture2d<float> noise) {
    float2 p = uv * 2.0f - 1.0f;
    float away = length(p);
    float2 around = p / max(away, 1e-3f);
    float rays = noise.sample(gunfireNoise, around * 0.16f + seed * 5.73f).g;
    float torn = noise.sample(gunfireNoise, p * 0.2f + seed * 2.39f).r;
    float reach = 0.25f + 0.85f * rays * rays + 0.15f * age;
    return saturate((1.0f - away / reach) * 1.4f) * saturate(0.45f + torn);
}

inline float4 flame_surface(ShaderMaterialVertex in, float fog, texture2d<float> noise) {
    float strength = in.uv1.x, seed = in.color.x, age = in.color.y;
    if (in.uv1.y < glowLook) {
        float2 p = in.uv * 2.0f - 1.0f;
        float edge = saturate(1.0f - dot(p, p));
        return float4(1.0f, 0.5f, 0.18f, 0.09f * strength * pow(edge, 6.0f));
    }

    bool isBurst = in.uv1.y < burstLook;
    float heat = isBurst ? burst_heat(in.uv, seed, age, noise) : jet_heat(in.uv, seed, age, noise);
    // It cools down as it fades. A flame shines through most of the fog.
    return float4(flame_color(heat * (0.55f + 0.45f * strength)),
                  smoothstep(0.02f, 0.35f, heat) * smoothstep(0.0f, 0.35f, strength) * (1.0f - 0.3f * fog));
}

// The density of a puff at a point of its quad. The noise bends the round shape first, so that no puff has an outline
// of its own, then tears holes into it. An old puff consists of threads.
inline float puff_density(float2 p, float2 place, float decay, texture2d<float> noise) {
    float2 bend = noise.sample(gunfireNoise, place * 0.6f + 0.37f).rg - 0.5f;
    float2 bent = p + bend * (1.1f + 0.6f * decay);
    float body = 1.0f - smoothstep(0.0f, 1.0f, dot(bent, bent));

    float coarse = noise.sample(gunfireNoise, place + bend * 0.1f).r;
    float fine = noise.sample(gunfireNoise, place * 2.7f + bend * 0.25f + float2(0.0f, -decay * 0.15f)).g;
    float torn = coarse * 0.6f + fine * 0.4f;
    return body * saturate((torn - 0.24f - 0.3f * decay) / (0.45f - 0.1f * decay));
}

inline float4 smoke_surface(ShaderMaterialVertex in, constant ShaderMaterialFrame& frame,
                            constant ShaderMaterialParameters& params, float fog, texture2d<float> noise) {
    float2 p = in.uv * 2.0f - 1.0f;
    float edge = 1.0f - smoothstep(0.6f, 1.0f, dot(p, p));
    if (edge <= 0.0f) discard_fragment();

    float seed = floor(in.uv1.y), decay = fract(in.uv1.y);
    float angle = seed * 2.4f, c = cos(angle), s = sin(angle);
    float2x2 turn = float2x2(float2(c, s), float2(-s, c));
    // The picture grows more slowly than the puff, so the clouds in it seem to unfold.
    float2 center = float2(seed * 0.137f, seed * 0.311f - decay * 0.06f);
    float scale = 0.15f + 0.06f * decay;
    float density = puff_density(p, turn * p * scale + center, decay, noise);
    float alpha = in.uv1.x * density * edge;
    if (alpha < gunfireNothing) discard_fragment();

    // The light comes from above. Where the smoke gets thicker upwards, it lies in its own shade.
    float2 above = p + float2(0.0f, -0.22f);
    float cover = puff_density(above, turn * above * scale + center, decay, noise);
    float shade = clamp(0.92f - 0.7f * (cover - density) - 0.12f * p.y, 0.5f, 1.2f);
    float3 surface = gunfire_encode(max(in.color * shade, 0.0f)) * 248.0f;
    float3 color = opening_linear(surface * (1.0f - fog), params.vector0.xyz * fog, params.vector3.y);
    return float4(color, alpha);
}

fragment float4 gunfire_surface(ShaderMaterialVertex in [[stage_in]],
                                constant ShaderMaterialFrame& frame [[buffer(1)]],
                                constant ShaderMaterialParameters& params [[buffer(5)]],
                                texture2d<float> noise [[texture(18)]],
                                depth2d<float> sceneDepth [[texture(32)]]) {
    float fog = opening_fog(in.worldPos, frame, params);
    bool isSmoke = in.uv1.y > 0.0f;
    float4 color = isSmoke ? smoke_surface(in, frame, params, fog, noise) : flame_surface(in, fog, noise);

    // Smoke has no edge where it meets a wall or the viewer. A still has no depth to read.
    float here = distance(in.worldPos, frame.cameraPositionAndTime.xyz);
    float behind = atomic_scene_distance_behind(in.position, sceneDepth, frame, 1000.0f);
    color.a *= saturate((behind - here) / (isSmoke ? 0.2f : 0.05f)) * smoothstep(0.15f, 0.7f, here);
    if (color.a < gunfireNothing) discard_fragment();

    return float4(atomic_invert_view_transform(color.rgb, frame), color.a);
}
