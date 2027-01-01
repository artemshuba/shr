// The looks of the sheets in the player's folder. HDLook.swift says what the parameters hold.

// Project the view into the strip's UV frame with a shared scale to retain its aspect ratio.
inline float2 tile_view_ray(float3 position, float3 toEye, float2 du, float2 dv) {
    float3 dx = dfdx(position), dy = dfdy(position);
    float3 face = cross(dx, dy);
    float3 n = face * rsqrt(max(dot(face, face), 1e-24f));
    float3 a = cross(dy, n), b = cross(n, dx);
    float3 u = a * du.x + b * dv.x, v = a * du.y + b * dv.y;
    float3 view = normalize(toEye);
    float2 ray = float2(dot(view, u), dot(view, v)) * rsqrt(max(max(dot(u, u), dot(v, v)), 1e-24f));
    return ray / max(abs(dot(view, n)), 0.2f);
}

// The strip owns clean colour, joints and vertical placement. Only the world-space
// position controls which small portions of the wear sheet appear along its length.
struct TileStamp {
    float offset;
    float center;
    float scale;
    float strength;
};

// Leave room for the feathered edges inside each cell. Nothing is selected by
// triangle index, tile U, the camera or the frame number.
inline TileStamp tile_stamp(float2 grid, float spacing, float chance, float4 centers) {
    float cell = floor(grid.x / spacing);
    float2 key = float2(cell, floor(grid.y / 3.7f + 0.31f));
    float position = mix(0.10f, spacing - 0.10f, atomic_hash21(key + 1.7f));
    float size = mix(0.72f, 1.55f, atomic_hash21(key + 7.3f));
    float flip = atomic_hash21(key + 5.2f) < 0.5f ? -1.0f : 1.0f;
    uint variant = min(uint(4 * atomic_hash21(key + 9.1f)), 3u);
    float strength = atomic_hash21(key + 2.4f) < chance ? 1.0f : 0.0f;
    return {(grid.x - cell * spacing - position) * size * flip, centers[variant], size * flip, strength};
}

// The top of a curb and the flush covers already belong to these cells.
inline float paving_panel(float2 uv, float4 panel) {
    if (panel.z <= 0.0f) return 0.0f;
    float2 d = abs(uv - panel.xy) - panel.zw;
    return 1.0f - smoothstep(-0.02f, 0.02f, max(d.x, d.y));
}

inline float3 paving_tile(ShaderMaterialVertex in, constant ShaderMaterialParameters& params,
                                 texture2d<float> slab, bool layered) {
    float2 grid = params.vector9.yz;
    constexpr sampler s(address::clamp_to_edge, filter::linear, mip_filter::linear);
    float2 cell = floor(in.uv1);
    float2 uv = fract(in.uv1);
    // Each power-of-two cell has independent mip texels down to 1x1. Keep both
    // bilinear footprints inside the cell when blending adjacent mip levels.
    float side = float(slab.get_width()) / grid.x;
    float footprint = max(length(dfdx(in.uv1)), length(dfdy(in.uv1)));
    float lod = log2(clamp(footprint * side, 1.0f, side));
    float margin = 0.5f * exp2(ceil(lod)) / side;
    float2 coord = (cell + clamp(uv, margin, 1.0f - margin)) / grid;
    float3 color = slab.sample(s, coord, level(lod)).rgb;
    if (!layered) return color;
    // Moisture and dirt cross slab boundaries. Keep the recesses darker near joints.
    float2 world = in.worldPos.xz;
    float patch = atomic_value_noise(world * 0.83f);
    float grit = atomic_value_noise(world * 9.7f);
    float wet = smoothstep(0.30f, 0.87f, patch + 0.16f * (grit - 0.5f));
    float2 seams = min(uv, 1.0f - uv);
    float joint = min(seams.x, seams.y);
    float metal = max(paving_panel(in.uv1, params.vector10), paving_panel(in.uv1, params.vector11));
    float edge = 1.0f - smoothstep(0.002f, 0.06f, joint);
    // Authored cell boundaries also run through continuous concrete. Break up
    // dirt and chip clusters in metres instead of outlining every UV square.
    float dirt = edge * smoothstep(0.32f, 0.82f, patch) * (0.25f + 0.75f * grit);
    float near = 1.0f - smoothstep(0.006f, 0.027f, footprint);
    float fleck = atomic_value_noise(world * 61.0f);
    float chip = edge * smoothstep(0.57f, 0.80f, grit) * smoothstep(0.51f, 0.76f, fleck);
    // Sparse fissures follow a broken contour, with pixel-width filtering at distance.
    float line = atomic_value_noise(world * 2.45f + 3.1f) - 0.50f
        + 0.11f * (grit - 0.5f) + 0.041f * (fleck - 0.5f);
    float width = max(0.005f, fwidth(line));
    float crack = (1.0f - smoothstep(0.0f, width, abs(line))) * (0.005f / width)
        * smoothstep(0.57f, 0.79f, patch);
    float damage = (1.0f - metal) * near * saturate(0.5f * chip + 0.73f * crack);
    return color * (1.03f - 0.14f * wet) * (1.0f - 0.18f * dirt) * (1.0f - damage);
}

