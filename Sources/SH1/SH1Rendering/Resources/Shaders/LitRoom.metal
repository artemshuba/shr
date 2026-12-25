// See LitStreet.metal: some of the disc's normals lie on the inner side of the surface.
inline float3 room_normal(ShaderMaterialVertex in, float3 eye) {
    float3 normal = normalize(in.normal);
    float3 face = normalize(cross(dfdx(in.worldPos), dfdy(in.worldPos)));
    face = dot(face, eye - in.worldPos) < 0.0f ? -face : face;
    return normalize(normal - 2.0f * min(dot(normal, face), 0.0f) * face);
}

// The textures hold dark corners and pools of light. Lifting the dark parts leaves less of both, and the drawing stays.
inline float3 room_unpaint(float3 color, float share) {
    const float middle = 0.1f;
    // With 5 bits per channel, the darkest colors of the PS1 are red and green noise.
    const float noise = 0.02f;
    float light = dot(color, float3(0.2126f, 0.7152f, 0.0722f));
    color = mix(float3(light), color, smoothstep(0.0f, noise, light) * 0.7f + 0.3f);
    return color * pow(middle / max(light, noise), share);
}

// The light of RoomProbes.swift. The levels of its grid stand side by side in the textures.
struct RoomLight {
    float3 color;
    float3 direction;
};

inline RoomLight room_light(float3 place, constant ShaderMaterialParameters& params, texture2d<float> colors,
                            texture2d<float> directions) {
    constexpr sampler smooth(filter::linear, address::clamp_to_edge, coord::normalized);
    float3 counts = params.vector6.xyz;
    float3 cell = clamp((place - params.vector5.xyz) * params.vector5.w, float3(0.0f), counts - 1.0f);
    float level = min(floor(cell.y), counts.y - 2.0f);
    float2 size = float2(counts.x * counts.y, counts.z);
    float2 low = (float2(level * counts.x + cell.x, cell.z) + 0.5f) / size;
    float2 high = low + float2(counts.x / size.x, 0.0f);
    float share = cell.y - level;
    return { mix(colors.sample(smooth, low).rgb, colors.sample(smooth, high).rgb, share),
             mix(directions.sample(smooth, low).xyz, directions.sample(smooth, high).xyz, share) };
}

// RoomProbes.share: how much more or less than the mean a surface receives.
inline float room_share(float3 direction, float3 normal) {
    float length = min(metal::length(direction), 1.0f);
    if (length < 0.001f) return 1.0f;
    float facing = saturate(0.5f + 0.5f * dot(direction, normal) / length);
    float power = 1.0f + 2.0f * length, even = (1.0f - length) / (1.0f + length);
    return even + (1.0f - even) * (power + 1.0f) * pow(facing, power);
}

// How much light a person leaves, see RoomShade.swift. The light comes from one main direction, and the more of it comes
// from elsewhere, the softer and weaker is the shadow.
inline float room_shade(float3 place, float3 direction, float4 person) {
    if (person.w <= person.z) return 1.0f;

    const float radius = 0.2f;
    float2 offset = person.xy - place.xz;
    float focus = saturate(length(direction));
    float reach = max(length(direction.xz), 0.001f);
    float2 way = direction.xz / reach;
    float along = dot(offset, way);
    float aside = length(offset - way * along);
    // Where the light that arrives here passes the person.
    float level = place.y + direction.y / reach * along;
    float blur = 0.1f + 0.35f * max(along, 0.0f);
    float shadow = (1.0f - smoothstep(radius - blur, radius + blur, aside)) * smoothstep(-radius, radius, along)
        * (1.0f - smoothstep(person.w - blur, person.w + blur, level)) * smoothstep(-0.2f, 0.1f, level - person.z)
        * radius / max(radius, blur);
    // Around the feet, light is missing from all sides.
    float contact = exp(-dot(offset, offset) / 0.08f) * exp(-max(place.y - person.z + 0.1f, 0.0f) * 5.0f);
    return (1.0f - 0.8f * focus * shadow) * (1.0f - 0.6f * contact);
}

fragment float4 lit_room_surface(ShaderMaterialVertex in [[stage_in]],
                                 constant ShaderMaterialParameters& params [[buffer(5)]],
                                 texture2d<float> atlas [[texture(18)]],
                                 texture2d<float> detail [[texture(19)]],
                                 texture2d<float> wear [[texture(20)]],
                                 texture2d<float> layer [[texture(21)]]
                                 ATOMIC_SURFACE_LIGHTING_BINDINGS) {
    float4 texel = atlas.sample(textureSampler, in.uv);
    if (texel.a < params.vector1.w) discard_fragment();

    float3 eye = frame.cameraPositionAndTime.xyz;
    texel.rgb = street_color(texel.rgb, in, eye, params, atlas, detail, wear, layer);

    AtomicSurface surface;
    surface.baseColor = room_unpaint(opening_linear(texel.rgb * 248.0f, float3(0.0f)), params.vector7.z);
    surface.opacity = 1.0f;
    surface.normal = room_normal(in, eye);
    surface.roughness = params.vector7.x;
    surface.metallic = 0.0f;
    surface.specular = params.vector7.y;
    surface.clearcoat = 0.0f;
    surface.clearcoatRoughness = 0.0f;
    surface.ambientOcclusion = 1.0f;

    // One step off the surface, all points around are in front of it.
    RoomLight light = room_light(in.worldPos + surface.normal / params.vector5.w, params, wear, layer);
    float shade = room_shade(in.worldPos, light.direction, params.vector8)
        * room_shade(in.worldPos, light.direction, params.vector9)
        * room_shade(in.worldPos, light.direction, params.vector10)
        * room_shade(in.worldPos, light.direction, params.vector11);
    surface.emission = surface.baseColor * light.color * room_share(light.direction, surface.normal) * shade;
    return atomic_shade_surface(surface, in ATOMIC_SURFACE_LIGHTING_ARGS);
}
