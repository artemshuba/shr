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
}
