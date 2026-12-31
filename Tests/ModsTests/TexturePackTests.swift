import Foundation
import Testing
@testable import Mods
@testable import SH1Rendering

/// The game finds the pack of the player by its `mod.json`, whatever the folder is called, and passes over the rest.
@Test func texturePackIsFoundByItsDescription() throws {
    let files = FileManager.default
    let mods = files.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? files.removeItem(at: mods) }
    #expect(TexturePack.find(in: mods) == .missing)

    func write(_ description: String, to name: String) throws -> URL {
        let folder = mods.appending(path: name)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(description.utf8).write(to: folder.appending(path: "mod.json"))
        return folder
    }

    _ = try write("{", to: "1")
    _ = try write(#"{"id": "other", "format": 1, "version": "3"}"#, to: "2")
    #expect(TexturePack.find(in: mods) == .missing)
    _ = try write(#"{"id": "hd-textures", "format": 99, "version": "9.0"}"#, to: "3")
    #expect(TexturePack.find(in: mods) == .unsupported)

    // A pack that the game can read wins. It can come without the rooms.
    let folder = try write(#"{"id": "hd-textures", "format": 1, "version": "0.1"}"#, to: "HD Textures")
    let streets = folder.appending(path: "Streets")
    try files.createDirectory(at: streets, withIntermediateDirectories: false)
    let pack = try #require(TexturePack.find(in: mods).pack)
    #expect(pack.version == "0.1")
    #expect(pack.pictures.streets?.path == streets.path && pack.pictures.rooms == nil)
}
