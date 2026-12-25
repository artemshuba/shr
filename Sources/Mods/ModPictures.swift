import Foundation
import SH1Rendering

/// Where the mods keep the player's own pictures. They stay outside the app and its repository.
package enum ModPictures {
    private static let streets = "Art/Street/Local"
    private static let rooms = "Art/Rooms/Local"

    /// The folders with the pictures that the player has.
    /// - Parameter roots: The folders where the game may lie. The pictures are next to it, and the first match wins.
    package static func folders(near roots: [URL]) -> PictureFolders {
        PictureFolders(streets: folder(streets, near: roots), rooms: folder(rooms, near: roots))
    }

    private static func folder(_ path: String, near roots: [URL]) -> URL? {
        roots.lazy.map { $0.deletingLastPathComponent().appending(path: path) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }
}
