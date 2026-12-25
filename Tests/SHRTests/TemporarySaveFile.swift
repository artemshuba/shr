import Foundation
@testable import SHR

extension SaveFile {
    /// A card for one test. The one of the user stays out of it.
    static var temporary: SaveFile {
        SaveFile(url: .temporaryDirectory.appending(path: UUID().uuidString).appending(path: "MemoryCard.json"))
    }
}
