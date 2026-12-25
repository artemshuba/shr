import AtomicBase

extension MeshDepthBias {
    /// For a face with `depth` layers above it. Each one yields to the next where they share a plane.
    static func layer(_ depth: Int) -> MeshDepthBias {
        guard depth > 0 else { return .none }

        return MeshDepthBias(constant: -decal.constant * Float(depth), slopeScale: -decal.slopeScale * Float(depth))
    }
}
