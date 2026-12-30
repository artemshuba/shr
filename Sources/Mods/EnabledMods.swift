import SH1Rendering

/// The mods compiled into the game. Remove a line to build without that mod.
package enum EnabledMods {
    /// The pictures first, then what happens in the streets, then the fights.
    package static let street: [any StreetMod] = [
        HDTextures(),
        OvercastSky(),
        LeavesAndLitter(),
        Wind(),
        BulletImpacts(),
        MuzzleFlashAndSmoke(),
        BloodSpray(),
        GroundedFeet(),
    ]

    package static let rooms: [any RoomMod] = [
        CafeLight(),
        HDTextures(),
        Wind(),
    ]

    package static let loading: [any LoadingMod] = [
        CleanLoadingScreen()
    ]

    /// Everything that the player can turn on and off, in the order of the lists. A mod that is on several lists has
    /// one switch.
    package static var switches: [ModSwitch] {
        let all = street.filter(\.hasSwitch).map(\.menuSwitch) + rooms.flatMap(\.switches) + loading.map(\.menuSwitch)
        return all.reduce(into: []) { switches, mod in
            if !switches.contains(where: { $0.id == mod.id }) { switches.append(mod) }
        }
    }
}
