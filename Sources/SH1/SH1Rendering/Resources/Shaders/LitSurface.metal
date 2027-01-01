// The engine's own material for a surface that a shader of the game colors: the texture of the disc, or what a mod draws in
// its place. See `street_color` in StreetSurface.metal.

// func_80057658 gives some light to every surface in the flashlight, also to one that faces away. A light of the engine
// leaves such a surface black.

// The levels of the original are in 1/128 of a texel's color on the screen.
constant float lampWhole = 128.0f;
constant float lampRestLimit = 48.0f;
constant float lampGamma = 2.2f;

// What the lamp leaves whatever way a surface faces, in linear light. See `lamp_glow` in OpeningFog.metal.
inline float3 lamp_rest(float3 position, constant ShaderMaterialParameters& params) {
    float3 ray = position - params.vector2.xyz;
    float3 beam = params.vector15.xyz;
    float square = max(dot(ray, ray), 1e-4f);
    float along = max(256.0f * dot(ray, beam) / square, 0.0f);
    float near = 256.0f * length(beam) / square;
    return pow(min(along / 2.0f + near / 4.0f, lampRestLimit) / lampWhole, lampGamma) * lampColor;
}

// The channels are those of `Stage.litTexture`.
inline AtomicSurface lit_surface_channels(float3 color, ShaderMaterialVertex in, bool isFront) {
    AtomicSurface surface;
    color = saturate(color);
    surface.baseColor = select(pow((color + 0.055f) / 1.055f, 2.4f), color / 12.92f, color <= 0.04045f);
    surface.opacity = 1.0f;
    surface.normal = isFront ? in.normal : -in.normal;
    surface.roughness = 0.9f;
    surface.metallic = 0.0f;
    surface.specular = 0.1f;
    surface.clearcoat = 0.0f;
    surface.clearcoatRoughness = 0.0f;
    surface.ambientOcclusion = 1.0f;
    surface.emission = 0.0f;
    return surface;
}

fragment float4 lit_surface(ShaderMaterialVertex in [[stage_in]], bool isFront [[front_facing]],
                            constant ShaderMaterialParameters& params [[buffer(5)]],
                            texture2d<float> atlas [[texture(18)]],
                            texture2d<float> detail [[texture(19)]],
                            texture2d<float> wear [[texture(20)]],
                            texture2d<float> layer [[texture(21)]] ATOMIC_SURFACE_LIGHTING_BINDINGS) {
    float4 texel = atlas.sample(textureSampler, in.uv);
    if (texel.a < params.vector1.w) discard_fragment();

    float3 color = street_color(texel.rgb, in, frame.cameraPositionAndTime.xyz, params, atlas, detail, wear, layer);
    AtomicSurface surface = lit_surface_channels(color, in, isFront);
    return atomic_shade_surface(surface, in ATOMIC_SURFACE_LIGHTING_ARGS);
}

fragment float4 lamp_room_surface(ShaderMaterialVertex in [[stage_in]], bool isFront [[front_facing]],
                                  constant ShaderMaterialParameters& params [[buffer(5)]],
                                  texture2d<float> atlas [[texture(18)]],
                                  texture2d<float> detail [[texture(19)]],
                                  texture2d<float> wear [[texture(20)]],
                                  texture2d<float> layer [[texture(21)]] ATOMIC_SURFACE_LIGHTING_BINDINGS) {
    float4 texel = atlas.sample(textureSampler, in.uv);
    if (texel.a < params.vector1.w) discard_fragment();

    float3 color = street_color(texel.rgb, in, frame.cameraPositionAndTime.xyz, params, atlas, detail, wear, layer);
    AtomicSurface surface = lit_surface_channels(color, in, isFront);
    surface.emission = surface.baseColor * lamp_rest(in.worldPos, params);
    return atomic_shade_surface(surface, in ATOMIC_SURFACE_LIGHTING_ARGS);
}
