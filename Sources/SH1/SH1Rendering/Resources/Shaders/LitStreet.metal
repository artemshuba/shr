// Some of the disc's normals, a fifth of the Groaner's faces, lie on the inner side of the surface.
// Mirror those to the side on screen. The change is continuous where a smoothed normal crosses over.
inline float3 lit_normal(ShaderMaterialVertex in, float3 eye) {
    float3 normal = normalize(in.normal);
    float3 face = normalize(cross(dfdx(in.worldPos), dfdy(in.worldPos)));
    face = dot(face, eye - in.worldPos) < 0.0f ? -face : face;
    return normalize(normal - 2.0f * min(dot(normal, face), 0.0f) * face);
}

fragment float4 lit_street_surface(ShaderMaterialVertex in [[stage_in]],
                                   constant ShaderMaterialParameters& params [[buffer(5)]],
                                   texture2d<float> atlas [[texture(18)]],
                                   texture2d<float> detail [[texture(19)]],
                                   texture2d<float> wear [[texture(20)]],
                                   texture2d<float> layer [[texture(21)]]
                                   ATOMIC_SURFACE_LIGHTING_BINDINGS) {
    float4 texel = atlas.sample(textureSampler, in.uv);
    if (texel.a < params.vector1.w) discard_fragment();

    // The leading fields of both views of buffer 1 are the same.
    constant ShaderMaterialFrame& view = reinterpret_cast<constant ShaderMaterialFrame&>(frame);
    texel.rgb = street_color(texel.rgb, in, frame.cameraPositionAndTime.xyz, params,
                              atlas, detail, wear, layer);
    float3 normal = lit_normal(in, frame.cameraPositionAndTime.xyz);
    float3 sky = towardSky;
    float facing = dot(normal, sky);
    float visible = directional_shadow_visibility(in.worldPos, shadowTexture, shadowSampler, frame,
                                                  normal, sky, in.position.xy);
    // Hard shadows have no filter radius. The map still blurs their edge over its texels, so narrow it.
    if (frame.shadowParameters.y <= 0.0f) visible = smoothstep(0.35f, 0.65f, visible);
    // A surface edge-on to the sky has little of its light to lose, and its depth is least certain.
    float shadow = shadowDepth * (1.0f - visible) * smoothstep(0.0f, 0.4f, facing);
    float2 shade = params.vector3.w > 0.5f ? actorShade : streetShade;
    float light = mix(shade.x, shade.y, facing * 0.5f + 0.5f) * (1.0f - shadow);

    // Enhanced covers the whole street with the engine's distance fog. Keep the PS1 haze of the first metres below it,
    // because the texture is painted for that violet veil and looks green and dark without it.
    const float near_haze = 0.32f;
    bool distanceFog = params.vector3.z > 0.5f;
    float fog = opening_fog(in.worldPos, view, params);
    if (distanceFog) fog = min(fog, near_haze);
    float3 surface = texel.rgb * 248.0f * params.vector1.xyz * params.vector2.w * light * (1.0f - fog);
    float3 color = opening_linear(surface, params.vector0.xyz * fog, params.vector3.y);

    float3 albedo = opening_linear(texel.rgb * 248.0f, float3(0.0f));
    float3 unusedSum;
    float3 flash = additive_light_overlay(albedo, normal, in.worldPos, in.position, 1.0f, frame, lights,
                                          lightTileHeaders, lightTileIndices, pointShadowTexture,
                                          spotShadowTexture, rtShadowMask, textureSampler, shadowSampler,
                                          material.attenuation.w, unusedSum);
    color = saturate(color + flash * (1.0f - fog));
    float3 linear = atomic_invert_view_transform(color, view);
    return float4(distanceFog ? apply_fog(linear, in.worldPos, frame) : linear, 1.0f);
}