inline float3 street_tile(ShaderMaterialVertex in, float3 eye, constant ShaderMaterialParameters& params,
                                texture2d<float> detail, texture2d<float> wear) {
    constexpr sampler s(address::clamp_to_edge, filter::linear, mip_filter::linear, max_anisotropy(4));
    float2 uv = in.uv * params.vector5.zw + params.vector5.xy;
    float2 du = dfdx(uv), dv = dfdy(uv);
    float4 config = params.vector6;
    float3 face = cross(dfdx(in.worldPos), dfdy(in.worldPos));
    float2 grid = abs(face.x) > abs(face.z) ? in.worldPos.zx : in.worldPos.xz;
    float2 along = float2(dfdx(grid.x), dfdy(grid.x));
    float3 result = detail.sample(s, uv).rgb;
    // Dirt accumulates along the foot of the wall in broad, uneven patches.
    float damp = atomic_value_noise(in.worldPos.xz * 0.77f);
    float grit = atomic_value_noise(in.worldPos.xz * 13.0f);
    float bank = smoothstep(0.66f, 0.95f, uv.y + 0.18f * (grit - 0.5f) + 0.22f * (damp - 0.5f));
    // The last scanline can be the border of the next strip. Keep the sample inside
    // the soil band, with V still following the surface after bank reaches full strength.
    float dirtU = 0.04f + 0.92f * abs(2.0f * fract(grid.x * 0.53f) - 1.0f);
    float2 dirtUV = float2(dirtU, 0.40f + 0.54f * uv.y + 0.04f * grit);
    float dirt = bank * mix(0.24f, 1.0f, damp);
    result = mix(result, wear.sample(s, dirtUV).rgb, dirt);


    // Water and chips use independent cells. Skip the chipped rim when sampling runoff.
    TileStamp drip = tile_stamp(grid + float2(17.23f, 39.0f), config.y * 1.39f, config.w, params.vector8);
    float trail = drip.strength * (1.0f - smoothstep(0.034f, 0.064f, abs(drip.offset)));
    float reach = 0.48f + 0.51f * grit;
    trail *= smoothstep(0.0f, 0.09f, uv.y) * (1.0f - smoothstep(reach * 0.54f, reach, uv.y));
    float2 waterUV = float2(drip.center + drip.offset, 0.18f + 0.53f * uv.y / reach);
    float2 waterDx = float2(along.x * drip.scale, du.y);
    float2 waterDy = float2(along.y * drip.scale, dv.y);
    float3 stain = wear.sample(s, waterUV, gradient2d(waterDx, waterDy)).rgb;

    result = mix(result, stain, trail);


    TileStamp chip = tile_stamp(grid, config.y, config.z, params.vector7);
    float mask = chip.strength * (1.0f - smoothstep(0.041f, 0.061f, abs(chip.offset)));
    float verticalScale = 0.76f + 0.34f * abs(chip.scale);
    float2 chipUV = float2(chip.center + chip.offset, uv.y * verticalScale);
    mask *= 1.0f - smoothstep(0.145f, 0.23f, chipUV.y);
    float2 dx = float2(along.x * chip.scale, du.y * verticalScale);
    float2 dy = float2(along.y * chip.scale, dv.y * verticalScale);
    float depth = wear.sample(s, chipUV, gradient2d(dx, dy)).a - 0.5f;
    float2 ray = tile_view_ray(in.worldPos, eye - in.worldPos, dx, dy);
    chipUV -= ray * (mask * depth * config.x);
    float4 color = wear.sample(s, chipUV, gradient2d(dx, dy));
    result = mix(result, color.rgb, mask);
    return result;
}

// The same surface is assembled from rotated, cropped and mirrored TIM regions.
// Project the grain in metres, retaining the disc's larger stains and dark borders.
inline float3 alley_grain(texture2d<float> sheet, float2 world, float4 patch, float3 neutral, bool fineOnly) {
    constexpr sampler s(address::clamp_to_edge, filter::linear, mip_filter::linear);
    float2 a = float2(0.94f * world.x - 0.34f * world.y, 0.34f * world.x + 0.94f * world.y) * 0.43f;
    float2 b = float2(0.8f * a.x + 0.6f * a.y, 0.8f * a.y - 0.6f * a.x) * 1.37f + 0.17f;
    float2 u = (patch.xy + patch.zw * abs(fract(a) * 2 - 1)) / 256;
    float2 v = (patch.xy + patch.zw * abs(fract(b) * 2 - 1)) / 256;
    float3 grain = mix(sheet.sample(s, u).rgb, sheet.sample(s, v).rgb, 0.38f);
    if (fineOnly) {
        // Keep broad changes of tone on the original UVs. Only transfer the
        // fine surface detail, fading it out before wider mips reach adjacent art.
        float3 low = mix(sheet.sample(s, u, level(4)).rgb, sheet.sample(s, v, level(4)).rgb, 0.38f);
        float footprint = max(length(dfdx(a)), length(dfdy(a))) * 2 * max(patch.z, patch.w)
                          * float(sheet.get_width()) / 256;
        float weight = 1 - smoothstep(6.0f, 16.0f, footprint);
        return clamp(1 + (grain - low) * 255 * weight / neutral, 0.22f, 2.4f);
    }
    return clamp(grain * 255 / neutral, 0.22f, 2.4f);
}

inline float3 alley_cutout(float4 texel, float3 gain, float threshold) {
    if (texel.a < threshold) discard_fragment();
    return texel.rgb * gain / max(texel.a, 0.01f);
}

