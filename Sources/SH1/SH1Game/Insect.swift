/// One insect of ``AlleyInsects`` to draw.
package struct Insect: Equatable, Sendable {
    package enum Kind: Int, Sendable {
        case moth, crawler
    }

    package let kind: Kind
    package let position: SIMD3<Float>
    /// Which of the four pictures it shows.
    package let step: Int
}
