/// A triangle mesh in which every corner follows one joint, as the games' own models store it: a corner is a
/// point in its joint's space, so a pose is only a transform per joint.
public struct CharacterSkin: Sendable {
    /// A triangle corner.
    public struct Corner: Sendable {
        public let joint: Int
        /// In the space of ``joint``.
        public let point: SIMD3<Float>
        /// The outward unit normal in the space of ``joint``. Only lit materials read it.
        public let normal: SIMD3<Float>
        public let uv: SIMD2<Float>

        public init(joint: Int, point: SIMD3<Float>, normal: SIMD3<Float> = [0, 1, 0], uv: SIMD2<Float>) {
            self.joint = joint
            self.point = point
            self.normal = normal
            self.uv = uv
        }
    }

    /// Triangles shown and hidden together, three corners each.
    public struct Part: Sendable {
        /// Names an interchangeable part, such as one of several hands. `nil` for one that is always shown.
        public let variant: Int?
        public let corners: [Corner]

        public init(variant: Int? = nil, corners: [Corner]) {
            self.variant = variant
            self.corners = corners
        }
    }

    public let jointCount: Int
    public let parts: [Part]

    public init(jointCount: Int, parts: [Part]) {
        precondition(
            parts.allSatisfy { $0.corners.allSatisfy { (0..<jointCount).contains($0.joint) } },
            "a corner on a missing joint")
        self.jointCount = jointCount
        self.parts = parts.filter { !$0.corners.isEmpty }
    }
}
