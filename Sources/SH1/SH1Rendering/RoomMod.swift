import SH1Assets

/// An optional addition to the interiors that lives outside the base game, like a ``StreetMod`` for the streets.
///
/// An interior has ``LightingMode/enhanced`` only if a mod describes its light.
package protocol RoomMod: Sendable {
    /// The light of a location, or `nil` for one that the mod does not know.
    func lighting(of location: Location) -> RoomLighting?

    /// Snow that comes in, or `nil` for a location that stays closed. It needs ``lighting(of:)``.
    func draft(in location: Location) -> RoomDraft?
}
