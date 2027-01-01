import Foundation
import SH1Rendering

/// The pictures of HD Textures, which the player installs apart from the game.
///
/// A pack is a folder with a `mod.json` next to its pictures. It holds only data. The code that draws them is part of
/// the game. See `Mods/HDTextures/README.md` for the layout.
package struct TexturePack: Equatable, Sendable {
    /// What a search has found.
    package enum Status: Equatable, Sendable {
        case missing
        /// For another version of the game.
        case unsupported
        case installed(TexturePack)

        package var pack: TexturePack? {
            if case .installed(let pack) = self { pack } else { nil }
        }
    }

    /// The `mod.json` of a pack.
    private struct Description: Decodable {
        let id: String
        /// Of the files, not of the pictures.
        let format: Int
        let version: String
    }

    /// The folder for packs in the player's library.
    package static let userFolder = URL.applicationSupportDirectory.appending(
        path: "SHR/Mods", directoryHint: .isDirectory)

    private static let id = "hd-textures", description = "mod.json"
    /// Goes up when the game can no longer read older packs.
    private static let format = 1
    private static let streets = "Streets", rooms = "Rooms"

    /// Of the pictures, such as "0.1".
    package let version: String
    package let folder: URL

    package var pictures: PictureFolders {
        PictureFolders(streets: subfolder(Self.streets), rooms: subfolder(Self.rooms))
    }

    /// Looks through the folders in `directory`. The name of the folder of the pack does not matter. With several, the
    /// first by name that this game can read wins.
    package static func find(in directory: URL) -> Status {
        let found = folders(in: directory).compactMap(status)
        return found.first { $0.pack != nil } ?? found.first ?? .missing
    }

    /// Every pack of this mod in `directory`, by name, also those that this game cannot read.
    static func folders(in directory: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.sorted().map { directory.appending(path: $0) }.filter { status(of: $0) != nil }
    }

    /// Nil for a folder that is no pack of this mod.
    static func status(of folder: URL) -> Status? {
        guard let data = try? Data(contentsOf: folder.appending(path: description)),
            let description = try? JSONDecoder().decode(Description.self, from: data), description.id == id
        else { return nil }

        return description.format == format
            ? .installed(TexturePack(version: description.version, folder: folder)) : .unsupported
    }

    /// The pictures of the rooms in the pack that holds these pictures of the streets.
    static func rooms(beside streets: URL) -> URL? {
        let folder = streets.deletingLastPathComponent().appending(path: rooms, directoryHint: .isDirectory)
        return FileManager.default.fileExists(atPath: folder.path) ? folder : nil
    }

    private func subfolder(_ name: String) -> URL? {
        let url = folder.appending(path: name, directoryHint: .isDirectory)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