// The unbroken infill repeats every eight source columns and six rows. Trace
// both diagonals in that space so the punched holes keep their spacing when
// the panel stretches. The frame and latch use the HD painting.
inline float3 alley_links(float2 pixel, float2 hole, float3 metal, float damage) {
    float2 cell = (pixel - hole) / float2(8, 6);
    float2 lines = float2(cell.x + cell.y, cell.x - cell.y);
    float2 d = fract(lines) - 0.5f;
    float t = abs(d.x) < abs(d.y) ? d.x : d.y;
    float rust = atomic_value_noise(pixel * 1.31f);
    float width = 0.135f + damage + 0.036f * (rust - 0.5f);
    if (abs(t) > width) discard_fragment();
    float bevel = 1.0f - abs(t / width + 0.26f);
    return metal * (0.50f + 0.9f * bevel + 0.40f * (rust - 0.5f));
}

inline float3 alley_grille(float2 pixel, float4 paint, float3 base) {
    float2 p = pixel - float2(160, 160);
    float3 iron = float3(0.38f, 0.445f, 0.46f) * paint.rgb / max(paint.a, 0.08f);
    // The double doors have distinct phases on either side of the lock.
    bool door = p.x < 0;
    float2 gate = p + float2(128, 0);
    bool latch = gate.x > 51 && gate.x < 77 && gate.y > 33 && gate.y < 59;
    bool crossbar = gate.y >= 59 && gate.y <= 63;
    bool infill = door ? ((gate.x > 9 && gate.x < 59) || (gate.x > 69 && gate.x < 119))
                           && !latch && !crossbar
                       : (p.x > 9 && p.x < 55) || (p.x > 73 && p.x < 87);
    if (!infill || p.y < 4 || p.y > 88) {
        return mix(max(base, float3(0.022f)), iron, smoothstep(0.18f, 0.82f, paint.a));
    }
    float3 metal = mix(float3(0.076f, 0.062f, 0.050f), iron, paint.a * 0.36f);
    float phase = door ? (gate.x < 64 ? 17 : 15) : 12;
    return alley_links(p, float2(phase, 14), metal, 0);
}

// A small footprint in source texels retains torn edges and gaps but lets
// the link profile define the interior of a damaged panel.
inline float alley_density(texture2d<float> atlas, float2 uv) {
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    float2 d = 0.82f / float2(atlas.get_width(), atlas.get_height());
    return 0.25f * (atlas.sample(s, uv + d).a + atlas.sample(s, uv - d).a
                   + atlas.sample(s, uv + float2(d.x, -d.y)).a
                   + atlas.sample(s, uv + float2(-d.x, d.y)).a);
}

// The order of PageRepair.
enum HDRepair {
    alley_plain, alley_paving, alley_drain, alley_plaster, alley_trail,
    alley_wire, alley_panel, alley_stained_wire, alley_torn_mesh,
    town_door_panel, town_siding, town_stucco, town_shop_wall, town_plaster,
    town_shutter, town_timber, town_decal, town_hubcap, town_gate_mesh, town_fence_mesh,
    town_cliff_mesh, town_broken_road, town_parapet, town_patrol_badge, town_road_break, town_patrol_door, town_counter
};

// Register the two strands on the PAL diamond centres. Alternate the visible
// strand at a crossing, with a rolled highlight on the upper edge of the wire.
inline float3 town_links(float2 p, float2 hole, float3 base) {
    float2 cell = (p - hole) / float2(8, 6);
    float2 grid = float2(cell.x + cell.y, cell.x - cell.y);
    float2 d = fract(grid) - 0.5f;
    float rust = atomic_value_noise(p * 1.7f);
    float width = 0.115f + 0.022f * (rust - 0.5f);
    bool first = abs(d.x) <= width;
    bool second = abs(d.y) <= width;
    if (!first && !second) discard_fragment();
    bool over = fract((floor(grid.x) + floor(grid.y)) * 0.5f) < 0.25f;
    float t = (first && (!second || over) ? d.x : -d.y) / width;
    float bevel = max(0.0f, 1.0f - abs(t + 0.32f));
    float tarnish = atomic_value_noise(p * 0.33f);
    float3 iron = mix(float3(0.065f, 0.049f, 0.039f), float3(0.145f, 0.14f, 0.128f), tarnish);
    return mix(iron, base, 0.18f) * (0.38f + 1.32f * bevel + 0.38f * (rust - 0.5f));
}

