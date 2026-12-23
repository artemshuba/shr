import SH1Game
import SHCore

/// What happens in the street during one frame, for the update of a ``StreetAddition``.
package struct StreetFrame {
    /// The camera, relative to ``StreetScene/origin``.
    package let view: CameraView
    /// The latest bullets that reached no enemy. `nil` without combat.
    package let strayShots: StrayShots?
}
