import SH1Assets

/// Practice presets in menu order. ``EncounterSpawner`` places their enemies.
package enum CombatOpponents: CaseIterable, Sendable {
    case groaners, ground, hover, glide, scratcherCeiling, scratcherGround, creepers, rompers, stalkers, mumblers
    case wormheads, nightFlutter, nurses, doctor, larvalStalkers
    case bloodsuckers, bloodPack, fedBloodsuckers
    case splitHead, twinfeeler, floatstinger, monsterCybil, monsterIncubator, incubus

    /// Where they fight. Every boss has a room of its own, and the others come to the street.
    package var location: Location {
        switch self {
        case .splitHead: .boilerRoom
        case .twinfeeler: .mall
        case .floatstinger: .roof
        case .monsterCybil: .carousel
        case .monsterIncubator, .incubus: .nowhere
        default: .opening
        }
    }

    /// Where Harry stands and looks as the fight begins. Nil for the usual place of the map.
    var start: (place: SIMD2<Float>, yaw: Float)? {
        // LAST3.DMS, HERO in its last picture, 670. -129 of 4096 units a turn.
        self == .incubus ? ([140.301, 104.102], -129 * .pi / 2048) : nil
    }
    /// The light of the fight. Nil for the one that the map has.
    var lamp: MapLamp? { self == .incubus ? .incubus : nil }

    /// Whom a place starts with.
    static func first(at location: Location) -> Self {
        allCases.first { $0.location == location } ?? .groaners
    }

    /// The menu item.
    package var title: String {
        switch self {
        case .groaners: "Two Groaners"
        case .ground: "Air Screamer — Ground"
        case .hover: "Air Screamer — Hover"
        case .glide: "Air Screamer — Glide"
        case .scratcherCeiling: "Hanged Scratcher — Ceiling"
        case .scratcherGround: "Hanged Scratcher — Ground"
        case .creepers: "Creepers"
        case .rompers: "Rompers"
        case .stalkers: "Stalkers"
        case .mumblers: "Mumblers"
        case .wormheads: "Wormheads"
        case .nightFlutter: "Night Flutter"
        case .nurses: "Puppet Nurses"
        case .doctor: "Puppet Doctor"
        case .larvalStalkers: "Larval Stalkers"
        case .bloodsuckers: "Bloodsuckers — Hungry"
        case .bloodPack: "Bloodsuckers — Blood Pack"
        case .fedBloodsuckers: "Bloodsuckers — Fed"
        case .splitHead: "Split Head"
        case .twinfeeler: "Twinfeeler"
        case .floatstinger: "Floatstinger"
        case .monsterCybil: "Monster Cybil"
        case .monsterIncubator: "Monster Incubator"
        case .incubus: "Incubus"
        }
    }

    /// The enemies' name in the HUD.
    package var name: String {
        switch self {
        case .groaners: "Groaners"
        case .ground, .hover, .glide: "Air Screamer"
        case .scratcherCeiling, .scratcherGround: "Hanged Scratcher"
        case .bloodsuckers, .bloodPack, .fedBloodsuckers: "Bloodsuckers"
        case .creepers, .rompers, .stalkers, .mumblers, .wormheads, .nightFlutter, .nurses, .doctor,
            .larvalStalkers, .splitHead, .twinfeeler, .floatstinger, .monsterCybil, .monsterIncubator, .incubus:
            title
        }
    }
}
