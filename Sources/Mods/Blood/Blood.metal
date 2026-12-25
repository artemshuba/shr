// BloodShader.swift explains the vertices. The texture is CloudNoise.

constant float bloodNothing = 0.004f;
constant float splashLook = 1000.0f, mistLook = 2000.0f;

constexpr sampler bloodNoise(coord::normalized, address::repeat, filter::linear);

inline float3 blood_encode(float3 linear) {
    return select(1.055f * pow(linear, 1.0f / 2.4f) - 0.055f, linear * 12.92f, linear <= 0.0031308f);
}

// How much of a drop covers a point, with the light that it reflects in y. It is thick at its head on the right and
// ends in an uneven thread.
inline float2 drop_cover(float2 uv, float seed, texture2d<float> noise) {
    float side = uv.y * 2.0f - 1.0f;
    float ragged = noise.sample(bloodNoise, float2(uv.x * 0.12f + seed * 0.173f, seed * 0.419f)).g;
    float bend = (ragged - 0.5f) * (1.0f - uv.x) * 0.9f;
    float head = sqrt(saturate(1.0f - pow(saturate((uv.x - 0.7f) / 0.3f), 2.0f)));
    float width = head * mix(0.12f + 0.4f * ragged, 0.9f, smoothstep(0.1f, 0.8f, uv.x));
    float inside = width - abs(side - bend);
    float gloss = smoothstep(0.35f, 0.0f, length(float2((uv.x - 0.8f) * 2.2f, side + 0.35f)));
    return float2(saturate(0.5f + inside / max(fwidth(side), 1e-3f)), gloss);
}

// How much of the haze is left at a point. The noise bends the round shape first and then tears it.
inline float mist_density(float2 p, float2 place, float decay, texture2d<float> noise) {
    float2 bend = noise.sample(bloodNoise, place * 0.7f + 0.37f).rg - 0.5f;
    float2 bent = p + bend * 1.4f;
    float torn = noise.sample(bloodNoise, place * 2.0f + bend * 0.3f).r * 0.5f
               + noise.sample(bloodNoise, place * 7.0f).g * 0.5f;
    return saturate(1.0f - dot(bent, bent)) * saturate((torn - 0.3f - 0.25f * decay) * 2.8f);
}

inline float3 blood_hash(float2 cell) {
    float3 p = fract(float3(cell.xyx) * float3(0.1031f, 0.1030f, 0.0973f));
    p += dot(p, p.yxz + 33.33f);
    return fract((p.xxy + p.yzz) * p.zyx);
}

// Loose drops, one in most cells of a grid. They are smaller towards the outside, and shrink as the blood spreads.
inline float2 loose_drops(float2 p, float cells, float seed, float decay) {
    float2 place = p * cells, cell = floor(place);
    float cover = 0.0f, gloss = 0.0f;
    float blur = max(fwidth(place.x) + fwidth(place.y), 1e-3f) * 0.5f;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float2 near = cell + float2(x, y);
            float3 random = blood_hash(near + seed * 17.0f);
            float2 middle = near + 0.15f + 0.7f * random.xy;
            float away = length(middle) / cells;
            float size = 0.42f * random.z * random.z * saturate(1.15f - away) * (1.0f - 0.55f * decay);
            float2 offset = place - middle;
            float here = saturate(0.5f + (size - length(offset)) / blur) * saturate(size / blur);
            gloss = max(gloss, here * smoothstep(size * 0.7f, 0.0f, length(offset + float2(0.0f, size * 0.4f))));
            cover = max(cover, here);
        }
    }
    return float2(cover, gloss);
}

// The threads that a splash consists of at first. They get thinner and break up from the outside.
inline float splash_threads(float2 p, float2 place, float decay, texture2d<float> noise) {
    float2 bend = noise.sample(bloodNoise, place * 0.8f + 0.37f).rg - 0.5f;
    float coarse = noise.sample(bloodNoise, place * 2.2f + bend * 0.35f).r;
    float fine = noise.sample(bloodNoise, place * 5.5f + bend * 0.5f).g;
    // The lines along which the noise crosses its mean make a net.
    float net = 1.0f - abs(coarse * 0.7f + fine * 0.3f - 0.5f) * 5.0f;
    float torn = noise.sample(bloodNoise, place * 3.1f + 0.71f).g;
    float left = 1.05f - length(p + bend * 0.9f) - 0.5f * torn - 0.75f * decay;
    return net * 0.5f + left * 1.3f - 0.42f;
}

fragment float4 blood_surface(ShaderMaterialVertex in [[stage_in]],
                              constant ShaderMaterialFrame& frame [[buffer(1)]],
                              constant ShaderMaterialParameters& params [[buffer(5)]],
                              texture2d<float> noise [[texture(18)]],
                              depth2d<float> sceneDepth [[texture(32)]]) {
    float3 lit = in.color;
    float alpha = in.uv1.x;
    float softness = 0.02f;
    if (in.uv1.y < splashLook) {
        float2 cover = drop_cover(in.uv, floor(in.uv1.y), noise);
        alpha *= cover.x;
        lit = lit * (0.85f + 0.5f * cover.y) + max3(lit.r, lit.g, lit.b) * 0.35f * cover.y;
    } else {
        bool isMist = in.uv1.y >= mistLook;
        float2 p = in.uv * 2.0f - 1.0f;
        float edge = 1.0f - smoothstep(0.7f, 1.0f, dot(p, p));
        float seed = floor(in.uv1.y - (isMist ? mistLook : splashLook)), decay = fract(in.uv1.y);
        float angle = seed * 2.4f, c = cos(angle), s = sin(angle);
        float2 place = float2x2(float2(c, s), float2(-s, c)) * p * 0.17f + float2(seed * 0.137f, seed * 0.311f);
        if (isMist) {
            alpha *= mist_density(p, place, decay, noise) * edge * (1.0f - decay);
            softness = 0.12f;
        } else {
            float threads = splash_threads(p, place, decay, noise);
            float2 loose = loose_drops(p, 7.0f, seed, decay);
            float2 finest = loose_drops(p, 13.0f, seed + 3.0f, decay);
            float body = smoothstep(0.0f, max(fwidth(threads), 0.03f), threads);
            alpha *= max3(body, loose.x, finest.x) * edge * (1.0f - smoothstep(0.7f, 1.0f, decay));
            // Thin blood lets the light through, thick blood is dark.
            float thick = max(smoothstep(0.02f, 0.3f, threads), loose.x * 0.5f);
            lit = lit * mix(1.15f, 0.42f, thick) + max3(lit.r, lit.g, lit.b) * 0.3f * max(loose.y, finest.y);
        }
    }

    // It has no edge where it meets a wall or the viewer. A still has no depth to read.
    float here = distance(in.worldPos, frame.cameraPositionAndTime.xyz);
    float behind = atomic_scene_distance_behind(in.position, sceneDepth, frame, 1000.0f);
    alpha *= saturate((behind - here) / softness) * smoothstep(0.1f, 0.4f, here);
    if (alpha < bloodNothing) discard_fragment();

    float fog = opening_fog(in.worldPos, frame, params);
    float3 surface = blood_encode(max(lit, 0.0f)) * 248.0f;
    float3 color = opening_linear(surface * (1.0f - fog), params.vector0.xyz * fog, params.vector3.y);
    return float4(atomic_invert_view_transform(color, frame), alpha);
}
