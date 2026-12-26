import SH1Rendering

/// The mods compiled into the game. Remove a line to build without that mod.
package enum EnabledMods {
    package static let street: [any StreetMod] = [
        StreetAsphalt(),
        SurfaceImpacts(),
        Gunfire(),
        Blood(),
        OvercastSky(),
        StreetLitter(),
        StreetWind(),
        SteadyStance(),
    ]

    package static let rooms: [any RoomMod] = [
        CafeLight(),
        CafeTextures(),
    ]

    package static let loading: [any LoadingMod] = [
        CleanLoadingScreen()
    ]

    /// Everything that the player can turn on and off, in the order of the lists.
    package static var switches: [ModSwitch] {
        street.filter(\.hasSwitch).map { ModSwitch($0.title, needsEnhancedLighting: $0.needsEnhancedLighting) }
            + rooms.flatMap(\.switches) + loading.map { ModSwitch($0.title) }
    }
}
