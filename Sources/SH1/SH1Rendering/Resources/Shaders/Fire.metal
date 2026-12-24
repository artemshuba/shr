// The flame of the lighter in Enhanced. It is a body around an upright axis, so it looks right from above as well.
// Everything is in metres around the middle of the flame, with Y up.
constant float fireBase = -0.035f;
constant float fireHeight = 0.095f;
constant float fireHalfWidth = 0.0155f;
constant float fireGlowRadius = 0.075f;
// Holds the whole flame, however far it leans.
constant float fireBounds = 0.08f;
// Samples of a line of sight on each side of the axis.
constant int fireSteps = 16;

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

struct FireShape {
    float time, reach;
    float3 lean;
};

// The waves travel upwards. Every direction has waves of its own.
inline float fire_sway(float rise, float time, float seed) {
    return (fire_noise(float2(rise * 1.6f - time * 2.0f, seed)) - 0.5f) * 0.016f
        + (fire_noise(float2(rise * 3.5f - time * 4.0f, seed + 36.0f)) - 0.5f) * 0.006f;
}

inline float3 fire_color(float3 p, FireShape shape) {
    float h = (p.y - fireBase) / shape.reach;
    if (h <= 0.0f || h >= 1.0f) return float3(0.0f);

    float2 sway = float2(fire_sway(h, shape.time, 31.0f), fire_sway(h, shape.time, 131.0f));
    float away = length(p.xz - (shape.lean.xz + sway) * pow(h, 1.4f));

    // A drop: round at the wick, widest at a quarter of its height, then a long tip.
    float width = fireHalfWidth * 1.9f * pow(h, 0.45f) * pow(1.0f - h, 0.95f);
    float inside = 1.0f - away / max(width, 1e-5f);
    float body = smoothstep(0.0f, 0.45f, inside);
    float core = smoothstep(0.25f, 0.9f, inside) * smoothstep(0.1f, 0.35f, h) * (1.0f - smoothstep(0.55f, 0.95f, h));

    float3 color = mix(float3(1.0f, 0.42f, 0.07f), float3(1.0f, 0.72f, 0.26f), body);
    color = mix(color, float3(1.0f, 0.95f, 0.74f), core);
    // The gas burns blue and thin where it leaves the lighter.
    float gas = 1.0f - smoothstep(0.02f, 0.24f, h);
    color = mix(color, float3(0.16f, 0.32f, 0.95f), gas);
    return color * body * mix(1.0f, 0.45f, gas);
}

// The brightest part of the flame on a line of sight.
inline float3 fire_along(float3 eye, float3 way, FireShape shape) {
    float middle = -dot(eye, way);
    float reach2 = fireBounds * fireBounds - length_squared(eye + way * middle);
    if (reach2 <= 0.0f) return float3(0.0f);

    // One sample lies next to the axis, where a level look finds the brightest point.
    float reach = sqrt(reach2);
    float flat = length_squared(way.xz);
    float nearest = flat > 1e-4f ? -dot(eye.xz, way.xz) / flat : middle;
    nearest = clamp(nearest, middle - reach, middle + reach);
    float3 fire = float3(0.0f);
    for (int i = -2 * fireSteps; i <= 2 * fireSteps; ++i) {
        float t = nearest + float(i) * fireBounds / float(fireSteps);
        if (abs(t - middle) <= reach) fire = max(fire, fire_color(eye + way * t, shape));
    }
    return fire;
}

// vector0 has the time in seconds, the strength and the side of the picture, vector1 the middle of the flame, and
// vector2 how far the tip leans.
fragment float4 lighter_fire(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                             constant ShaderMaterialFrame& frame [[buffer(1)]],
                             constant ShaderMaterialParameters& params [[buffer(5)]]) {
    float time = params.vector0.x, strength = params.vector0.y, side = params.vector0.z;
    float3 eye = frame.cameraPositionAndTime.xyz - params.vector1.xyz;
    float3 way = normalize(in.worldPos - frame.cameraPositionAndTime.xyz);

    // The tip rises and falls.
    FireShape shape;
    shape.time = time;
    shape.reach = fireHeight * (0.9f + 0.22f * fire_noise(float2(time * 2.0f, 7.0f)));
    shape.lean = params.vector2.xyz;
    float3 fire = fire_along(eye, way, shape);

    // The glow is round from everywhere.
    float3 heart = shape.lean * 0.4f + float3(0.0f, fireBase + shape.reach * 0.45f, 0.0f);
    float3 toHeart = heart - eye;
    float away2 = length_squared(toHeart - way * dot(toHeart, way));
    float edge = saturate(1.0f - length((in.uv - 0.5f) * side) / (0.5f * side));
    float glow = 0.34f * exp(-away2 / (fireGlowRadius * fireGlowRadius)) * edge;
    float3 added = saturate((fire + float3(1.0f, 0.55f, 0.2f) * glow) * strength);
    if (all(added <= 0.002f)) discard_fragment();

    // Screen blending keeps the color of the fire in front of a bright wall.
    float3 below = saturate(combat_encode(combat_display(previous.rgb, frame)));
    float3 rgb = 1.0f - (1.0f - below) * (1.0f - added);
    return float4(atomic_invert_view_transform(combat_decode(rgb), frame), 1.0f);
}
