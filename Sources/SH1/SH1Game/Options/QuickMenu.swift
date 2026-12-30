import Foundation

/// Custom. Every setting in one list over the picture of the game, with a search. The original has nothing like it.
///
/// The host gives the entries as sections and does what the player chooses, as with a ``SettingsPage``.
package struct QuickMenu: Sendable {
    package struct Section: Equatable, Sendable {
        package let title: String
        package let entries: [SettingsPage.Entry]

        package init(_ title: String, _ entries: [SettingsPage.Entry]) {
            self.title = title
            self.entries = entries
        }
    }

    package enum Row: Equatable, Sendable {
        case heading(String)
        case entry(SettingsPage.Entry)

        package var entry: SettingsPage.Entry? { if case .entry(let entry) = self { entry } else { nil } }
        /// Whether the player can stop here.
        fileprivate var isOpen: Bool { entry?.canBeSelected == true }
    }

    /// How well an entry fits a search, the best first.
    private enum Match: Int, Comparable {
        case start, word, inside, value

        static func < (one: Self, two: Self) -> Bool { one.rawValue < two.rawValue }
    }

    /// The heading over what the player has used last.
    package static let recentTitle = "Recent"
    private static let recentCount = 5, longestQuery = 24

    package private(set) var query = ""
    package private(set) var rows = [Row]()
    /// The number of a row. Nil if there is nothing to choose.
    package private(set) var selected: Int?
    private var sections: [Section]
    /// What the player has used last, by its entries. It stays while the menu is open, so that nothing moves away.
    private let recent: [SettingsPage.Entry.ID]

    package var selectedEntry: SettingsPage.Entry? { selected.flatMap { rows[$0].entry } }
    /// Whether some entries have a note, even if a search has none of them.
    package var hasNotes: Bool { sections.contains { $0.entries.contains { $0.note != nil } } }

    /// - Parameter recent: What the player has used, the last first. Some of it may not be there now.
    package init(_ sections: [Section], recent: [SettingsPage.Entry.ID] = []) {
        self.sections = sections
        let open = Set(sections.flatMap(\.entries).filter(\.canBeSelected).map(\.id))
        self.recent = Array(recent.filter(open.contains).prefix(Self.recentCount))
        list()
    }

    // MARK: - What the player does

    package mutating func type(_ character: Character) {
        // A search does not begin with a space.
        guard query.count < Self.longestQuery, !character.isWhitespace || !query.isEmpty else { return }

        query.append(character)
        list()
    }

    package mutating func erase() {
        guard !query.isEmpty else { return }

        query.removeLast()
        list()
    }

    /// Goes to the next entry that is open, and from the last one to the first.
    package mutating func move(by step: Int) {
        guard let selected else { return }

        let places = (1...rows.count).map { (selected + step * $0 + rows.count * $0) % rows.count }
        self.selected = places.first { rows[$0].isOpen }
    }

    /// Goes to the first entry of the next section or the one before. A search has no sections.
    package mutating func jump(by step: Int) {
        let starts = rows.indices.filter { rows[$0].entry == nil }.compactMap { heading in
            rows.indices.suffix(from: heading + 1).prefix { rows[$0].entry != nil }.first { rows[$0].isOpen }
        }
        guard let selected, !starts.isEmpty else { return }

        let current = starts.lastIndex { $0 <= selected } ?? 0
        self.selected = starts[(current + step + starts.count) % starts.count]
    }

    /// Turns the value of the selected entry, or asks for what it does.
    ///
    /// - Parameter step: How many values further. Nil for the button that also performs an action.
    package func choose(by step: Int? = nil) -> SettingsRequest? {
        guard let entry = selectedEntry, entry.isEnabled else { return nil }

        switch entry.kind {
        case .choice(let words, let selected):
            guard !words.isEmpty else { return nil }

            return .choose(entry.id, (selected + (step ?? 1) + words.count) % words.count)
        case .action: return step == nil ? .perform(entry.id) : nil
        case .link: return nil
        }
    }

    /// The host has other values now, or other entries. The player stays where he is, if that is still there.
    package mutating func update(_ sections: [Section]) {
        guard sections != self.sections else { return }

        let last = selected, entry = last.flatMap { rows[$0].entry?.id }
        self.sections = sections
        list()
        // The same entry can stand among the recent ones and in its section.
        let places = rows.indices.filter { rows[$0].isOpen && rows[$0].entry?.id == entry }
        if let last, let place = places.min(by: { abs($0 - last) < abs($1 - last) }) { selected = place }
    }

    // MARK: - The list

    private mutating func list() {
        let words = query.split(whereSeparator: \.isWhitespace).map { Self.plain(String($0)) }.filter { !$0.isEmpty }
        rows = words.isEmpty ? allRows : foundRows(words)
        selected = rows.firstIndex(where: \.isOpen)
    }

    private var allRows: [Row] {
        let entries = Dictionary(sections.flatMap(\.entries).map { ($0.id, $0) }) { first, _ in first }
        let used = Section(Self.recentTitle, recent.compactMap { entries[$0] })
        return ([used] + sections).filter { !$0.entries.isEmpty }.flatMap { section in
            [.heading(section.title)] + section.entries.map(Row.entry)
        }
    }

    /// The best first, and otherwise in the order of the sections.
    private func foundRows(_ words: [String]) -> [Row] {
        let found = sections.flatMap(\.entries).compactMap { entry in
            Self.match(entry, words).map { (entry: entry, match: $0) }
        }
        return found.enumerated()
            .sorted { ($0.element.match, $0.offset) < ($1.element.match, $1.offset) }
            .map { .entry($0.element.entry) }
    }

    /// Nil for an entry that lacks one of the words.
    private static func match(_ entry: SettingsPage.Entry, _ words: [String]) -> Match? {
        let title = plain(entry.title)
        let parts = entry.title.split(whereSeparator: \.isWhitespace).map { plain(String($0)) }
        let values = if case .choice(let values, _) = entry.kind { values.map(plain) } else { [String]() }
        let matches = words.map { word -> Match? in
            if title.hasPrefix(word) { return .start }
            if parts.contains(where: { $0.hasPrefix(word) }) { return .word }
            if title.contains(word) { return .inside }
            return values.contains { $0.hasPrefix(word) } ? .value : nil
        }
        return matches.contains(nil) ? nil : matches.compactMap(\.self).max()
    }

    /// Letters and digits alone, so that "2_0" finds "2-0" and "cafe" finds "Café".
    private static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }
}
