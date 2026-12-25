import SH1Assets

/// field_EC and field_EE: what the legs and the upper half of Cybil do. Mostly both do the same.
enum MonsterCybilAct: Int, Sendable {
    case walk = 1
    case aim
    case shoot
    case reach = 5
    case strangle
    case letGo
    case strike
    case flinch
    case lower
    /// She falls off the horse.
    case dismount
    case ride

    var motion: MonsterCybilMotion {
        switch self {
        case .walk: .walk
        case .aim: .aim
        case .shoot: .shoot
        case .reach: .reach
        case .strangle: .strangle
        case .letGo: .letGo
        case .strike: .strike
        case .flinch: .flinch
        case .lower: .lower
        case .dismount: .dismount
        case .ride: .ride
        }
    }
}