// The PAL overlay consists of three strips on each door. Recover their
// common coordinates on the underlying paint so coverage can be fractional
// even though this street pass writes opaque fragments.
inline float3 patrol_crest(float3 door, float3 world, constant ShaderMaterialParameters& params,
                           texture2d<float> atlas, texture2d<float> detail) {
    bool front = world.z > -116.5f;
    // Left endpoint of the joint at row 148, and the horizontal axis of the car.
    float3 origin = front ? float3(187.7265625f, 0.8828125f, -115.683594f)
                          : float3(187.90625f, 0.683594f, -117.378906f);
    float3 delta = world - origin;
    float across = dot(delta, float3(0.986f, 0.041f, -0.160f)) * (front ? 107 : -107);
    float down = dot(delta, float3(0.021f, -0.992f, -0.118f));
    float middle = front ? 0.1825f : 0.194f;
    float row = min(0.0f, down) * 20 / (front ? 0.162f : 0.184f)
              + clamp(down / middle, 0.0f, 1.0f) * 29
              + max(0.0f, down - middle) * 14 / (front ? 0.13f : 0.112f);
    float2 p = float2(across + 0.5f, row + 20.5f);
    if (abs(delta.z) > 0.17f || any(p < 0) || any(p >= float2(48, 64))) return door;

    // Soften the original scattered flecks along the direction of the runs.
    // Clamp each tap to this cutout. No neighbouring letters or black backing.
    constexpr sampler s(address::clamp_to_edge, filter::linear, mip_filter::linear);
    float2 size = float2(128, 256);
    float2 sheet = params.vector5.zw;
    float2 start = params.vector6.zw;
    float2 edge = min(p, float2(48, 64) - p);
    float2 drift = float2(atomic_value_noise(p * float2(1.4f, 0.72f)),
                          atomic_value_noise(1.7f * p + 11)) - 0.5f;
    float2 pt = p + 0.31f * drift;
    float distanceFilter = smoothstep(0.40f, 1.5f, max(length(dfdx(p)), length(dfdy(p))));
    float2 radius = mix(float2(0.32f, 0.54f), float2(0.63f, 0.92f), distanceFilter);
    float coverage = 0;
    for (int i = -1; i <= 1; ++i) {
        for (int j = -1; j <= 1; ++j) {
            float2 t = clamp(pt + float2(i, j) * radius, float2(0.5f), float2(47.5f, 63.5f));
            float2 uv = (start + (t + float2(0, 128)) / size) / sheet;
            float weight = float((2 - abs(i)) * (2 - abs(j))) / 16;
            coverage += weight * atlas.sample(s, uv, level(0)).a;
        }
    }
    coverage *= smoothstep(0.0f, 0.92f, min(edge.x, edge.y));
    float3 art = detail.sample(s, (p + float2(0, 128)) / size).rgb * params.vector7.xyz;
    float3 worn = float3(40, 39, 35) / 255 * (1 + drift.y * 0.24f);
    float core = smoothstep(0.81f, 0.995f, coverage);
    float3 pigment = mix(worn, art, core);
    // The thin traces lose contrast faster than the shield as the car recedes.
    // Keep individual spots visible without ever clipping the paint underneath.
    float residue = smoothstep(0.025f, mix(0.74f, 0.60f, distanceFilter), coverage);
    return mix(door, pigment, mix(0.9f * residue, 1.0f, core));
}

// The counter of the café behind its window. The picture of the room goes round its edge in one piece, and the seams of
// the disc do not matter to it.
inline float3 town_counter_top(ShaderMaterialVertex in, texture2d<float> detail) {
    constexpr sampler photo(address::clamp_to_edge, filter::linear, mip_filter::linear, max_anisotropy(4));
    // Laid out as in CafePicture.
    float3 p = in.worldPos;
    float2 counter = float2(p.x + p.y - 5.6875f, (-p.z - 264.75f) / 10.5f);
    return detail.sample(photo, counter).rgb;
}

inline float4 town_shutter_paint(float4 texel, float2 uv, texture2d<float> detail) {
    constexpr sampler photo(address::clamp_to_edge, filter::linear, mip_filter::linear, max_anisotropy(4));
    float2 pixel = uv * 256;
    // The middle strip is blank. There are ten courses between
    // the last intact upper trough and the second lower trough.
    // Align both donor strips on the measured HD pitch before mixing.
    float v = pixel.y;
    if (v > 186 && v < 231) {
        float row = (v - 188.12f) * (38.79f / 40.42f);
        float2 sampleUV = float2(pixel.x, 172.604f + row) / 256;
        float2 dx = dfdx(uv), dy = dfdy(uv);
        float4 upper = detail.sample(photo, sampleUV, gradient2d(dx, dy));
        float4 middle = detail.sample(photo, sampleUV - float2(0, 11.637f / 256), gradient2d(dx, dy));
        float4 lower = detail.sample(photo, sampleUV + float2(0, 32.665f / 256), gradient2d(dx, dy));
        float4 paint = mix(upper, middle, smoothstep(12.0f, 17.0f, row));
        paint = mix(paint, lower, smoothstep(23.0f, 28.0f, row));
        float fill = smoothstep(186.0f, 189.0f, v) * (1 - smoothstep(227.0f, 231.0f, v));
        texel = mix(texel, paint, fill);
    }
    return texel;
}

inline float4 town_timber_paint(float4 texel, float2 uv, texture2d<float> detail) {
    constexpr sampler photo(address::clamp_to_edge, filter::linear, mip_filter::linear, max_anisotropy(4));
    float2 pixel = uv * 256;
    // Draw each row of spurious studs from the same board, keeping
    // vertical grain, knots and the dark joins in their original U.
    float seam = min(abs(pixel.y - 1.5f), abs(pixel.y - 15.25f));
    seam = min(seam, min(abs(pixel.y - 48.3f), abs(pixel.y - 62.1f)));
    float shift = pixel.y < 8 || (pixel.y > 32 && pixel.y < 56) ? 3.0f : -3.0f;
    float4 wood = detail.sample(photo, uv + float2(0, shift / 256));
    return mix(wood, texel, smoothstep(0.88f, 1.65f, seam));
}

