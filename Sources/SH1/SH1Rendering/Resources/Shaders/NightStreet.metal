// WorldEnvLightMode_Spot at ae9ba34: func_80057658 lights the street, func_8005A478 a bone and Gfx_BillboardDraw a
// tree crown. The GTE does it with a projection. The names s, d and dp follow its screen and depth registers.
// Levels are in 1/128 of a texel's color, as in the packets.

// The part of AtomicVertexShader.h that a source compiled at runtime cannot include.
struct NightDraw {
    float4x4 model;
    float3x3 normalMatrix;
    float4 clipControl;
};

struct NightVertex {
    float3 position [[attribute(0)]];
    float3 color    [[attribute(1)]];
    float3 normal   [[attribute(2)]];
    float2 uv       [[attribute(3)]];
    float2 uv1      [[attribute(4)]];
    float4 tangent  [[attribute(5)]];
};

// The length of the disc's signed bytes.
#define NIGHT_NORMAL     (127.0f / 128.0f)

// NightStreet.swift fills these.
#define NIGHT_TINT       params.vector1.xyz
#define NIGHT_THRESHOLD  params.vector1.w
#define NIGHT_LAMP       params.vector4.xyz
#define NIGHT_SPOT       params.vector4.w
#define NIGHT_BEAM       params.vector5.xyz
#define NIGHT_LIMIT      params.vector5.w
#define NIGHT_WORLD      params.vector6.x
#define NIGHT_FALLOFF    params.vector6.y
#define NIGHT_CLEARNESS  params.vector6.z
#define NIGHT_BRIGHTNESS params.vector6.w
#define NIGHT_HAZE       params.vector7.xyz

// The PS1 drops the fraction after every step. Take the mean of what it loses, so that the light moves without steps.
inline float night_whole(float value) { return max(value - 0.5f, 0.0f); }
inline float3 night_whole(float3 value) { return max(value - 0.5f, 0.0f); }

// How much of the color the fog leaves. The knots are 1/16 of the fog distance apart.
inline float night_clear(float3 position, constant ShaderMaterialFrame& frame,
                         constant ShaderMaterialParameters& params) {
    float depth = (frame.viewProj * float4(position, 1)).w;
    float at = clamp(depth * NIGHT_CLEARNESS * 16.0f, 0.0f, 16.0f);
    int i = min(int(at), 15);
    return 1.0f - mix(float(fogKnots[i]), float(fogKnots[i + 1]), at - float(i)) / 256.0f;
}

// What the lamp adds, before the light that is everywhere. The cosine is the one between the ray and the surface.
inline float2 night_lamp(float3 ray, float cosine, constant ShaderMaterialParameters& params) {
    // The GTE's divider saturates just below two.
    float falloff = min(1.0f / max(dot(ray, ray), 1e-6f), 2.0f);
    float beam = min(night_whole(256.0f * NIGHT_SPOT * dot(NIGHT_BEAM, ray) * falloff), 2047.0f);
    float facing = min(night_whole(256.0f * cosine * falloff), 2047.0f);
    float glow = min(NIGHT_FALLOFF * falloff, 256.0f);
    return float2(night_whole(facing * (beam + glow) / 32.0f - 16.0f), min(night_whole(beam / 2.0f + glow * 4.0f), 48.0f));
}

// The share of the fog goes to the fragment stage in the tangent.
inline ShaderMaterialVertex night_vertex(NightVertex in, float4 world, float3 color, float3 normal, float clear,
                                         constant ShaderMaterialFrame& frame) {
    ShaderMaterialVertex out;
    out.position = frame.viewProj * world;
    out.worldPos = world.xyz;
    out.color = min(night_whole(color * 128.0f), 255.0f) / 128.0f;
    out.normal = normal;
    out.uv = in.uv;
    out.uv1 = in.uv1;
    out.tangent = float4(1.0f - clear, 0, 0, 0);
    return out;
}

vertex ShaderMaterialVertex night_street_vertex(NightVertex in [[stage_in]],
                                                constant ShaderMaterialFrame& frame [[buffer(1)]],
                                                device const NightDraw* draws [[buffer(2)]],
                                                constant ShaderMaterialParameters& params [[buffer(5)]],
                                                uint instance [[instance_id]]) {
    float4 world = draws[instance].model * float4(in.position, 1);
    float3 normal = unit_normal(draws[instance].normalMatrix * in.normal);
    float3 ray = world.xyz - NIGHT_LAMP;
    float2 lamp = night_lamp(ray, dot(-normal, ray) * NIGHT_NORMAL, params);
    float level = min(lamp.x + NIGHT_WORLD * 128.0f + lamp.y, NIGHT_LIMIT);
    float clear = night_clear(world.xyz, frame, params);
    return night_vertex(in, world, NIGHT_TINT * level / 128.0f * clear, normal, clear, frame);
}

