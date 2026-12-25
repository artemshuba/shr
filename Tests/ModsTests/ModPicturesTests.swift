import Foundation
import Testing
@testable import Mods
@testable import SH1Rendering

/// The streets and the rooms have folders of their own next to the game. A root without them is passed over.
@Test func picturesLieNextToTheGame() throws {
    let files = FileManager.default
    let workspace = files.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? files.removeItem(at: workspace) }
    let game = workspace.appending(path: "Game"), elsewhere = workspace.appending(path: "Elsewhere/Game")
    let roots = [elsewhere, game]
    #expect(ModPictures.folders(near: roots).rooms == nil)

    let street = workspace.appending(path: "Art/Street/Local"), rooms = workspace.appending(path: "Art/Rooms/Local")
    try files.createDirectory(at: street, withIntermediateDirectories: true)
    #expect(ModPictures.folders(near: roots).streets?.path == street.path)
    #expect(ModPictures.folders(near: roots).rooms == nil)

    try files.createDirectory(at: rooms, withIntermediateDirectories: true)
    #expect(ModPictures.folders(near: roots).rooms?.path == rooms.path)
    #expect(ModPictures.folders(near: [elsewhere]).streets == nil)
}