inline float3 town_decal_ink(float3 base, float4 texel, ShaderMaterialVertex in,
                             constant ShaderMaterialParameters& params, texture2d<float> atlas) {
    constexpr sampler photo(address::clamp_to_edge, filter::linear, mip_filter::linear, max_anisotropy(4));
    // Colour outside each cutout was black on the reference sheet.
    // Restore the PAL edge and restrict painted colour to the interior.
    float2 r = 1.55f / float2(atlas.get_width(), atlas.get_height());
    float edge = min(min(atlas.sample(photo, in.uv + float2(r.x, 0)).a,
                         atlas.sample(photo, in.uv - float2(r.x, 0)).a),
                     min(atlas.sample(photo, in.uv + float2(0, r.y)).a,
                         atlas.sample(photo, in.uv - float2(0, r.y)).a));
    float3 ink = texel.rgb * params.vector9.yzw;
    float safe = smoothstep(0.04f, 0.98f, edge) * smoothstep(0.4f, 0.92f, ink.r / max(base.r, 0.01f));
    return mix(base, ink, safe * 0.84f);
}

inline float3 town_hub(float3 base, float3 paint, float2 p) {
    float grit = atomic_value_noise(p * 3.6f) - 0.5f;
    float radius = length(p);
    float3 metal = base * (1.06f + 0.12f * grit - 0.014f * radius);
    return mix(metal, paint, smoothstep(5.6f, 6.8f, radius));
}

inline float3 town_edge_of_road(float3 base, float4 texel, float2 pixel, ShaderMaterialVertex in,
                                constant ShaderMaterialParameters& params,
                                texture2d<float> detail, texture2d<float> wear) {
    // The last intact asphalt cells step back a metre on both sides
    // of the cut. Measure from their *shared* edges in map space.
    float3 w = in.worldPos;
    float2 q = w.xz - float2(-124, 48);
    float reach = min(q.y, max(q.y - 1, 1 - abs(q.x)));
    reach = min(reach, max(q.y - 2, q.x + 2));
    reach = min(reach, max(q.y - 3, q.x + 3));
    float2 lane = float2(1 - fract(q.y), fract(q.x));
    if (q.x < -1 && q.x >= -2) lane = float2(1 - fract(q.x), 1 - fract(q.y));
    if (q.x >= -1 && q.x < 0) lane.y = 1 - lane.y;
    if (q.x >= 0 && q.x < 1) lane = 1 - lane;
    if (q.x >= 2 && q.x < 3) lane = fract(q);
    if (q.x >= 3) lane = float2(1 - fract(q.x), fract(q.y));
    // Compute the mip before wrapping or turning the lane. Derivatives
    // of the wrapped UV would pull bright lines from unrelated cells.
    constexpr sampler road(address::clamp_to_edge, filter::linear, mip_filter::linear);
    float side = float(wear.get_width()) * 0.25f;
    float lod = log2(clamp(max(length(dfdx(q)), length(dfdy(q))) * side, 1.0f, side));
    float inset = 0.5f * exp2(ceil(lod)) / side;
    float2 coord = (1 + clamp(lane, inset, 1 - inset)) * 0.25f;
    float3 asphalt = wear.sample(road, coord, level(lod)).rgb;
    float irregular = atomic_value_noise(w.xz * 4) - 0.5f;
    float fade = smoothstep(0.02f, 0.86f + irregular * 0.64f, reach);
    // Avoid introducing another grid where adjacent pieces of rock
    // use different crops. Keep the branch cracks inside each tile.
    float2 border = abs(fract(pixel / 32) - 0.5f) * 32;
    float interior = 1 - smoothstep(9.0f, 15.25f, max(border.x, border.y));
    float3 rock = mix(base, texel.rgb * params.vector9.yzw, 0.24f + 0.76f * interior);
    float3 grain = alley_grain(detail, q, float4(163, 99, 25, 25), float3(31, 36, 32), true);
    float3 join = float3(31, 36, 32) * grain * ((1 + 0.14f * irregular) / 255);
    float2 grid = abs(fract(q + 0.5f) - 0.5f);
    float weight = smoothstep(0.0f, 0.14f + 0.06f * irregular, min(grid.x, grid.y));
    return mix(asphalt, mix(join, rock, weight), fade);
}

