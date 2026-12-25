import Foundation

/// The words of the save screen, SAVELOAD.BIN.
package struct SaveTexts: Sendable {
    /// By the offset in the file.
    package enum Word: Int, CaseIterable, Sendable {
        case firstSlot = 0x110, secondSlot = 0x118, file = 0x120
        // What a slot has instead of saves.
        case notInserted = 0x144, noData = 0x1cc, outOfBlocks = 0x1bc
        // Places for a new save.
        case newSave = 0x200, newFile = 0x214
        // What goes on.
        case isSaving = 0x2bc, finishedSaving = 0x2ec, failedToSave = 0x300
        case failedToLoad = 0x344, finishedLoading = 0x358, isLoading = 0x36c
        // The question before an old save is lost.
        case overwrites = 0x3f8, answers = 0x428
        // What a save tells about itself.
        case data = 0x70c, save = 0x714, time = 0x71c, needsBlock = 0x740, colon = 0x788
    }

    /// A place where Harry can save: `e_SaveLocationId`.
    package struct Place: Sendable {
        package let name: String
        /// In pixels.
        package let width: Int
    }

    private static let placeCount = 25, widths = 0x128
    /// The names stand in the file from the last place to the first, each on a full word.
    private static let names = 0x4, wordSize = 4

    package let places: [Place]
    private let words: [Word: String]

    init(_ data: Data) throws {
        words = try Dictionary(
            uniqueKeysWithValues: Word.allCases.map { ($0, try Self.text(in: data, at: $0.rawValue)) })
        try data.check(Self.widths, Self.placeCount)
        var places = [Place](), offset = Self.names
        for index in (0..<Self.placeCount).reversed() {
            let name = try Self.text(in: data, at: offset)
            places.append(Place(name: name, width: data.u8(Self.widths + index)))
            offset += (name.utf8.count / Self.wordSize + 1) * Self.wordSize
        }
        self.places = places.reversed()
    }

    package subscript(word: Word) -> String { words[word] ?? "" }

    private static func text(in data: Data, at offset: Int) throws -> String {
        try data.check(offset, 1)
        guard let end = data[offset...].firstIndex(of: 0) else { throw FormatError("Endless text.") }

        return String(decoding: data[offset..<end], as: UTF8.self)
    }
}
