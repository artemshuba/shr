import SH1Game
import simd

/// What the blood of a monster looks like, after the palettes of the original's spray.
struct BloodColor {
    /// The share of the light that it returns, in linear values.
    let main: SIMD3<Float>
    /// Of the loose drops that differ from the rest.
    let accent: SIMD3<Float>
    /// How many of them there are, from 0 to 1.
    let accentShare: Float

    init(_ blood: BloodSource) {
        switch blood {
        case .harry, .groaner, .splitHead, .air, .romper, .mumbler, .puppet, .monsterCybil,
            .monsterIncubator, .incubus:
            main = [0.3, 0.008, 0.01]
            accent = [0.13, 0.003, 0.005]
            accentShare = 0.4
        case .creeper, .scratcher, .bloodsucker:
            main = [0.14, 0.125, 0.012]
            accent = [0.05, 0.055, 0.01]
            accentShare = 0.4
        case .twinfeeler, .floatstinger:
            main = [0.07, 0.17, 0.02]
            accent = [0.16, 0.1, 0.015]
            accentShare = 0.3
        case .stalker:
            main = [0.026, 0.016, 0.007]
            accent = [0.36, 0.2, 0.015]
            accentShare = 0.35
        }
    }
}