inline float3 town_fallen_road(float4 texel, float2 pixel, ShaderMaterialVertex in,
                               constant ShaderMaterialParameters& params,
                               texture2d<float> detail, texture2d<float> wear) {
    constexpr sampler photo(address::clamp_to_edge, filter::linear, mip_filter::linear, max_anisotropy(4));
    // Adjacent triangles use unrelated corners of the page. Follow
    // the drop in metres, keeping cracks in their original positions.
    float3 w = in.worldPos;
    float2 rock = float2(w.x, w.z + w.y * 1.12f);
    float damp = atomic_value_noise(rock * 2.5f) - 0.5f;
    float depth = -w.y + damp * 0.24f;
    float soil = smoothstep(0.31f, 1.42f, depth);
    float3 surface = mix(float3(35, 40, 36), float3(14, 14, 10), soil);
    float3 grain = alley_grain(detail, rock * 1.42f, float4(35, 35, 25, 25),
                                 float3(32, 35, 31), true);
    float intensity = mix(0.34f, 1.05f, smoothstep(0.16f, 0.8f, depth));
    float3 stone = surface * mix(float3(1), grain, intensity) * (1 + damp * 0.19f);
    float2 edge = abs(fract(pixel / 32) - 0.5f) * 32;
    float weight = 1 - smoothstep(8.0f, 15.25f, max(edge.x, edge.y));
    float crack = (pixel.y < 32 && pixel.x >= 32 && pixel.x < 64) ? 0.94f : 0.23f;
    float3 face = mix(stone / 255, texel.rgb * params.vector9.yzw, weight * crack);
    // At the stepped lip the road ends on two different grid lines.
    // Reflect its last intact metre into the cut, fading towards rock.
    float lip = min(52 - w.z, max(115 - w.x, 51 - w.z));
    float2 lane = float2(abs(52 - w.z), fract(w.x));
    if (w.x > 114.75f && w.z < 52) lane = float2(abs(w.z - 51), abs(w.x - 115));
    float inset = 2.0f / float(wear.get_width());
    float2 paving = (1 + clamp(lane, inset, 1 - inset)) * 0.25f;
    float3 asphalt = wear.sample(photo, paving).rgb;
    float blend = smoothstep(0.0f, 0.24f + damp * 0.19f, lip);
    float run = smoothstep(112.0f, 113.0f, w.x) * (1 - smoothstep(116.0f, 116.5f, w.x));
    return mix(face, asphalt, (1 - blend) * run * (1 - smoothstep(0.6f, 0.95f, depth)));
}

inline float3 town_notice(float3 base, float4 texel, float2 pixel, ShaderMaterialVertex in,
                          constant ShaderMaterialParameters& params, texture2d<float> atlas) {
    constexpr sampler photo(address::clamp_to_edge, filter::linear, mip_filter::linear, max_anisotropy(4));
    // Keep the original interruptions in the lettering. Pull the
    // dark pigment along V where the source paint has run.
    float2 dy = float2(0, 1.6f / float(atlas.get_height()));
    float3 high = atlas.sample(photo, in.uv - dy).rgb;
    float3 low = atlas.sample(photo, in.uv + dy).rgb;
    float run = atomic_value_noise(pixel * float2(1.45f, 0.115f));
    float3 old = mix(base, min(base, min(high, low)), 0.45f * run);
    float3 paint = texel.rgb * params.vector9.yzw;
    float loss = smoothstep(0.015f, 0.105f, paint.g - old.g);
    float fleck = atomic_value_noise(pixel * 4.3f);
    float wearAmount = 0.22f * run + loss * (0.36f + 0.36f * fleck);
    float3 enamel = mix(paint, base, 0.10f) * (1.1f - wearAmount);
    return enamel + float3(0.024f, 0.008f, 0.003f) * loss;
}

