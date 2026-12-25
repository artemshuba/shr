// The walls and the floor of the boiler room in Enhanced, with the light, reflection, falloff and shadows of the engine's
// own material. A workaround: the engine leaves out what a frame does not use, but not for a material with an opacity
// threshold, like all of the disc's. It then takes two to four times as long for the same picture.

/// Less light than this, before the color of the surface, needs no shadow. A dark texel shows half a level of it.
constant float pitFaintest = 0.002f;
/// The reflection of `Stage.litTexture`: its strength of 0.1 and its roughness of 0.9.
constant float3 pitReflectance = 0.008f;
constant float pitRoughness = 0.9f;

fragment float4 pit_surface(ShaderMaterialVertex in [[stage_in]], bool isFront [[front_facing]],
                            constant ShaderMaterialParameters& params [[buffer(5)]],
                            texture2d<float> atlas [[texture(18)]] ATOMIC_SURFACE_LIGHTING_BINDINGS) {
    float4 texel = atlas.sample(textureSampler, in.uv);
    if (texel.a < params.vector1.w) discard_fragment();

    float3 normal = normalize(isFront ? in.normal : -in.normal);
    float3 toEye = normalize(frame.cameraPositionAndTime.xyz - in.worldPos);
    float3 diffuse = frame.ambientColorAndLightCount.rgb;
    float3 shine = 0.0f;
    float facing = max(dot(normal, toEye), 0.0f);
    uint count = uint(frame.ambientColorAndLightCount.w);
    for (uint i = 0; i < count; ++i) {
        constant SceneLight& light = lights[i];
        float3 way = light.positionAndType.xyz - in.worldPos;
        float distance = length(way);
        float3 toLight = way / max(distance, 1e-4f);
        float strength = max(dot(normal, toLight), 0.0f) * light.colorAndIntensity.w / pi
            * punctual_distance_attenuation(distance, light.directionAndRange.w, light.volumetricData.z);
        bool isSpot = light.positionAndType.w > 1.5f;
        if (isSpot) {
            float along = dot(normalize(light.directionAndRange.xyz), -toLight);
            strength *= smoothstep(light.shadowData.w, light.shadowData.z, along);
        }
        if (strength <= pitFaintest) continue;

        if (isSpot && light.shadowData.y >= 0.0f) {
            strength *= sample_spot_shadow(in.worldPos, normal, toLight, spotShadowTexture, shadowSampler, frame,
                                           uint(light.shadowData.y), in.position.xy);
        } else if (!isSpot && light.shadowData.x >= 0.0f) {
            strength *= sample_point_shadow(in.worldPos, normal, light.positionAndType.xyz, light.directionAndRange.w,
                                            uint(light.shadowData.x), frame, pointShadowTexture, textureSampler,
                                            in.position.xy);
        }
        float3 color = light.colorAndIntensity.rgb * strength;
        float incidence = dot(normal, toLight);
        float3 middle = normalize(toLight + toEye);
        float3 reflected = fresnel_schlick(max(dot(middle, toEye), 0.0f), pitReflectance);
        float lobe = distribution_ggx(max(dot(normal, middle), 0.0f), pitRoughness)
            * geometry_smith(facing, incidence, pitRoughness) / max(4.0f * facing * incidence, 1e-4f);
        diffuse += color * (1.0f - reflected);
        // The strength holds the share of a diffuse surface already.
        shine += color * reflected * lobe * pi;
    }

    float3 albedo = select(pow((texel.rgb + 0.055f) / 1.055f, 2.4f), texel.rgb / 12.92f, texel.rgb <= 0.04045f);
    float3 lit = apply_fog(albedo * diffuse + shine, in.worldPos, frame);
    return float4(apply_view_transform(lit, frame), 1.0f);
}
