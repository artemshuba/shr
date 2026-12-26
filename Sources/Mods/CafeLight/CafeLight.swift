import SH1Assets
import SH1Rendering
import simd

/// The light of the Café 5to2: a cold day behind the shop front. The original paints the tubes over the counter gray, so
/// they are off here too.
package struct CafeLight: RoomMod {
    private static let draftTitle = "Snow Through Windows"
    /// Metres in front of the frames, so that they do not shade the room from their own window.
    private static let sill: Float = 1.08
    private static let daylight = SIMD3<Float>(0.62, 0.78, 1)

    private static let laminate = RoomLighting.Finish(roughness: 0.35, specular: 0.9)

    /// The tiles, the counter and the benches. Everything else is matte.
    private static let finishes = [
        TexturePalette("THRCF1", 0): RoomLighting.Finish(roughness: 0.45, specular: 0.7),
        TexturePalette("THRCF1", 5): laminate,
        TexturePalette("THRCF4", 4): laminate,
        TexturePalette("THRCF4", 2): RoomLighting.Finish(roughness: 0.5, specular: 0.6),
    ]

    package init() {}

    package func lighting(of location: Location) -> RoomLighting? {
        guard location == .cafe else { return nil }

        return RoomLighting(
            sky: RoomLighting.Sky(toward: [-0.85, 0.62, 0.3], color: Self.daylight * 3), panels: Self.windows,
            walls: Self.walls,
            volume: (low: [0.75, 0, -275], high: [7.75, 3.5, -265]), bounce: [0.2, 0.16, 0.12],
            rest: [0.008, 0.0085, 0.01],
            // Hardly brighter than the back of the room. Air has one color everywhere, and would light up the far walls.
            haze: RoomLighting.Haze(color: [0.011, 0.0095, 0.013], density: 0.075, start: 1),
            outside: ["THR0001F"], unpainting: 0.1, finishes: Self.finishes)
    }

    package let switches = [ModSwitch(draftTitle, needsEnhancedLighting: true)]

    package func draft(in location: Location) -> RoomDraft? {
        guard location == .cafe else { return nil }

        // The Air Screamer comes through one of them, and both are open afterwards.
        return RoomDraft(
            title: Self.draftTitle,
            openings: [
                RoomDraft.Opening(from: [0.9, 1.05, -274.85], to: [0.9, 2.05, -273.5]),
                RoomDraft.Opening(from: [0.9, 1.05, -268.35], to: [0.9, 2.05, -267]),
            ],
            direction: [1, 0, 0], while: .brokenWindow)
    }

    /// Outside, below the panes. The map has no wall behind the benches, where nobody sees it.
    private static let walls = [
        RoomLighting.Wall(from: [0.35, -0.2, -275.5], to: [0.64, 0.3, -264.5]),
        RoomLighting.Wall(from: [0.35, -0.2, -274.85], to: [0.64, 0.95, -273.5]),
        RoomLighting.Wall(from: [0.35, -0.2, -272.5], to: [0.64, 0.95, -271]),
        RoomLighting.Wall(from: [0.35, -0.2, -268.35], to: [0.64, 0.95, -267]),
    ]

    /// The panes below the blinds. Little light passes the slats and the posters.
    private static let windows = [
        window(from: [-274.85, 1], to: [-273.5, 1.55]), window(from: [-273.35, 0.5], to: [-272.65, 1.5]),
        window(from: [-272.5, 1.3], to: [-271, 1.65]), window(from: [-270.85, 0.6], to: [-270.15, 1.45]),
        window(from: [-269.91, 0.5], to: [-269.09, 1.81]), window(from: [-268.35, 1], to: [-267, 1.5]),
        window(from: [-266.85, 0.5], to: [-266.15, 1.5]),
    ]

    /// - Parameters:
    ///   - low: Along the shop front, and above the floor.
    private static func window(from low: SIMD2<Float>, to high: SIMD2<Float>) -> RoomLighting.Panel {
        let middle = (low + high) / 2
        return RoomLighting.Panel(
            middle: [sill, middle.y, middle.x], direction: [1, 0, 0], size: high - low, color: daylight * 16)
    }
}
