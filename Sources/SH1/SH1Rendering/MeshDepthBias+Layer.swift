import AtomicBase

extension MeshDepthBias {
    /// For a face with `depth` layers above it. Each one yields to the next where they share a plane, and the ordinary
    /// layer 0 to the decals at -1.
    static func layer(_ depth: Int) -> MeshDepthBias {
        guard depth != 0 else { return .none }

        return MeshDepthBias(constant: -decal.constant * Float(depth), slopeScale: -decal.slopeScale * Float(depth))
    }
}
