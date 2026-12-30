// func_800E3F30 draws the last picture over half of the new one. The history keeps every sample of a pixel by itself.
// vector0.x is the share of the last picture, y whether this one takes its place, and z what a fade takes from it then.
// w is what the chip loses when it halves the sum of both. vector1.x is the share of the new picture, and y the
// brightness screen, negative if the scene also keeps every pixel from getting darker than that. A picture that a scene
// has kept lies in the second half of the history: vector1.z is how much of the new picture it covers, and w whether it
// is this one. vector2 is the layout of the history, see PictureMemory.
fragment float4 scene_afterimage(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                                 uint sample [[sample_id]],
                                 constant ShaderMaterialFrame& frame [[buffer(1)]],
                                 constant ShaderMaterialParameters& params [[buffer(5)]],
                                 texture2d<float, access::read_write> history [[texture(18)]]) {
    uint2 pixel = uint2(in.position.xy);
    uint samples = uint(params.vector2.z);
    if (any(pixel >= uint2(params.vector2.xy)) || sample >= samples) { return previous; }

    float3 rgb = combat_encode(combat_display(previous.rgb, frame));
    uint2 last = picture_place(pixel, sample, params.vector2);
    uint2 kept = picture_place(pixel, sample + samples, params.vector2);
    if (params.vector1.w > 0) { history.write(float4(rgb, 1), kept); }
    if (params.vector1.z > 0) { rgb = mix(rgb, history.read(kept).rgb, params.vector1.z); }
    rgb *= params.vector1.x;
    if (params.vector0.x > 0) { rgb += history.read(last).rgb * params.vector0.x; }
    // The chip never makes the brightness screen itself darker, because that has a color without a rest.
    float bottom = abs(params.vector1.y);
    rgb = max(rgb - params.vector0.w, min(rgb, bottom));
    if (params.vector1.y < 0) { rgb = max(rgb, bottom); }
    if (params.vector0.y > 0) { history.write(float4(max(rgb - params.vector0.z, 0), 1), last); }
    if (params.vector1.x >= 1) { return previous; }
    return float4(atomic_invert_view_transform(combat_decode(rgb), frame), 1.0f);
}
