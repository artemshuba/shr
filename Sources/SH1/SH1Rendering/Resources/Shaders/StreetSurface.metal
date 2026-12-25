// SurfaceShaders defines STREET_DETAIL and STREET_LAYER for the mods that change the surfaces of the street.
inline float3 street_color(float3 base, ShaderMaterialVertex in, float3 eye,
                           constant ShaderMaterialParameters& params, texture2d<float> atlas,
                           texture2d<float> detail, texture2d<float> wear, texture2d<float> layer) {
    float3 color = base;
#ifdef STREET_DETAIL
    color = STREET_DETAIL(color, in, eye, params, atlas, detail, wear);
#endif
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
    // OpeningLight.apply stretches the ramp and lifts the picture in vector3.
    float sample = clamp(z * 8.0f * (1.0f + params.vector3.x), 0.0f, 127.0f);
    int i = int(sample);
    return mix(float(depthRamp[i]), float(depthRamp[min(i + 1, 127)]),
               fract(sample)) * (params.vector0.w / 255.0f);
}

inline float3 opening_linear(float3 surface, float3 haze, float lift = 0.0f) {
    // The PS1 adds the modulated texture and a Gouraud fog polygon
    // after quantizing each pass. Average the 16 dither phases instead
    // of imposing a screen-space pixel grid. In 8-bit units this is
    // max(c - 4, 0), with white at 31 * 8. TIMs are UNORM RGB555.
    float3 rgb = saturate((max(surface - 4.0f, 0.0f) + max(haze - 4.0f, 0.0f) + lift) / 248.0f);
    // Do the PS1 blend in display RGB. Decode exactly once for
    // Atomic's linear output before its final sRGB conversion.
    return select(pow((rgb + 0.055f) / 1.055f, 2.4f), rgb / 12.92f, rgb <= 0.04045f);
}

// Some faces of the disc have no normal, and no lamp lights them.
inline float3 unit_normal(float3 normal) {
    float square = dot(normal, normal);
    return square > 0.0f ? normal / sqrt(square) : normal;
}
