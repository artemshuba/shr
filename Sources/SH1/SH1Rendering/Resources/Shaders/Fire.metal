// The flame of the lighter in Enhanced. Everything is in metres around the middle of the picture.
constant float fireBase = -0.035f;
constant float fireHeight = 0.095f;
constant float fireHalfWidth = 0.0155f;
constant float fireGlowRadius = 0.075f;

// Repeats after 1024 cells, like the time that Swift passes in.
inline float fire_cell(int2 cell) {
    uint2 q = uint2(cell & 1023);
    uint n = q.x * 1597334677u ^ q.y * 3812015801u;
    n = (n ^ (n >> 15)) * 2246822519u;
    return float((n ^ (n >> 13)) & 0xffffu) / 65535.0f;
}

inline float fire_noise(float2 p) {
    int2 cell = int2(floor(p));
    float2 t = fract(p);
    t = t * t * (3.0f - 2.0f * t);
    float low = mix(fire_cell(cell), fire_cell(cell + int2(1, 0)), t.x);
    float high = mix(fire_cell(cell + int2(0, 1)), fire_cell(cell + int2(1, 1)), t.x);
    return mix(low, high, t.y);
}

// x is the time in seconds, y how far the tip leans to the right, z the strength and w the side of the picture.
fragment float4 lighter_fire(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                             constant ShaderMaterialFrame& frame [[buffer(1)]],
                             constant ShaderMaterialParameters& params [[buffer(5)]]) {
    float time = params.vector0.x, lean = params.vector0.y, strength = params.vector0.z;
    float2 p = float2(in.uv.x - 0.5f, 0.5f - in.uv.y) * params.vector0.w;

    // The tip rises and falls, and the waves in the flame travel upwards.
    float reach = fireHeight * (0.9f + 0.22f * fire_noise(float2(time * 2.0f, 7.0f)));
    float h = (p.y - fireBase) / reach;
    float rise = saturate(h);
    float sway = (fire_noise(float2(rise * 1.6f - time * 2.0f, 31.0f)) - 0.5f) * 0.016f
        + (fire_noise(float2(rise * 3.5f - time * 4.0f, 67.0f)) - 0.5f) * 0.006f;
    float x = p.x - (lean + sway) * pow(rise, 1.4f);

    // A drop: round at the wick, widest at a quarter of its height, then a long tip.
    float width = fireHalfWidth * 1.9f * pow(rise, 0.45f) * pow(1.0f - rise, 0.95f);
    float inside = h > 0.0f && h < 1.0f ? 1.0f - abs(x) / max(width, 1e-5f) : 0.0f;
    float body = smoothstep(0.0f, 0.45f, inside);
    float core = smoothstep(0.25f, 0.9f, inside) * smoothstep(0.1f, 0.35f, rise) * (1.0f - smoothstep(0.55f, 0.95f, rise));

    float3 color = mix(float3(1.0f, 0.42f, 0.07f), float3(1.0f, 0.72f, 0.26f), body);
    color = mix(color, float3(1.0f, 0.95f, 0.74f), core);
    // The gas burns blue and thin where it leaves the lighter.
    float gas = 1.0f - smoothstep(0.02f, 0.24f, rise);
    color = mix(color, float3(0.16f, 0.32f, 0.95f), gas);
    float3 fire = color * body * mix(1.0f, 0.45f, gas);

    float2 middle = p - float2(lean * 0.4f, fireBase + reach * 0.45f);
    float edge = saturate(1.0f - length(p) / (0.5f * params.vector0.w));
    float glow = 0.34f * exp(-dot(middle, middle) / (fireGlowRadius * fireGlowRadius)) * edge;
    float3 added = saturate((fire + float3(1.0f, 0.55f, 0.2f) * glow) * strength);
    if (all(added <= 0.002f)) discard_fragment();

    // Screen blending keeps the color of the fire in front of a bright wall.
    float3 below = saturate(combat_encode(combat_display(previous.rgb, frame)));
    float3 rgb = 1.0f - (1.0f - below) * (1.0f - added);
    return float4(atomic_invert_view_transform(combat_decode(rgb), frame), 1.0f);
}
