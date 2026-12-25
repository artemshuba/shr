import Foundation
import SH1Game

/// The memory card of the player on the disk.
struct SaveFile {
    /// In the folder that macOS keeps for the data of an app.
    static let user = SaveFile(
        url: URL.applicationSupportDirectory.appending(path: "SHR", directoryHint: .isDirectory)
            .appending(path: "MemoryCard.json"))

    let url: URL

    /// A card without saves if there is no file yet.
    func read() throws -> SaveCard {
        guard FileManager.default.fileExists(atPath: url.path) else { return SaveCard() }

        return try JSONDecoder().decode(SaveCard.self, from: Data(contentsOf: url))
    }

    func write(_ card: SaveCard) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(card).write(to: url, options: .atomic)
    }
}
