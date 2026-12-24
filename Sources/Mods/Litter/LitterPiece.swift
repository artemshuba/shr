import AtomicEnvironment
import simd

/// A leaf or a sheet of paper in the street.
struct LitterPiece {
    enum Kind: Hashable {
        case leaf(LitterLeaf), note, newspaper
    }

    /// In metres in the coordinates of the disc.
    let center: SIMD3<Float>
    let kind: Kind
    /// Chooses the color of a leaf or the picture of a paper.
    let variant: Int
    /// Half the longer side in metres, and the direction in radians.
    let radius, yaw: Float
    /// How far the halves of a leaf rise from the ground, as a slope. For paper, how high its wrinkles are in metres.
    let fold: Float

    /// How hard it is to kick, relative to a leaf.
    var weight: Float {
        switch kind {
        case .leaf(.twig): 1.6
        case .leaf: 1
        case .note: 1.4
        case .newspaper: 4
        }
    }

    /// How the piece answers the wind.
    /// - Parameter weight: From 0 for dry and loose to 1 for wet and stuck. Speeds are in metres per second.
    func wind(weight: Float) -> WindBody.Kind {
        // Few are so loose that a breeze moves them. A gust thins a heap out and does not sweep it away.
        let hold = 1 + 1.9 * weight
        return switch kind {
        case .leaf(.twig):
            WindBody.Kind(fallSpeed: 5, radius: radius, slideSpeed: 3.2 * hold, liftSpeed: .infinity)
        case .leaf:
            WindBody.Kind(
                fallSpeed: 1 + 0.6 * weight, radius: radius, slideSpeed: 1.4 * hold, liftSpeed: 2.1 * hold)
        case .note:
            WindBody.Kind(fallSpeed: 1.6, radius: radius, slideSpeed: 2 * hold, liftSpeed: 3.6 * hold)
        case .newspaper:
            WindBody.Kind(fallSpeed: 2.4, radius: radius, slideSpeed: 2.9 * hold, liftSpeed: .infinity)
        }
    }
}
