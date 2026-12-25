// The vertex stage of Atomic's AtomicVertexShader.h, which has no form for source compilation. Buffers 0 and 2 match it.
struct OpeningVertexIn {
    float3 position [[attribute(0)]];
    float3 color    [[attribute(1)]];
    float3 normal   [[attribute(2)]];
    float2 uv       [[attribute(3)]];
    float2 uv1      [[attribute(4)]];
};

struct OpeningDraw {
    float4x4 model;
    float3x3 normalMatrix;
    float4 clipControl;
};

// The two parts of func_80057658's light: a core that needs both the beam and the surface, and a glow around it.
inline float lamp_glow(float3 ray, float across, float3 beam) {
    float square = max(dot(ray, ray), 1e-4f);
    float along = clamp(256.0f * dot(ray, beam) / square, 0.0f, 2047.0f);
    float near = min(4096.0f, 256.0f * length(beam) / square);
    float core = max(0.0f, (along * across + across * near / 16.0f) / 32.0f - 16.0f);
    return core + min(48.0f, along / 2.0f + near / 4.0f);
}

// func_80057658: every corner of the street has its own level.
inline float street_level(float3 position, float3 normal, constant ShaderMaterialParameters& params) {
    float3 ray = position - params.vector2.xyz;
    float across = clamp(-256.0f * dot(normal, ray) / max(dot(ray, ray), 1e-4f), 0.0f, 2047.0f);
    float level = min(lamp_glow(ray, across, params.vector15.xyz) + params.vector2.w * 128.0f, params.vector15.w);
    return level < 8.0f ? 0.0f : level;
}

// BoneOrigins.swift packs two coordinates into each number.
inline float bone_coordinate(uint index, constant ShaderMaterialParameters& params) {
    constant float4* vectors = &params.vector5;
    float pair = vectors[index / 8][index / 2 % 4];
    return (index % 2 == 0 ? fmod(pair, 4096.0f) : floor(pair / 4096.0f)) / 512.0f - 4.0f;
}

// func_8005A478 and func_8005AA08: one light per bone, then its angle to each corner.
inline float body_level(uint bone, float3 normal, float4x4 model, constant ShaderMaterialParameters& params) {
    float3 origin = float3(bone_coordinate(bone * 3, params), bone_coordinate(bone * 3 + 1, params),
                           bone_coordinate(bone * 3 + 2, params));
    float3 ray = (model * float4(origin, 1.0f)).xyz - params.vector2.xyz;
    float distance = max(length(ray), 0.01f);
    float level = min(lamp_glow(ray, min(256.0f / distance, 2047.0f), params.vector15.xyz) / 2.0f,
                      params.vector15.w);
    float around = min(40.0f, level / 4.0f);
    return 2.0f * (level - around) * max(0.0f, -dot(normal, ray) / distance) + around + params.vector2.w * 128.0f;
}

// func_80057A3C and func_8005A838: an even light from one side, on top of what is everywhere.
inline float sun_level(float3 normal, constant ShaderMaterialParameters& params) {
    return min(128.0f * (max(0.0f, -dot(normal, params.vector15.xyz)) + params.vector2.w), 255.0f);
}

// The level of the lighter goes to the fragment stage in the tangent, which the disc's meshes do not have.
vertex ShaderMaterialVertex opening_vertex(OpeningVertexIn in [[stage_in]],
                                           constant ShaderMaterialFrame& frame [[buffer(1)]],
                                           device const OpeningDraw* draws [[buffer(2)]],
                                           constant ShaderMaterialParameters& params [[buffer(5)]],
                                           uint instance [[instance_id]]) {
    device const OpeningDraw& draw = draws[instance];
    float4 position = draw.model * float4(in.position, 1.0f);
    ShaderMaterialVertex out;
    out.position = frame.viewProj * position;
    out.worldPos = position.xyz;
    out.color = in.color;
    out.normal = unit_normal(draw.normalMatrix * in.normal);
    out.uv = in.uv;
    out.uv1 = in.uv1;

    float level = 128.0f;
    if (params.vector15.w > 0.0f) {
        level = params.vector3.w > 0.5f ? body_level(uint(in.uv1.x), out.normal, draw.model, params)
                                        : street_level(out.worldPos, out.normal, params);
    } else if (params.vector15.w < 0.0f) {
        level = sun_level(out.normal, params);
    }
    out.tangent = float4(level / 128.0f, 0.0f, 0.0f, 0.0f);
    return out;
}

fragment float4 opening_surface(ShaderMaterialVertex in [[stage_in]],
                                constant ShaderMaterialFrame& frame [[buffer(1)]],
                                constant ShaderMaterialParameters& params [[buffer(5)]],
                                texture2d<float> atlas [[texture(18)]],
                                texture2d<float> detail [[texture(19)]],
                                texture2d<float> wear [[texture(20)]],
                                texture2d<float> layer [[texture(21)]],
                                sampler textureSampler [[sampler(0)]]) {
    float4 texel = atlas.sample(textureSampler, in.uv);
    if (texel.a < params.vector1.w) discard_fragment();

    texel.rgb = street_color(texel.rgb, in, frame.cameraPositionAndTime.xyz, params,
                              atlas, detail, wear, layer);
    float fog = opening_fog(in.worldPos, frame, params);
    float3 surface = texel.rgb * 248.0f * params.vector1.xyz * in.tangent.x * (1.0f - fog);
    float3 linear = opening_linear(surface, params.vector0.xyz * fog, params.vector3.y);
    return float4(atomic_invert_view_transform(linear, frame), 1.0f);
}
