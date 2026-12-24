import simd

/// A window that the Air Screamer breaks, with the values that the scene gives to sharedFunc_800CCB8C.
enum GlassPane: Equatable, Sendable {
    /// The window by the radio, which only cracks open.
    case first
    /// The window that the bird comes through.
    case second

    /// The middle of the pane in the disc's axes, in metres.
    var center: SIMD3<Float> {
        switch self {
        case .first: [0.8, -1.4, 267.7]
        case .second: [0.8, -1.4, 273.9]
        }
    }

    /// Metres a second.
    var speed: Float { self == .first ? 2.5 : 3 }
    var shardSize: Float { self == .first ? 0.05 : 0.08 }
    /// Half the width and half the height in metres.
    var extent: SIMD2<Float> { self == .first ? [0.6, 0.4] : [0.4, 0.4] }
    /// Metres between the shards.
    var spacing: Float { self == .first ? 0.1 : 0.058 }

    /// Where the scene plays its sounds, which is not where the pane is.
    var soundSource: SIMD3<Float> {
        switch self {
        case .first: [0.8, 1.8, -267.7]
        case .second: [0.8, 1.8, -264.1]
        }
    }
}
