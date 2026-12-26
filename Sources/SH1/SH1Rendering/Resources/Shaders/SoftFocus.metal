// The four layers of func_800D0608 (MAP3_S02) add up to a quarter each of the pixels above, below, left and right.
// vector0.xy is the size of a pixel of the console, z the number of samples. vector1.x is the picture to keep this one
// in, and y whether the other one is there. z is what the layers lose to rounding, but nothing gets darker than w.
fragment float4 scene_soft_focus(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                                 uint sample [[sample_id]],
                                 constant ShaderMaterialFrame& frame [[buffer(1)]],
                                 constant ShaderMaterialParameters& params [[buffer(5)]],
                                 texture2d_array<float, access::read_write> pictures [[texture(18)]]) {
    uint2 pixel = uint2(in.position.xy);
    int2 last = int2(pictures.get_width(), pictures.get_height()) - 1;
    uint samples = uint(params.vector0.z), kept = uint(params.vector1.x);
    if (any(int2(pixel) > last) || sample >= samples) { return previous; }

    pictures.write(float4(combat_encode(combat_display(previous.rgb, frame)), 1), pixel, kept * samples + sample);
    if (params.vector1.y <= 0) { return previous; }

    int2 across = int2(int(round(params.vector0.x)), 0), down = int2(0, int(round(params.vector0.y)));
    float3 rgb = 0;
    for (int2 offset : { across, -across, down, -down }) {
        uint2 place = uint2(clamp(int2(pixel) + offset, int2(0), last));
        rgb += pictures.read(place, (1 - kept) * samples + sample).rgb / 4;
    }
    rgb = max(rgb - params.vector1.z, min(rgb, params.vector1.w));
    return float4(atomic_invert_view_transform(combat_decode(rgb), frame), 1.0f);
}