// A light without a place and the glow around it, for everything that hangs on one bone or one tree.
struct NightBodyLight {
    float3 direct;
    float3 ambient;
};

inline NightBodyLight night_body_light(float3 origin, float clear, constant ShaderMaterialParameters& params) {
    float3 ray = origin - NIGHT_LAMP;
    float distance = max(length(ray), 1.0f / 256.0f);
    float2 lamp = night_lamp(ray, distance, params);
    float level = min(night_whole((lamp.x + lamp.y) / 2.0f), NIGHT_LIMIT) * clear;
    float ambient = min(level / 4.0f, 40.0f);
    NightBodyLight light;
    light.direct = clamp(ray / distance * (level - ambient) / 128.0f, -1.4f, 1.4f);
    light.ambient = NIGHT_TINT * (NIGHT_WORLD + ambient / 128.0f) * clear;
    return light;
}

// CharacterMesh leaves the way from the bone's origin in the color, along the normal, the tangent and their cross
// product, in 1/256 m.
vertex ShaderMaterialVertex night_body_vertex(NightVertex in [[stage_in]],
                                              constant ShaderMaterialFrame& frame [[buffer(1)]],
                                              device const NightDraw* draws [[buffer(2)]],
                                              constant ShaderMaterialParameters& params [[buffer(5)]],
                                              uint instance [[instance_id]]) {
    device const NightDraw& draw = draws[instance];
    float4 world = draw.model * float4(in.position, 1);
    float3 normal = normalize(draw.normalMatrix * in.normal);
    float3 side = draw.normalMatrix * in.tangent.xyz;
    side = normalize(side - normal * dot(side, normal));
    float3 offset = in.color / 256.0f;
    float3 origin = world.xyz - normal * offset.x - side * offset.y - cross(normal, side) * offset.z;

    float clear = night_clear(origin, frame, params);
    NightBodyLight light = night_body_light(origin, clear, params);
    float3 color = light.ambient + 2.0f * NIGHT_TINT * max(dot(light.direct, -normal), 0.0f) * NIGHT_NORMAL;
    // A fading body loses its tint.
    return night_vertex(in, world, color * params.vector0.x, normal, clear, frame);
}

// The color holds the tree's anchor and uv1 the direction of the corner on the screen.
vertex ShaderMaterialVertex night_crown_vertex(NightVertex in [[stage_in]],
                                               constant ShaderMaterialFrame& frame [[buffer(1)]],
                                               device const NightDraw* draws [[buffer(2)]],
                                               constant ShaderMaterialParameters& params [[buffer(5)]],
                                               uint instance [[instance_id]]) {
    float4x4 model = draws[instance].model;
    float4 world = model * float4(in.position, 1);
    float3 anchor = (model * float4(in.color, 1)).xyz;
    float clear = night_clear(anchor, frame, params);
    NightBodyLight light = night_body_light(anchor, clear, params);

    // The original softens a strong light, and dims it once more with the fog.
    float3 direct = light.direct * clear;
    float strength = length(direct);
    if (strength > 0.25f) {
        float scale = min(0.25f + 0.3f * (strength - 0.25f), 1.0f) / strength;
        direct *= scale;
        light.ambient *= scale;
    }

    // Into the camera's axes: right, up and away.
    float4x4 rows = transpose(frame.viewProj);
    float3 d = float3(dot(normalize(rows[0].xyz), direct), dot(normalize(rows[1].xyz), direct),
                      dot(normalize(rows[3].xyz), direct));
    // The corner looks outward and to the viewer.
    float3 inward = float3(-in.uv1, 1.0f) * M_SQRT1_2_F;
    float amount = max(dot(d, inward), 0.0f) + max(dot(float3(-d.z, d.y, d.x), inward), 0.0f) / 16.0f
        + max(dot(float3(d.z, d.y, -d.x), inward), 0.0f) / 16.0f;
    return night_vertex(in, world, light.ambient + 2.0f * NIGHT_TINT * amount, -inward, clear, frame);
}

