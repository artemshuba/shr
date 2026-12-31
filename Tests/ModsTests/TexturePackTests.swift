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

/// What the installer makes of the files of a player.
struct TexturePackInstallerTests {
    private static let current = 1

    private let files = FileManager.default
    /// Holds the downloads of the player and the folder for packs, which does not exist at first.
    private let home: URL
    private var library: URL { home.appending(path: "SHR/Mods") }

    init() throws {
        home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: home, withIntermediateDirectories: true)
    }

    private func remove() { try? files.removeItem(at: home) }

    /// - Returns: A folder with one picture, which holds the version.
    private func makePack(_ version: String, format: Int = current, at path: String) throws -> URL {
        let pack = home.appending(path: path), streets = pack.appending(path: "Streets")
        try files.createDirectory(at: streets, withIntermediateDirectories: true)
        let description = #"{"id": "hd-textures", "format": \#(format), "version": "\#(version)"}"#
        try Data(description.utf8).write(to: pack.appending(path: "mod.json"))
        try Data(version.utf8).write(to: streets.appending(path: "Road.png"))
        return pack
    }

    private func zip(_ folder: URL) throws -> URL {
        let archive = home.appending(path: "\(UUID().uuidString).zip")
        let ditto = try Process.run(
            URL(filePath: "/usr/bin/ditto"), arguments: ["-c", "-k", "--keepParent", folder.path, archive.path])
        ditto.waitUntilExit()
        try #require(ditto.terminationStatus == 0)
        return archive
    }

    /// The version of the only pack, from its description and from its picture.
    private func installed() throws -> [String] {
        let pack = try #require(TexturePack.find(in: library).pack), streets = try #require(pack.pictures.streets)
        #expect(TexturePack.folders(in: library).count == 1)
        return [pack.version, try String(contentsOf: streets.appending(path: "Road.png"), encoding: .utf8)]
    }

    /// Each one takes the place of the last, however it comes, and the player keeps the file.
    @Test func packComesAsZipOrFolder() throws {
        defer { remove() }
        let installer = TexturePackInstaller(library: library)
        let first = try makePack("0.1", at: "Downloads/HD Textures"), archive = try zip(first)
        #expect(try installer.install(archive).version == "0.1" && installed() == ["0.1", "0.1"])

        // One that the player has copied by hand goes as well, whatever its name.
        _ = try makePack("0.1", at: "SHR/Mods/A Pack")
        let second = try makePack("0.2", at: "Unpacked/HD Textures")
        #expect(try installer.install(second).version == "0.2" && installed() == ["0.2", "0.2"])

        // The folder around a pack will do, even that of the game itself.
        _ = try installer.install(first.deletingLastPathComponent())
        #expect(try installed() == ["0.1", "0.1"])
        _ = try installer.install(library)
        #expect(try installed() == ["0.1", "0.1"])
        #expect([first, second, archive].allSatisfy { files.fileExists(atPath: $0.path) })
        #expect(try files.contentsOfDirectory(atPath: library.path) == ["HD Textures"])
    }

    @Test func badChoiceKeepsTheOldPack() throws {
        defer { remove() }
        let installer = TexturePackInstaller(library: library)
        _ = try installer.install(makePack("0.1", at: "Old"))

        let other = try makePack("9.0", format: Self.current + 1, at: "Other"), archive = try zip(other)
        let cut = home.appending(path: "Cut.zip"), bare = home.appending(path: "Bare")
        // As a download that has stopped in the first file.
        try Data(contentsOf: archive).prefix(40).write(to: cut)
        try files.createDirectory(at: bare, withIntermediateDirectories: false)
        try files.copyItem(at: home.appending(path: "Old/mod.json"), to: bare.appending(path: "mod.json"))
        let empty = home.appending(path: "Empty")
        try files.createDirectory(at: empty, withIntermediateDirectories: false)
        let choices: [(URL, TexturePackInstaller.Failure)] = [
            (other, .unsupported), (archive, .unsupported), (cut, .damagedArchive), (bare, .noPack), (empty, .noPack),
        ]
        for (choice, failure) in choices {
            #expect(throws: failure) { try installer.install(choice) }
        }
        #expect(throws: CocoaError.self) { try installer.install(home.appending(path: "Nothing")) }
        #expect(try installed() == ["0.1", "0.1"])
    }

    /// Something else with the usual name stays.
    @Test func foreignFolderIsLeftAlone() throws {
        defer { remove() }
        let foreign = library.appending(path: "HD Textures/Notes")
        try files.createDirectory(at: foreign, withIntermediateDirectories: true)
        let pack = try TexturePackInstaller(library: library).install(makePack("0.1", at: "Pack"))
        #expect(pack.folder.lastPathComponent == "HD Textures 2" && files.fileExists(atPath: foreign.path))
    }
}
