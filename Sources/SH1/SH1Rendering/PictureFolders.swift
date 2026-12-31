import Foundation

/// Where the player's own pictures lie. They are not part of the app, and only the mods read them.
package struct PictureFolders: Sendable {
    /// For each ``StreetMod``.
    let streets: URL?
    /// For each ``RoomMod``.
    let rooms: URL?

    package var isEmpty: Bool { streets == nil && rooms == nil }

    package init(streets: URL? = nil, rooms: URL? = nil) {
        self.streets = streets
        self.rooms = rooms
    }
}
