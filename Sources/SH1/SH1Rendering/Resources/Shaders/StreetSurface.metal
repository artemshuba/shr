// The selection of a palette happens once per triangle. Local UVs are used only
// to soften detail over bright paint and circular features authored inside a page.
inline float protected_disc(float2 pixel, float4 disc) {
    return disc.w > 0 ? smoothstep(disc.z, disc.w, distance(pixel, disc.xy)) : 1.0f;
}

inline float3 street_detail(float3 base, ShaderMaterialVertex in, float3 eye,
                            constant ShaderMaterialParameters& params,
                            texture2d<float> atlas, texture2d<float> detail, texture2d<float> wear) {
    if (params.vector4.x == 0) return base;
    float4 page = params.vector9;
    float2 pixel = fmod(in.uv * float2(atlas.get_width(), atlas.get_height()), page.xy);
    float weight = min(protected_disc(pixel, params.vector10), protected_disc(pixel, params.vector11));
    if (page.w > 0) weight *= 1.0f - smoothstep(page.z, page.w, base.g);
    return layered_color(base, weight, in.worldPos, eye, params, detail, wear);
}

// SurfaceLayer defines STREET_LAYER while a mod draws over the street.
inline float3 street_color(float3 base, ShaderMaterialVertex in, float3 eye,
                           constant ShaderMaterialParameters& params, texture2d<float> atlas,
                           texture2d<float> detail, texture2d<float> wear, texture2d<float> layer) {
    float3 color = street_detail(base, in, eye, params, atlas, detail, wear);
#ifdef STREET_LAYER
    color = STREET_LAYER(color, in, params, detail, layer);
#endif
    return color;
}

inline float opening_fog(float3 position, constant ShaderMaterialFrame& frame,
                         constant ShaderMaterialParameters& params) {
    // Perspective clip W is forward depth. Interpolate adjacent
    // entries for continuous movement at native display resolution.
    float z = (frame.viewProj * float4(position, 1)).w;
    float sample = clamp(z * 8.0f, 0.0f, 127.0f);
    int i = int(sample);
    return mix(float(depthRamp[i]), float(depthRamp[min(i + 1, 127)]),
               fract(sample)) * (params.vector0.w / 255.0f);
}

inline float3 opening_linear(float3 surface, float3 haze) {
    // The PS1 adds the modulated texture and a Gouraud fog polygon
    // after quantizing each pass. Average the 16 dither phases instead
    // of imposing a screen-space pixel grid. In 8-bit units this is
    // max(c - 4, 0), with white at 31 * 8. TIMs are UNORM RGB555.
    float3 rgb = saturate((max(surface - 4.0f, 0.0f) + max(haze - 4.0f, 0.0f)) / 248.0f);
    // Do the PS1 blend in display RGB. Decode exactly once for
    // Atomic's linear output before its final sRGB conversion.
    return select(pow((rgb + 0.055f) / 1.055f, 2.4f), rgb / 12.92f, rgb <= 0.04045f);
}
