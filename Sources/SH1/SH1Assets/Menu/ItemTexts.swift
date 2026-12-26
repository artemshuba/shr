import Foundation

/// The names and descriptions of the things, such as `VIN/ITEM_ENG.BIN`.
package struct ItemTexts: Sendable {
    package struct Text: Sendable {
        package let name, description: String
    }

    /// Where the console loads the file.
    private static let base = 0x800c_8b68
    /// The table of two pointers for each thing, and the first thing in it.
    private static let table = 4, rowSize = 8, firstItem = 32, itemCount = 195

    package let texts: [StoryItem: Text]

    init(_ data: Data) throws {
        try data.check(Self.table, Self.itemCount * Self.rowSize)
        func text(_ pointer: Int) throws -> String {
            let start = pointer - Self.base
            guard data.indices.contains(start), let end = data[start...].firstIndex(of: 0) else {
                throw FormatError("Invalid text of an item.")
            }

            return String(consoleBytes: data[start..<end])
        }

        var texts = [StoryItem: Text]()
        for index in 0..<Self.itemCount {
            let row = Self.table + index * Self.rowSize
            let name = data.u32(row), description = data.u32(row + 4)
            guard name != 0, description != 0 else { continue }

            texts[StoryItem(rawValue: Self.firstItem + index)] = try Text(
                name: text(name), description: text(description))
        }
        self.texts = texts
    }

    /// How many letters a text has. Spaces take no time to roll out.
    package static func letters(in text: String) -> Int { text.consoleBytes.count { $0 > 32 && $0 != 95 } }
}
