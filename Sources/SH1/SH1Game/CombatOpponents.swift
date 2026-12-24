/// Practice presets in menu order. ``EncounterSpawner`` places their enemies.
package enum CombatOpponents: CaseIterable, Sendable {
    case groaners, ground, hover, glide, scratcherCeiling, scratcherGround, creepers, rompers, stalkers, mumblers
    case wormheads, nightFlutter, nurses, doctor, larvalStalkers
    case bloodsuckers, bloodPack, fedBloodsuckers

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
            .larvalStalkers:
            title
        }
    }
}
