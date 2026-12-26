import Foundation
import SH1Assets

/// An optional addition to the interiors that lives outside the base game, like a ``StreetMod`` for the streets.
///
/// Without a mod that describes its light, an interior has the ``LightingMode/enhanced`` of the streets. For each addition, the first mod in the
/// list that has one for the location wins.
package protocol RoomMod: Sendable {
    /// The titles of ``draft(in:)`` and ``detail(of:pictures:)``, wherever they are.
    var switches: [ModSwitch] { get }

    /// The light of a location, or `nil` for one that the mod does not know.
    func lighting(of location: Location) -> RoomLighting?

    /// Snow that comes in, or `nil` for a location that stays closed. It needs ``lighting(of:)``.
    func draft(in location: Location) -> RoomDraft?

    /// Finer patterns for the surfaces, or `nil` for a location that keeps those of the disc. It works in every
    /// ``LightingMode``, and is on until the player chooses otherwise.
    /// - Parameter directory: The player's own pictures. They are not part of the app.
    func detail(of location: Location, pictures directory: URL?) -> RoomDetail?
}

extension RoomMod {
    package var switches: [ModSwitch] { [] }

    package func lighting(of location: Location) -> RoomLighting? { nil }

    package func draft(in location: Location) -> RoomDraft? { nil }

    package func detail(of location: Location, pictures directory: URL?) -> RoomDetail? { nil }
}
