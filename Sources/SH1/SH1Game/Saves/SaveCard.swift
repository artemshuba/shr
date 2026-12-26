/// A memory card with saved games. The host keeps it in a file.
package struct SaveCard: Codable, Equatable, Sendable {
    /// A place on the card: MEMCARD_FILE_COUNT_MAX files with MEMCARD_SAVES_COUNT_MAX saves each.
    package struct Place: Codable, Hashable, Sendable {
        static let files = 15, savesInFile = 11

        /// Both from zero.
        package let file, index: Int
    }

    struct Entry: Codable, Equatable, Sendable {
        let place: Place
        /// `totalSavegameCount`: the newest save of the card has the highest number.
        let order: Int
        let record: SaveRecord
    }

    /// In the order of their places.
    private(set) var entries = [Entry]()

    package init() {}

    /// How many saves there are.
    var count: Int { entries.count }
    /// The place of the last save.
    var newest: Place? { entries.max { $0.order < $1.order }?.place }

    /// The first place in the files that are there already.
    var nextInFile: Place? {
        let used = Set(entries.map(\.place))
        for file in Set(used.map(\.file)).sorted() {
            let index = (0..<Place.savesInFile).first { !used.contains(Place(file: file, index: $0)) }
            if let index { return Place(file: file, index: index) }
        }
        return nil
    }

    /// The first file that is not there yet.
    var nextFile: Place? {
        let used = Set(entries.map(\.place.file))
        return (0..<Place.files).first { !used.contains($0) }.map { Place(file: $0, index: 0) }
    }

    mutating func write(_ record: SaveRecord, to place: Place) {
        let order = (entries.map(\.order).max() ?? 0) + 1
        entries.removeAll { $0.place == place }
        entries.append(Entry(place: place, order: order, record: record))
        entries.sort { ($0.place.file, $0.place.index) < ($1.place.file, $1.place.index) }
    }
}
