/// A PAL overlay with its own copy of the Groaner's code. MAP4_S02 and MAP6_S00 spawn Wormheads, the others
/// Groaners. The code never asks which of the two it moves. Only MAP2_S00 differs from the other copies.
package enum GroanerMap: String, CaseIterable, Sendable {
    case map2S00 = "MAP2_S00"
    case map2S02 = "MAP2_S02"
    case map4S02 = "MAP4_S02"
    case map5S01 = "MAP5_S01"
    case map6S00 = "MAP6_S00"

    package enum Species: Sendable {
        case groaner, wormhead
    }

    package var species: Species {
        switch self {
        case .map4S02, .map6S00: .wormhead
        case .map2S00, .map2S02, .map5S01: .groaner
        }
    }

    /// The first Groaners of the game are duller and, below Hard, slower than all later ones.
    package var early: Bool { self == .map2S00 }
}
