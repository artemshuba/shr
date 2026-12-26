// func_800E3F30 draws the last picture over half of the new one. The history keeps every sample of a pixel by itself.
// vector0.x is the share of the last picture, y whether this one takes its place, and z what a fade takes from it then.
// vector1.x is the share of the new picture, and y the darkest that a pixel gets.
fragment float4 scene_afterimage(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                                 uint sample [[sample_id]],
                                 constant ShaderMaterialFrame& frame [[buffer(1)]],
                                 constant ShaderMaterialParameters& params [[buffer(5)]],
                                 texture2d_array<float, access::read_write> history [[texture(18)]]) {
    uint2 pixel = uint2(in.position.xy);
    if (pixel.x >= history.get_width() || pixel.y >= history.get_height() || sample >= history.get_array_size()) {
        return previous;
    }

    float3 rgb = combat_encode(combat_display(previous.rgb, frame));
    rgb *= params.vector1.x;
    if (params.vector0.x > 0) { rgb += history.read(pixel, sample).rgb * params.vector0.x; }
    rgb = max(rgb, params.vector1.y);
    if (params.vector0.y > 0) { history.write(float4(max(rgb - params.vector0.z, 0), 1), pixel, sample); }
    if (params.vector1.x >= 1) { return previous; }
    return float4(atomic_invert_view_transform(combat_decode(rgb), frame), 1.0f);
}
