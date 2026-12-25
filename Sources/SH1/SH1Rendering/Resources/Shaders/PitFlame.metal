// The burning pit in Enhanced, as layers through a volume of flames. Follows Fire.metal, whose noise it uses.
// Everything is in metres around the middle of the pit on the floor.
constant float pitBase = 0.45f;
constant float pitHeight = 3.0f;
constant float pitRadius = 0.62f;

inline float pit_noise(float3 p) {
    // Two slices of the flat noise make a solid one.
    float level = floor(p.z), t = p.z - level;
    t = t * t * (3.0f - 2.0f * t);
    return mix(fire_noise(p.xy + level * float2(37.0f, 17.0f)), fire_noise(p.xy + (level + 1.0f) * float2(37.0f, 17.0f)), t);
}

// vector0 holds the time in seconds, the strength and what a layer adds. vector1 is the middle of the pit. The red of a
// vertex multiplies what its layer adds.
fragment float4 pit_flame(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                          constant ShaderMaterialFrame& frame [[buffer(1)]],
                          constant ShaderMaterialParameters& params [[buffer(5)]]) {
    float time = params.vector0.x, strength = params.vector0.y, share = params.vector0.z * in.color.x;
    float3 p = in.worldPos - params.vector1.xyz;
    float rise = (p.y - pitBase) / pitHeight;
    if (rise <= 0.0f || rise >= 1.0f) discard_fragment();

    // The flames sway more the higher they are.
    float2 sway = float2(sin(p.y * 2.3f - time * 5.1f) + 0.6f * sin(p.y * 4.1f - time * 8.3f + 1.0f),
                         sin(p.y * 2.0f - time * 4.3f + 2.0f) + 0.6f * sin(p.y * 4.7f - time * 9.1f));
    float2 flat = p.xz + sway * 0.075f * rise;
    // Round at the bottom, then drawn together to a tip.
    float width = pitRadius * smoothstep(-0.10f, 0.16f, rise) * (1.12f - 0.68f * rise);
    float out = length(flat) / max(width, 1e-4f);
    float cold = 0.30f + 0.20f * out * out + 0.26f * rise * rise + 0.45f * smoothstep(0.8f, 1.0f, rise);

    // Wide waves bend the fine ones into tongues. All of them climb, the fine ones faster. A wave that cannot bring
    // enough heat any more ends the work here.
    if (cold >= 1.0f) discard_fragment();
    float3 q = float3(flat, p.y * 0.40f);
    float wide = pit_noise(q * 3.1f - float3(0, 0, time * 2.6f));
    float heat = 0.42f * wide - cold;
    if (heat <= -0.58f) discard_fragment();
    float3 bent = q + float3(wide - 0.5f, 0.5f - wide, 0) * 0.22f;
    // The ridges between the waves are the tongues.
    heat += 0.38f * (1.0f - abs(2.0f * pit_noise(bent * 7.5f + float3(19, 5, -time * 6.2f)) - 1.0f));
    if (heat <= -0.20f) discard_fragment();
    heat += 0.20f * pit_noise(bent * 17.0f + float3(3, 41, -time * 13.0f));
    float body = smoothstep(0.0f, 0.20f, heat);
    if (body <= 0.0f) discard_fragment();

    // Red at the rim and the tips, yellow inside and almost white low in the middle.
    float hot = saturate(heat * 2.6f + 0.25f * (1.0f - rise) - 0.15f);
    float3 color = mix(float3(0.62f, 0.05f, 0.003f), float3(1.0f, 0.24f, 0.012f), smoothstep(0.05f, 0.45f, hot));
    color = mix(color, float3(1.0f, 0.62f, 0.13f), smoothstep(0.45f, 1.0f, hot));
    float low = saturate(1.0f - 3.0f * rise);
    color = mix(color, float3(1.0f, 0.90f, 0.55f), body * low * (1.0f - smoothstep(0.1f, 0.9f, out)));

    // Screen blending does not depend on the order of the layers.
    float3 added = saturate(color * body * strength * share);
    float3 below = saturate(combat_encode(combat_display(previous.rgb, frame)));
    float3 rgb = 1.0f - (1.0f - below) * (1.0f - added);
    return float4(atomic_invert_view_transform(combat_decode(rgb), frame), 1.0f);
}

// A streak of light with a bright head and a tail that gets thin and dark. uv is the place on it in radii of the ember,
// and the color holds the heat and half its length.
fragment float4 pit_ember(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                          constant ShaderMaterialFrame& frame [[buffer(1)]]) {
    float heat = in.color.x, reach = in.color.y;
    float along = clamp(in.uv.x, -reach, reach);
    float head = reach > 0.0f ? 0.5f + 0.5f * along / reach : 1.0f;
    float away = length(float2(in.uv.x - along, in.uv.y)) / mix(0.35f, 1.0f, head);
    // Far away a pixel is wider than the ember, which then covers a part of it.
    float width = max(1.0f, 0.6f * fwidth(in.uv.y));
    float core = exp(-away * away / (width * width)) * mix(0.15f, 1.0f, head) / sqrt(width);
    float halo = saturate(1.0f - length(float2(in.uv.x - reach, in.uv.y)) / 9.0f);
    halo *= halo * halo * 0.3f;

    float3 color = mix(float3(0.55f, 0.04f, 0.0f), float3(1.0f, 0.36f, 0.04f), smoothstep(0.0f, 0.45f, heat));
    color = mix(color, float3(1.0f, 0.86f, 0.52f), smoothstep(0.45f, 1.0f, heat));
    float3 added = saturate(color * (1.3f * core + halo) * smoothstep(0.0f, 0.3f, heat));
    if (all(added <= 0.002f)) discard_fragment();

    float3 below = saturate(combat_encode(combat_display(previous.rgb, frame)));
    float3 rgb = 1.0f - (1.0f - below) * (1.0f - added);
    return float4(atomic_invert_view_transform(combat_decode(rgb), frame), 1.0f);
}
