import SH1Assets
import SH1Rendering

extension ModLocations {
    /// The maps with the ordinary streets of the town: asphalt, trees and a sky. The other side of the town has rusty
    /// grates instead, and no leaf falls there.
    static let foggyTown = only([
        .opening, .town,
        // The streets of the center.
        Location(MapName(2, 2)),
        // The resort by the lake.
        Location(MapName(5, 1)),
    ])
}