fragment float4 night_surface(ShaderMaterialVertex in [[stage_in]],
                              constant ShaderMaterialFrame& frame [[buffer(1)]],
                              constant ShaderMaterialParameters& params [[buffer(5)]],
                              texture2d<float> atlas [[texture(18)]], sampler textureSampler [[sampler(0)]]) {
    float4 texel = atlas.sample(textureSampler, in.uv);
    if (texel.a < NIGHT_THRESHOLD) discard_fragment();
    // The fog is a polygon of its own, and Gfx_ScreenBrightness adds a grey quad over the finished picture.
    float3 linear = opening_linear(texel.rgb * 248.0f * in.color, NIGHT_HAZE * in.tangent.x,
                                   max(NIGHT_BRIGHTNESS - 4.0f, 0.0f));
    return float4(atomic_invert_view_transform(linear, frame), 1.0f);
}

// TranslucentBody at night. The grey of the screen quad comes after the subtraction, so nothing gets darker than it.
fragment float4 night_translucent(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                                  constant ShaderMaterialFrame& frame [[buffer(1)]],
                                  constant ShaderMaterialParameters& params [[buffer(5)]],
                                  texture2d<float> atlas [[texture(18)]], sampler textureSampler [[sampler(0)]]) {
    float4 texel = atlas.sample(textureSampler, in.uv);
    if (texel.a < NIGHT_THRESHOLD) discard_fragment();
    float3 shade = max(texel.rgb * 248.0f * in.color - 4.0f, 0.0f) / 248.0f;
    float3 background = combat_encode(combat_display(previous.rgb, frame));
    float3 rgb = max(background - shade, max(NIGHT_BRIGHTNESS - 4.0f, 0.0f) / 248.0f);
    return float4(atomic_invert_view_transform(combat_decode(rgb), frame), 1.0f);
}

// The wings of the Floatstinger. The grey of the screen quad is already in the background, and a sum has no order.
fragment float4 night_glow(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                           constant ShaderMaterialFrame& frame [[buffer(1)]],
                           constant ShaderMaterialParameters& params [[buffer(5)]],
                           texture2d<float> atlas [[texture(18)]], sampler textureSampler [[sampler(0)]]) {
    float4 texel = atlas.sample(textureSampler, in.uv);
    if (texel.a < NIGHT_THRESHOLD) discard_fragment();
    float3 light = max(min(texel.rgb * 248.0f * in.color, 255.0f) - 4.0f, 0.0f) / 248.0f;
    float3 rgb = saturate(combat_encode(combat_display(previous.rgb, frame)) + light);
    return float4(atomic_invert_view_transform(combat_decode(rgb), frame), 1.0f);
}

// The woman whom Harry leaves behind. The grey of the screen quad comes after the mean, and its half is lost with the
// picture behind her.
fragment float4 night_veil(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                           constant ShaderMaterialFrame& frame [[buffer(1)]],
                           constant ShaderMaterialParameters& params [[buffer(5)]],
                           texture2d<float> atlas [[texture(18)]], sampler textureSampler [[sampler(0)]]) {
    float4 texel = atlas.sample(textureSampler, in.uv);
    if (texel.a < NIGHT_THRESHOLD) discard_fragment();
    float3 light = max(min(texel.rgb * 248.0f * in.color, 255.0f) - 4.0f, 0.0f) / 248.0f;
    float lift = max(NIGHT_BRIGHTNESS - 4.0f, 0.0f) / 248.0f;
    float3 rgb = saturate((combat_encode(combat_display(previous.rgb, frame)) + light + lift) / 2.0f);
    return float4(atomic_invert_view_transform(combat_decode(rgb), frame), 1.0f);
}

// LensFlare.swift. Sums of the packets' means, so that the glow stays smooth.
fragment float4 night_flare(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                            constant ShaderMaterialFrame& frame [[buffer(1)]],
                            texture2d<float> atlas [[texture(18)]], sampler textureSampler [[sampler(0)]]) {
    float3 texel = atlas.sample(textureSampler, in.uv).rgb;
    float3 light = max(min(texel * 248.0f * in.color, 255.0f) - 4.0f, 0.0f) / 248.0f;
    float3 background = combat_encode(combat_display(previous.rgb, frame));
    float3 rgb = saturate(background + (in.uv1.x > 0.5f ? -light : light));
    return float4(atomic_invert_view_transform(combat_decode(rgb), frame), 1.0f);
}
