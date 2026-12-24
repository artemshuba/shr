// Moves every piece of litter to its place, see LitterDeformer.swift.
//
// First the camera. Then for each piece its center with a scale of 0 or 1, and its turn as a quaternion.
inline float3 litter_turn(float4 turn, float3 v) {
    return v + 2.0f * cross(turn.xyz, cross(turn.xyz, v) + turn.w * v);
}

kernel void litter_place(const device AtomicMeshVertex* rest [[buffer(0)]],
                         device AtomicMeshVertex* placed [[buffer(1)]],
                         constant float4* places [[buffer(2)]],
                         const device uint* owners [[buffer(3)]],
                         uint index [[thread_position_in_grid]]) {
    float4 place = places[1 + owners[index] * 2], turn = places[2 + owners[index] * 2];
    uint corner = index % 3, first = index - corner;
    float3 a = float3(rest[first].position), b = float3(rest[first + 1].position), c = float3(rest[first + 2].position);

    // Shaders darken the back of a triangle, but a thin leaf has two equal sides. So a triangle seen from behind is
    // wound the other way.
    float3 face = litter_turn(turn, cross(b - a, c - a));
    bool back = dot(face, places[0].xyz - place.xyz - litter_turn(turn, a)) < 0.0f;
    AtomicMeshVertex v = rest[back && corner > 0 ? first + 3 - corner : index];
    float3 side = litter_turn(turn, float3(v.normal)) * (back ? -1.0f : 1.0f);

    // It also lets the light through: the more it is tilted, the more it is lit as if it lay flat.
    float3 normal = side + float3(0.0f, litter_glow * (1.0f - abs(litter_turn(turn, float3(0.0f, 1.0f, 0.0f)).y)), 0.0f);
    normal -= min(dot(normal, side), 0.0f) * side;
    v.position = place.xyz + litter_turn(turn, float3(v.position) * place.w);
    v.normal = dot(normal, normal) > 1e-6f ? normalize(normal) : side;
    placed[index] = v;
}
