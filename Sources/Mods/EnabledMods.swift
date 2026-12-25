import SH1Rendering

/// The mods compiled into the game. Remove a line to build without that mod.
package enum EnabledMods {
    package static let street: [any StreetMod] = [
        StreetAsphalt(),
        SurfaceImpacts(),
        Gunfire(),
        OvercastSky(),
        StreetLitter(),
        StreetWind(),
    ]

    package static let rooms: [any RoomMod] = [
        CafeLight()
    ]
}