inline float3 hd_detail(float3 base, ShaderMaterialVertex in, float3 eye,
                         constant ShaderMaterialParameters& params,
                         texture2d<float> atlas, texture2d<float> detail, texture2d<float> wear) {
    if (params.vector4.x == 0) return base;
    if (params.vector9.x == 3 || params.vector9.x == 4) {
        constexpr sampler photo(address::clamp_to_edge, filter::linear, mip_filter::linear, max_anisotropy(4));
        constexpr sampler allowed(address::clamp_to_edge, filter::nearest);
        // PageRepair. Only the selected cutout palettes bypass the early
        // discard. In particular a gate and its barbed wire share one palette.
        int repair = int(params.vector6.x);
        if (repair == town_counter) return town_counter_top(in, detail);
        float2 uv = in.uv * params.vector5.zw + params.vector5.xy;
        float4 texel = detail.sample(photo, uv);
        float2 pixel = uv * 256;
        if (repair == town_shutter && pixel.x >= 64 && pixel.x < 128 && pixel.y >= 160) {
            texel = town_shutter_paint(texel, uv, detail);
        }
        if (repair == town_timber && pixel.x < 96 && pixel.y < 64) texel = town_timber_paint(texel, uv, detail);
        // The door paints this decal with continuous coverage in HD.
        if (repair == town_patrol_badge) discard_fragment();
        if (repair == town_decal) return town_decal_ink(base, texel, in, params, atlas);
        if (repair == town_hubcap) {
            // Half a wheel, reflected by the model. Keep the outer vents.
            float2 p = uv * float2(128, 256) - float2(79.9f, 127.5f);
            if (length(p) < 6.8f) return town_hub(base, texel.rgb * params.vector9.yzw, p);
        }
        if (repair == town_road_break) return town_edge_of_road(base, texel, pixel, in, params, detail, wear);
        if (repair == town_broken_road) return town_fallen_road(texel, pixel, in, params, detail, wear);
        if (repair == town_parapet && pixel.x >= 128 && pixel.x < 160 && pixel.y >= 191 && pixel.y < 208) {
            // The diagonal is a cut through a course of stone. Carry the
            // unbroken neighbouring course to the sloping silhouette.
            float2 block = float2(pixel.x - 32, max(192.6f, pixel.y));
            return detail.sample(photo, block / 256).rgb * params.vector9.yzw;
        }
        if (repair == town_gate_mesh || repair == town_fence_mesh || repair == town_cliff_mesh) {
            bool gate = repair == town_gate_mesh;
            bool sign = !gate && pixel.x >= 196 && pixel.x < 249 && pixel.y >= 170 && pixel.y < 209;
            bool mesh = gate ? pixel.x > 73 && pixel.x < 128.6f && pixel.y >= 68 && pixel.y < 152
                             : pixel.x > 132 && pixel.x < 252 && pixel.y >= 164 && pixel.y < 220;
            if (mesh && !sign) {
                if (repair == town_cliff_mesh) {
                    // Two orthogonal fence runs. Keep the posts in UV space
                    // and phase the wire in metres across mirrored, bent panels.
                    float3 p = in.worldPos;
                    float along = p.z < -100 ? p.x : p.z;
                    return town_links(float2(along * 64, -p.y * 63), float2(3, 0), float3(0.08f));
                }
                return town_links(pixel, gate ? float2(80, 69) : float2(139, 165), base);
            }
            if (sign) return town_notice(base, texel, pixel, in, params, atlas);
            if (atlas.sample(photo, in.uv).a < params.vector6.y) discard_fragment();
        }
        if (repair == town_door_panel) {
            // This palette covers one door. Its lower right quadrant starts at
            // U=224 instead of 223, and ends at V=255 instead of 254.
            // Map the full panel once from the PAL jambs, sill and lintel.
            float2 panel = (float2(-66.0f, 3.44921875f) - in.worldPos.zy) / float2(2, 2.40234375f);
            float2 doorUV = (192.5f + 62.0f * saturate(panel)) / 256;
            return detail.sample(photo, doorUV).rgb * params.vector9.yzw;
        }
        if (repair == town_siding && pixel.x >= 128 && pixel.x < 192 && pixel.y >= 208) {
            // THR0002F also covers other houses. Restrict the repair to the
            // porch walls between sill and lintel. Retain the U=128..134
            // jamb at the start of each run and the original recessed frame.
            float3 p = in.worldPos;
            p.x = abs(p.x); // Matching porches on opposite sides of town.
            bool front = abs(p.x - 98.1484375f) < 0.001f && p.z >= -66 && p.z < -64.05f;
            bool side = abs(p.z + 68) < 0.001f && p.x >= 98.128f && p.x < 100.15f;
            if ((front || side) && p.y >= 1.046f && p.y <= 3.45f) {
                float run = front ? p.z + 66 : p.x - 98.12890625f;
                float height = (p.y - 1.046875f) / 2.40234375f;
                float2 board = float2(128.5f + run * 30.8f, 223.7f + 31.5f * abs(2 * height - 1));
                // Crossfade in the groove, keeping the wood grain undistorted.
                float2 upper = float2(191 - abs(174 - board.x), board.y);
                float fade = smoothstep(0.495f, 0.505f, height) * smoothstep(0.2f, 0.28f, run);
                float3 wood = mix(detail.sample(photo, board / 256).rgb,
                                  detail.sample(photo, upper / 256).rgb, fade);
                return wood * params.vector9.yzw;
            }
        }
        if (repair == town_stucco || repair == town_shop_wall || repair == town_plaster) {
            // Source UVs rotate and cross cell borders. Keep the large stains
            // and missing plaster on the original UVs, project only the grain.
            bool shop = repair == town_shop_wall;
            float2 wall = float2(in.worldPos.x + in.worldPos.z, -in.worldPos.y);
            float4 patch = shop ? float4(77, 39, 75, 49) : float4(100, 228, 24, 24);
            float3 neutral = shop ? float3(70, 69, 61) : float3(112, 102, 79);
            if (repair == town_plaster) {
                patch = float4(3, 166, 24, 22);
                neutral = float3(82, 70, 52);
            }
            float3 grain = alley_grain(detail, wall * (shop ? 0.55f : 1.45f), patch, neutral, true);
            return base * mix(float3(1), grain, shop ? 0.92f : 0.8f);
        }
        if (repair == alley_trail) return alley_cutout(texel, float3(0.56f, 0.55f, 0.56f), 0.37f);
        if (repair == alley_panel) return alley_grille(pixel, texel, base);
        if (repair == alley_stained_wire) return alley_cutout(texel, float3(0.43f, 0.38f, 0.40f), 0.30f);
        if (repair == alley_torn_mesh) {
            float density = alley_density(atlas, in.uv);
            if (density < 0.16f) discard_fragment();
            float3 stain = mix(base, texel.rgb * params.vector9.yzw, texel.a * 0.82f);
            return alley_links(pixel - float2(96, 64), float2(12, 14), stain,
                               clamp(0.4f * (density - 0.40f), -0.06f, 0.22f));
        }
        if (repair == alley_wire) {
            float4 original = atlas.sample(photo, in.uv);
            float density = alley_density(atlas, in.uv);
            float4 wire = wear.sample(photo, uv);
            if (pixel.x < 128) {
                // Both pages share three strands. Preserve the hanging scraps
                // missing from the repaint, and texture the posts from the rails.
                float patina = atomic_value_noise(pixel * float2(3.2f, 0.79f));
                if (pixel.x < 9 || pixel.x > 119) {
                    if (original.a < params.vector6.y) discard_fragment();
                    float2 rail = float2(129 + fmod(pixel.x, 4.5f) * 0.6f, pixel.y);
                    return mix(base, wear.sample(photo, rail / 256, level(0)).rgb * 0.52f, 0.60f);
                }
                float strand = min(abs(pixel.y - 194), min(abs(pixel.y - 222), abs(pixel.y - 250)));
                if (wire.a < 0.24f && pixel.x > 70 && strand > 2
                    && mix(original.a, density, 0.66f) > 0.47f + 0.10f * (patina - 0.5f)) {
                    return base * (0.50f + patina) + 0.011f * patina;
                }
                return alley_cutout(wire, float3(0.41f, 0.43f, 0.44f), 0.24f);
            }
            float2 p = pixel - float2(128, 160);
            bool left = p.x < 64;
            bool infill = left ? p.x > 5 && p.x < 53 : p.x > 74 && p.x < 119;
            bool rail = left ? p.y > 58 && p.y < 63 : p.y > 84 && p.y < 89;
            float3 iron = wire.rgb * float3(0.63f, 0.64f, 0.63f);
            if (infill && !rail && p.y > 5 && p.y < 89) {
                if (density < 0.18f) discard_fragment();
                return alley_links(p, float2(left ? 7 : 12, 14), mix(iron, base, 0.4f), 0);
            }
            if (original.a < params.vector6.y) discard_fragment();
            float fleck = atomic_value_noise(pixel * 2.4f);
            return mix(base, iron, 0.38f) * (0.8f + 0.4f * fleck);
        }
        if (repair == alley_paving || repair == alley_drain) {
            // The damaged cell spans [96,128) x [224,256). Even the coarsest
            // grain sample must stay clear of that cell and the drain.
            float3 grain = alley_grain(wear, in.worldPos.xz * 1.48f, float4(136, 200, 36, 32),
                                       float3(24, 24, 19), true);
            float3 paving = mix(base, float3(0.060f, 0.065f, 0.050f), 0.18f) * grain;
            float rim = repair == alley_drain ? 1 - smoothstep(13.0f, 15.5f, distance(pixel, float2(239, 208))) : 0;
            float chip = repair == alley_drain ? 1 - smoothstep(10.0f, 15.0f, distance(pixel, float2(112, 239))) : 0;
            return mix(paving, texel.rgb * params.vector9.yzw, max(rim, chip));
        }
        if (repair == alley_plaster && pixel.y < 64) {
            float2 wall = float2(in.worldPos.x + in.worldPos.z, -in.worldPos.y);
            wall += 0.15f * float2(atomic_value_noise(wall * 1.8f), atomic_value_noise(wall * 1.4f + 5));
            float3 grain = alley_grain(detail, wall, float4(40, 9, 52, 46), float3(54, 53, 44), false);
            float3 plaster = mix(base, dot(base, float3(0.3f, 0.59f, 0.11f)) * float3(1, 1, 0.87f), 0.56f);
            // Some walls flip U only on the lower half of the same slab. Fade
            // both halves to the measured middle tone at their shared row.
            float middle = 1 - smoothstep(0.5f, 13.0f, abs(pixel.y - 31.5f));
            float slab = smoothstep(50.0f, 64.0f, pixel.x) * (1 - smoothstep(96.5f, 102.0f, pixel.x));
            plaster = mix(plaster, float3(57, 56, 49) / 255, middle * slab);
            return plaster * mix(float3(1), grain, 0.86f);
        }
        float allowedHere = wear.sample(allowed, uv).r;
        if (params.vector9.x == 4) {
            // Thin wire, lettering and heavily tinted palettes keep their original silhouettes
            // and colors. Transfer only fine contrast inside painted areas of the HD sheet.
            float2 d = 0.5f / float2(wear.get_width(), wear.get_height());
            float4 low = 0.25f * (detail.sample(photo, uv + d) + detail.sample(photo, uv - d)
                                + detail.sample(photo, uv + float2(d.x, -d.y))
                                + detail.sample(photo, uv + float2(-d.x, d.y)));
            constexpr float3 luma = float3(0.299f, 0.587f, 0.114f);
            float fine = dot(texel.rgb, luma) / max(texel.a, 0.01f);
            float coarse = dot(low.rgb, luma) / max(low.a, 0.01f);
            float contrast = clamp((fine - coarse) / (coarse + 0.035f), -0.5f, 0.5f);
            float weight = allowedHere * smoothstep(0.15f, 0.8f, min(texel.a, low.a));
            return base * (1.0f + contrast * weight);
        }
        float coverage = allowedHere * smoothstep(0.7f, 0.99f, texel.a);
        // Core Image supplies premultiplied RGB. Keep a little original painted variation.
        float3 rgb = texel.rgb * params.vector9.yzw / max(0.01f, texel.a);
        float3 painted = mix(base, rgb, 0.90f * coverage);
        if (repair == town_patrol_door) return patrol_crest(painted, in.worldPos, params, atlas, detail);
        return painted;
    }
    if (params.vector9.x == 1) return paving_tile(in, params, detail, params.vector4.x == 2);
    if (params.vector9.x == 2) {
        if (params.vector4.x == 2) return street_tile(in, eye, params, detail, wear);
        constexpr sampler tileSampler(address::clamp_to_edge, filter::linear, mip_filter::linear,
                                      max_anisotropy(4));
        return detail.sample(tileSampler, in.uv * params.vector5.zw + params.vector5.xy).rgb;
    }
    return asphalt_detail(base, in, eye, params, atlas, detail, wear);
}
