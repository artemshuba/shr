import SH1Game
import SHCore
import simd

/// What happens in the street during one frame, for the update of a ``StreetAddition``.
package struct StreetFrame {
    /// The camera, relative to ``StreetScene/origin``.
    package let view: CameraView
    /// The latest bullets that reached no enemy. `nil` without combat.
    package let strayShots: StrayShots?
    /// Seconds of the game's clock, which stands still in a pause and can start over.
    package let time: Double
    /// Where Harry and the enemies stand, in the coordinates of the disc. Harry comes first.
    package let walkers: [SIMD3<Float>]
    /// The wind of the mods that are on. `nil` without such a mod.
    package internal(set) var wind: AirFlow?
}
